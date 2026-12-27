//! Les trois blocs de l'écran Data (Onboarding, Paywall, In-app). Les événements bruts de l'app sont lus dans Supabase
//! par l'API REST, en lecture seule (`public.app_events`, `store_events`, `product_submissions`, clé service_role de la
//! source Supabase), puis comptés ici sur les 7 derniers jours et les 7 d'avant, au total et par pays. Le résultat est
//! rangé dans le réglage `data.blocs.<business>` ; l'écran ne lit que lui. Voir docs/sources/blocs.md.
mod calcul;
#[cfg(test)]
mod tests;

pub use calcul::{calculer, Abo, Donnees, Ev, Soumission, TYPES_PAYWALL};

use crate::business::Business;
use crate::collecte::{Contexte, Requete, Source};
use crate::erreur::{Erreur, Res};
use crate::jour;
use crate::sources::supabase;
use async_trait::async_trait;
use chrono::{TimeZone, Utc};
use serde_json::{Map, Value};
use std::collections::{HashMap, HashSet};
use std::sync::Mutex;

pub struct Blocs;

/// Le réglage où le résultat est rangé, suivi de l'id du business.
pub const REGLAGE: &str = "data.blocs";

pub fn reglage(business: &str) -> String { format!("{REGLAGE}.{business}") }

/// Lignes par page de l'API REST (le plafond de PostgREST chez Supabase).
const PAGE: usize = 1000;
const JOUR: i64 = 86_400;

/// Un groupe d'événements lus ensemble : le filtre PostgREST, les propriétés à extraire, la profondeur en jours.
struct Groupe {
    nom: &'static str,
    filtre: &'static str,
    select: &'static str,
    jours: i64,
}

const COMMUN: &str = "device_id,user_id,session_id,seq,ts,received_at,event,country,tier";

const GROUPES: [Groupe; 6] = [
    // l'onboarding de l'app (écrans `g_…` et tunnel web `z_…`)
    Groupe { nom: "onboarding", filtre: "event=eq.onboarding_step_viewed&or=(props->>step.like.g_*,props->>step.like.z_*)",
             select: "a:props->>step,n:props->>step_index", jours: 15 },
    Groupe { nom: "fin_onboarding", filtre: "event=in.(onboarding_reached_paywall,onboarding_completed)", select: "", jours: 15 },
    // 22 jours : la rétention J7 de la semaine d'avant remonte à 21 jours
    Groupe { nom: "sessions", filtre: "event=eq.session_started",
             select: "a:props->>ctx_tier,n:props->>days_since_install,n2:props->>days_since_first_open,rc:props->>rc_app_user_id", jours: 22 },
    Groupe { nom: "resumes", filtre: "event=eq.session_summary", select: "n:props->>duration_s", jours: 15 },
    Groupe { nom: "paywall",
             filtre: "event=in.(paywall_shown,paywall_step,premium_exit_offer,purchase_started,purchase_completed,subscription_success,winback_widget_shown,winback_widget_tapped,winback_page_viewed,winback_purchase_started)",
             select: "src:props->>source,var:props->>paywall_variant,step:props->>step,prod:props->>product_id,act:props->>action,des:props->>design,rc:props->>rc_app_user_id",
             jours: 15 },
    Groupe { nom: "usage",
             filtre: "event=in.(scan_completed,scan_quota_exhausted,lookup_found,lookup_not_found,product_photo_sent,ingredients_photo_sent,product_submission_submitted,list_created,courses_v7_new_list_created,list_item_added,catalog_product_added_to_list,list_item_checked,list_opened,recipe_opened,recipe_cook_started,engagement_tab_viewed,engagement_leaderboard_viewed,quiz_finished,engagement_rating_tapped,zest_created,catalog_search_submitted)",
             select: "verdict:props->>verdict,found:props->>product_found,ms:props->>ms,isdef:props->>is_default,res:props->>has_results",
             jours: 15 },
];

/// Les lignes des vrais clients. Les builds Android 509080 (2.2.11) et 514600 (2.2.12) du Play Store sont sortis en mode test :
/// leurs lignes arrivent avec `is_test = true` alors que ce sont des clients. Même règle côté SQL : v40 et v42.
const VRAIS_CLIENTS: &str = "or=(is_test.is.false,and(platform.eq.android,build.in.(509080,514600)))";

/// Ce qui est déjà lu pour un business : les événements, les identifiants courts des appareils et des comptes, et pour
/// chaque groupe le dernier `received_at` lu. Un passage ne relit que la fin (5 minutes de recouvrement, doublons ôtés).
#[derive(Default)]
struct Memoire {
    evs: HashMap<&'static str, Vec<Ev>>,
    vus: HashMap<&'static str, HashSet<String>>,
    dernier: HashMap<&'static str, i64>,
    ids: HashMap<String, u32>,
}

impl Memoire {
    fn id(&mut self, s: &str) -> u32 {
        let n = self.ids.len() as u32;
        *self.ids.entry(s.to_string()).or_insert(n)
    }
}

static MEMOIRE: Mutex<Option<HashMap<String, Memoire>>> = Mutex::new(None);

#[async_trait]
impl Source for Blocs {
    fn id(&self) -> &'static str { "blocs" }
    fn nom(&self) -> &'static str { "Data, 3 blocs" }
    fn cadence(&self) -> i64 { 30 * 60 }

    async fn collecte(&self, ctx: &Contexte) -> Res<usize> {
        let mut faits = 0;
        for b in ctx.businesses.iter().filter(|b| b.config.supabase_url.is_some()) {
            let cle = match ctx.secrets.valeur(supabase::NOM_CLE, b).await {
                Ok(c) => c,
                Err(Erreur::NonConfigure(_)) => continue,
                Err(e) => return Err(e),
            };
            let resultat = lire_et_calculer(b, &cle, ctx).await?;
            ctx.store.regler(&reglage(&b.id), Some(&resultat.to_string()))?;
            ctx.store.a_change();
            faits += 1;
        }
        if faits == 0 {
            return Err(Erreur::NonConfigure(format!("aucun business avec une adresse Supabase et la clé {}", supabase::NOM_CLE)));
        }
        Ok(faits)
    }
}

/// Lit ce qui manque, calcule et rend le JSON des trois blocs.
pub async fn lire_et_calculer(b: &Business, cle: &str, ctx: &Contexte) -> Res<Value> {
    let maintenant = jour::maintenant();
    let t = maintenant.timestamp();
    let mut memoire = MEMOIRE.lock().map_err(|_| Erreur::Commande("mémoire des blocs".into()))?.take().unwrap_or_default();
    let mut m = memoire.remove(&b.id).unwrap_or_default();
    let lu = async {
        for g in &GROUPES {
            lire_groupe(b, cle, ctx, g, t, &mut m).await?;
        }
        let abos = lire_abos(b, cle, ctx, t - 30 * JOUR, &mut m).await?;
        let soumissions = lire_soumissions(b, cle, ctx, t - 15 * JOUR, &mut m).await?;
        let ab = lire_ab(b, cle, ctx, &mut m).await?;
        Ok::<_, Erreur>((abos, soumissions, ab))
    }.await;
    let resultat = lu.map(|(abos, soumissions, ab)| {
        let d = Donnees { evs: m.evs.values().flatten().cloned().collect(), abos, soumissions, ab };
        calculer(&d, &maintenant)
    });
    memoire.insert(b.id.clone(), m);
    if let Ok(mut g) = MEMOIRE.lock() {
        *g = Some(memoire);
    }
    resultat
}

fn base(b: &Business) -> Res<String> {
    let url = b.config.supabase_url.as_deref()
        .ok_or_else(|| Erreur::NonConfigure(format!("{} : pas d'adresse Supabase", b.nom)))?;
    Ok(format!("{}/rest/v1", url.trim_end_matches('/')))
}

fn requete(url: String, cle: &str) -> Requete { Requete::get(url).jeton(cle).entete("apikey", cle).delai(60) }

/// Un instant pour un filtre PostgREST, sans `+` (qui deviendrait une espace dans l'adresse).
fn horodatage(t: i64) -> String {
    Utc.timestamp_opt(t, 0).single().unwrap_or_default().format("%Y-%m-%dT%H:%M:%SZ").to_string()
}

fn instant(v: Option<&Value>) -> Option<i64> { v.and_then(Value::as_str).and_then(jour::depuis_iso).map(|d| d.timestamp()) }

fn texte(r: &Map<String, Value>, cle: &str) -> Option<String> {
    match r.get(cle)? {
        Value::String(s) if !s.is_empty() => Some(s.clone()),
        Value::Number(n) => Some(n.to_string()),
        Value::Bool(b) => Some(b.to_string()),
        _ => None,
    }
}

fn nombre(r: &Map<String, Value>, cle: &str) -> Option<f64> { texte(r, cle).and_then(|s| s.parse().ok()) }

/// Les champs `a`, `b`, `c`, `n` d'un événement selon son groupe (lus par `calcul`) ; `rc` est posé par l'appelant.
fn champs(groupe: &str, r: &Map<String, Value>, e: &mut Ev) {
    let tier = texte(r, "tier");
    match groupe {
        "onboarding" => { e.a = texte(r, "a"); e.n = nombre(r, "n"); }
        "sessions" => { e.a = tier.or_else(|| texte(r, "a")); e.n = nombre(r, "n").or_else(|| nombre(r, "n2")); }
        "resumes" => e.n = nombre(r, "n"),
        "paywall" => {
            match e.event.as_str() {
                "paywall_shown" => { e.a = texte(r, "src"); e.b = texte(r, "var"); }
                "paywall_step" => { e.a = texte(r, "step"); e.b = texte(r, "des"); }
                "premium_exit_offer" => { e.a = texte(r, "step"); e.b = texte(r, "act"); }
                _ => e.a = texte(r, "prod"),
            }
        },
        "usage" => {
            e.c = tier;
            e.n = nombre(r, "ms");
            match e.event.as_str() {
                "scan_completed" => { e.a = texte(r, "verdict"); e.b = texte(r, "found"); }
                "zest_created" => e.a = texte(r, "isdef"),
                "catalog_search_submitted" => e.a = texte(r, "res"),
                _ => {}
            }
        }
        _ => {}
    }
}

/// Lit un groupe depuis son dernier `received_at` (ou depuis sa profondeur au premier passage), page par page dans
/// l'ordre de réception. Plusieurs lignes peuvent partager un `received_at` (un envoi groupé) : la page suivante repart
/// de ce même instant et les doublons sont écartés.
async fn lire_groupe(b: &Business, cle: &str, ctx: &Contexte, g: &Groupe, t: i64, m: &mut Memoire) -> Res<()> {
    let horizon = t - g.jours * JOUR;
    let mut depuis = m.dernier.get(g.nom).map_or(horizon, |d| (d - 300).max(horizon));
    let select = if g.select.is_empty() { COMMUN.to_string() } else { format!("{COMMUN},{}", g.select) };
    let racine = format!("{}/app_events?select={select}&{}&{VRAIS_CLIENTS}&received_at=lt.{}&order=received_at.asc",
                         base(b)?, g.filtre, horodatage(t));
    // seules les lignes du recouvrement peuvent revenir : on garde leurs clés
    let mut vus: HashSet<String> = m.vus.remove(g.nom).unwrap_or_default();
    let mut nouveaux: Vec<Ev> = Vec::new();
    let mut decalage = 0;
    let mut borne = horodatage(depuis);
    loop {
        let url = format!("{racine}&received_at=gte.{borne}&limit={PAGE}&offset={decalage}");
        let lignes: Vec<Map<String, Value>> = ctx.http.json(&requete(url, cle)).await?;
        let n = lignes.len();
        let mut dernier_recu = None;
        for r in &lignes {
            let recu_texte = r.get("received_at").and_then(Value::as_str).unwrap_or_default().to_string();
            let cle_ligne = format!("{}|{}|{}|{}|{}|{}", texte(r, "device_id").unwrap_or_default(),
                                    texte(r, "session_id").unwrap_or_default(), texte(r, "seq").unwrap_or_default(),
                                    texte(r, "event").unwrap_or_default(), texte(r, "ts").unwrap_or_default(), recu_texte);
            dernier_recu = Some(recu_texte);
            if !vus.insert(cle_ligne) {
                continue;
            }
            let (Some(dev), Some(ts), Some(recu)) = (texte(r, "device_id"), instant(r.get("ts")), instant(r.get("received_at"))) else {
                continue;
            };
            let mut e = Ev {
                dev: m.id(&dev),
                user: texte(r, "user_id").map(|u| m.id(&format!("u:{u}"))),
                t: ts,
                recu,
                event: texte(r, "event").unwrap_or_default(),
                pays: texte(r, "country").map(|p| p.to_uppercase()),
                rc: texte(r, "rc").map(|x| m.id(&format!("rc:{x}"))),
                ..Default::default()
            };
            champs(g.nom, r, &mut e);
            nouveaux.push(e);
        }
        if n < PAGE {
            break;
        }
        let Some(d) = dernier_recu.as_deref().and_then(jour::depuis_iso) else { break };
        let suivant = d.format("%Y-%m-%dT%H:%M:%S%.6fZ").to_string();
        if suivant == borne {
            decalage += PAGE;
        } else {
            borne = suivant;
            decalage = 0;
        }
        depuis = d.timestamp();
    }
    let liste = m.evs.entry(g.nom).or_default();
    liste.extend(nouveaux);
    liste.retain(|e| e.t >= horizon - JOUR);
    let dernier = liste.iter().map(|e| e.recu).max().unwrap_or(depuis);
    m.dernier.insert(g.nom, dernier);
    // les clés gardées : celles des lignes que le prochain recouvrement relira
    vus.retain(|k| k.rsplit('|').next().and_then(jour::depuis_iso).is_some_and(|d| d.timestamp() >= dernier - 600));
    m.vus.insert(g.nom, vus);
    Ok(())
}

/// Lit une table entière sur sa fenêtre, par pages.
async fn lire_table(b: &Business, cle: &str, ctx: &Contexte, chemin: &str) -> Res<Vec<Map<String, Value>>> {
    let mut tout = Vec::new();
    loop {
        let url = format!("{}/{chemin}&limit={PAGE}&offset={}", base(b)?, tout.len());
        let lignes: Vec<Map<String, Value>> = ctx.http.json(&requete(url, cle)).await?;
        let n = lignes.len();
        tout.extend(lignes);
        if n < PAGE {
            return Ok(tout);
        }
    }
}

/// Écarte les lignes Adapty qui recopient une ligne RevenueCat : même type, même produit (sans le suffixe Play `:monthly`)
/// et même transaction d'origine, ou même personne (`user_id` ou `app_user_id`) à trois jours près (paiement refusé :
/// RevenueCat date la résiliation du refus, Adapty de la fin de la relance, 32 h plus tard le 16/12/2026). Adapty n'envoie pas
/// toujours `original_transaction_id` (14/12/2026 : jamais), d'où la personne en repli.
/// Paiement web (`store` = `STRIPE`) : Adapty donne le compte Supabase, RevenueCat un `$RCAnonymousID`, rien de commun
/// (21/12/2026 : le même essai vu à 9 s d'écart). RevenueCat reçoit tous les achats Stripe : même type, même produit et
/// moins d'une heure d'écart suffisent.
/// Achat ou renouvellement avec le même `transaction_id` : c'est le même paiement, quel que soit l'écart (23/12/2026 : un
/// renouvellement Google Play signalé par RevenueCat 74 h après Adapty).
pub(super) fn sans_doublons_adapty(lignes: &[Map<String, Value>]) -> Vec<&Map<String, Value>> {
    let produit = |r: &Map<String, Value>| texte(r, "product_id").map(|p| p.split(':').next().unwrap_or_default().to_string());
    let rc: Vec<&Map<String, Value>> = lignes.iter().filter(|r| texte(r, "provider").as_deref() != Some("adapty")).collect();
    let meme = |a: &Map<String, Value>, r: &Map<String, Value>, cle: &str| texte(a, cle).is_some_and(|x| texte(r, cle).as_deref() == Some(x.as_str()));
    let paiement = |a: &Map<String, Value>| matches!(texte(a, "type").as_deref(), Some("INITIAL_PURCHASE" | "RENEWAL"));
    let double = |a: &Map<String, Value>| rc.iter().any(|r| {
        meme(a, r, "type") && produit(a) == produit(r)
            && (paiement(a) && meme(a, r, "transaction_id") || match instant(a.get("event_at")).zip(instant(r.get("event_at"))).map(|(x, y)| (x - y).abs()) {
                Some(ecart) if texte(a, "store").as_deref() == Some("STRIPE") && meme(a, r, "store") && ecart <= JOUR / 24 => true,
                Some(ecart) => ecart <= 3 * JOUR
                    && (meme(a, r, "original_transaction_id") || meme(a, r, "user_id") || meme(a, r, "app_user_id")),
                None => false,
            })
    });
    lignes.iter().filter(|r| texte(r, "provider").as_deref() != Some("adapty") || !double(r)).collect()
}

/// Les événements d'abonnement des stores (production) depuis `depuis`. Un événement vu par deux fournisseurs (RevenueCat
/// et Adapty pendant la double lecture) ne compte qu'une fois : RevenueCat d'abord (comme `cockpit_stats.store_events_uniques`).
async fn lire_abos(b: &Business, cle: &str, ctx: &Contexte, depuis: i64, m: &mut Memoire) -> Res<Vec<Abo>> {
    let chemin = format!("store_events?select=store,transaction_id,original_transaction_id,app_user_id,user_id,product_id,offer_code,presented_offering_id,type,period_type,cancel_reason,event_at,country_code,provider&environment=eq.PRODUCTION&event_at=gte.{}&order=event_at.asc",
                         horodatage(depuis));
    let lignes = lire_table(b, cle, ctx, &chemin).await?;
    Ok(sans_doublons_adapty(&lignes).into_iter().filter_map(|r| {
        let produit = texte(r, "product_id").unwrap_or_default();
        Some(Abo {
            id: texte(r, "original_transaction_id")
                .or_else(|| Some(format!("{}{}", texte(r, "app_user_id")?, produit)))?,
            type_: texte(r, "type")?,
            periode: texte(r, "period_type").unwrap_or_default(),
            raison: texte(r, "cancel_reason"),
            t: instant(r.get("event_at"))?,
            pays: texte(r, "country_code").map(|p| p.to_uppercase()),
            user: texte(r, "user_id").map(|u| m.id(&format!("u:{u}"))),
            rc: texte(r, "app_user_id").map(|x| m.id(&format!("rc:{x}"))),
            relance: produit.contains("winback") || texte(r, "offer_code").is_some_and(|o| o.starts_with("winback"))
                || texte(r, "presented_offering_id").as_deref() == Some("winback"),
        })
    }).collect())
}

/// Le test A/B du paywall tiré par le serveur : appareil -> (variante, design).
async fn lire_ab(b: &Business, cle: &str, ctx: &Contexte, m: &mut Memoire) -> Res<HashMap<u32, (String, String)>> {
    let chemin = "paywall_ab_assignments?select=device_id,variant,design&order=device_id.asc".to_string();
    Ok(lire_table(b, cle, ctx, &chemin).await?.iter().filter_map(|r| {
        Some((m.id(&texte(r, "device_id")?), (texte(r, "variant")?, texte(r, "design")?)))
    }).collect())
}

/// Les fiches produit envoyées par les utilisateurs depuis `depuis` (sans photo ni texte : dates et compte).
async fn lire_soumissions(b: &Business, cle: &str, ctx: &Contexte, depuis: i64, m: &mut Memoire) -> Res<Vec<Soumission>> {
    let chemin = format!("product_submissions?select=user_id,created_at,reviewed_at&created_at=gte.{}&order=created_at.asc",
                         horodatage(depuis));
    Ok(lire_table(b, cle, ctx, &chemin).await?.iter().filter_map(|r| Some(Soumission {
        user: texte(r, "user_id").map(|u| m.id(&format!("u:{u}"))),
        cree: instant(r.get("created_at"))?,
        revue: instant(r.get("reviewed_at")),
    })).collect())
}
