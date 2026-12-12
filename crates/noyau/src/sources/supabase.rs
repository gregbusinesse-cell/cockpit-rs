//! Les chiffres de l'app lus dans les cumuls Supabase (schéma `cockpit_stats`, outils/supabase/) : actifs, installs
//! et essais du jour, le fil des achats, les ronds, le détail de chaque install, les portes du paywall, et le tableau
//! de l'écran New data. Deux fonctions, `cockpit_stats_lire` et `cockpit_stats_detail`, réservées à la clé
//! service_role du trousseau. Voir docs/sources/supabase.md.
use crate::alertes;
use crate::business::Business;
use crate::collecte::{Contexte, Requete, Source};
use crate::dimension::Dimension;
use crate::erreur::{format_err, Erreur, Res};
use crate::jour::{self, Date};
use crate::metrique::{self, Boutique};
use crate::modeles::{Evenement, Install, Porte, TypeFil};
use crate::store::Store;
use crate::sources::{pays_fr, revenuecat};
use async_trait::async_trait;
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashMap};

pub struct Supabase;

pub const NOM_CLE: &str = "SUPABASE_KEY";
/// Premier jour entièrement mesuré par l'app dans Supabase. À partir de ce jour, PostHog (que les nouvelles versions
/// n'alimentent plus) n'écrit plus les actifs, installs, essais, ronds, installs détaillés ni portes.
pub const DEPUIS: &str = "2026-11-26";
/// Les métriques que Supabase reprend à PostHog.
pub const REPRISES: [&str; 8] = [
    metrique::ACTIFS, metrique::ACTIFS_J7, metrique::INSTALLS, metrique::INSTALLS_J7, metrique::ESSAIS, metrique::ESSAIS_J7,
    metrique::RONDS, metrique::RONDS_J7,
];

/// Appelle `public.cockpit_stats_lire`, en lecture seule.
pub fn requete(b: &Business, cle: &str, corps: &Value) -> Res<Requete> {
    appel(b, cle, "cockpit_stats_lire", corps)
}

fn appel(b: &Business, cle: &str, fonction: &str, corps: &Value) -> Res<Requete> {
    let url = b.config.supabase_url.as_deref()
        .ok_or_else(|| Erreur::NonConfigure(format!("{} : pas d'adresse Supabase", b.nom)))?;
    Ok(Requete::new(format!("{}/rest/v1/rpc/{fonction}", url.trim_end_matches('/')), "POST")
        .jeton(cle)
        .entete("apikey", cle)
        .json(corps)
        .delai(30))
}

#[async_trait]
impl Source for Supabase {
    fn id(&self) -> &'static str { "supabase" }
    fn nom(&self) -> &'static str { "Supabase" }
    fn cadence(&self) -> i64 { 60 }

    async fn collecte(&self, ctx: &Contexte) -> Res<usize> {
        let mut lignes = 0;
        let mut configures = 0;
        let mut echec = None;
        for b in &ctx.businesses {
            if b.config.supabase_url.is_none() {
                continue;
            }
            let cle = match ctx.secrets.valeur(NOM_CLE, b).await {
                Ok(c) => c,
                Err(Erreur::NonConfigure(_)) => continue,
                Err(e) => return Err(revenuecat::nomme(e, b)),
            };
            configures += 1;
            let aujourdhui = jour::aujourdhui();
            let corps = json!({"p_depuis": jour::decale(&aujourdhui, -40)});
            let data = ctx.http.donnees(&appel(b, &cle, "cockpit_stats_live", &corps)?).await
                .map_err(|e| revenuecat::nomme(e, b))?;
            let direct: Direct = crate::collecte::http::decoder(&data).map_err(|e| revenuecat::nomme(e, b))?;
            lignes += ctx.store.lot(|| ecrire_direct(&ctx.store, &b.id, &direct, &aujourdhui))?;
            let lu = direct.series;
            // un échec du détail laisse le reste s'écrire, puis fait échouer le passage : Santé le montre
            match detailler(b, &cle, ctx).await {
                Ok(n) => lignes += n,
                Err(e) => echec = Some(format_err(format!("{}, scans et installs : {e}", b.nom))),
            }
            // sans ses alertes, le passage reste bon : l'échec est dit dans la liste elle-même
            if let Err(e) = veiller(b, &cle, ctx).await {
                eprintln!("alertes : {e}");
            }
            for a in &lu.achats {
                if ctx.store.fil(&evenement(a, &b.id)?)? {
                    lignes += 1;
                }
            }
        }
        if configures == 0 {
            return Err(Erreur::NonConfigure(format!("aucun business avec une adresse Supabase et la clé {NOM_CLE}")));
        }
        match echec {
            Some(e) => Err(e),
            None => Ok(lignes),
        }
    }
}

/// La réponse de `cockpit_stats_live` (la porte du jeton la rend aussi, sans les achats) : les cumuls complétés pour
/// aujourd'hui, les scans et les totaux des stores.
#[derive(Debug, Deserialize)]
pub struct Direct {
    pub series: Lu,
    pub scans: Vec<Ronds>,
    pub ventes: Vec<Vente>,
}

/// Écrit les actifs, installs, essais, scans et ventes lus en direct ; le fil des achats reste à l'appelant.
pub fn ecrire_direct(store: &Store, business: &str, d: &Direct, aujourdhui: &str) -> Res<usize> {
    effacer_semaine_davant(store, business)?;
    let mut points = points(&d.series, aujourdhui);
    points.extend(points_ronds(&d.scans, aujourdhui));
    for (m, j, v) in &points {
        store.serie(business, m, j, -1, *v)?;
    }
    Ok(points.len() + ecrire_ventes(store, business, &d.ventes, aujourdhui)?)
}

/// Les segments précalculés de l'écran Data (cockpit_stats_v8_segments.sql).
pub async fn segments(b: &Business, ctx: &Contexte) -> Res<Value> {
    let cle = ctx.secrets.valeur(NOM_CLE, b).await?;
    let data = ctx.http.donnees(&appel(b, &cle, "cockpit_stats_segments", &json!({}))?).await?;
    crate::collecte::http::decoder(&data)
}

/// Les comptes de l'onglet « Suivi » (cockpit_stats_v11_suivi.sql), précalculés toutes les heures.
pub async fn suivi(b: &Business, ctx: &Contexte) -> Res<Value> {
    let cle = ctx.secrets.valeur(NOM_CLE, b).await?;
    let data = ctx.http.donnees(&appel(b, &cle, "cockpit_stats_suivi", &json!({}))?).await?;
    crate::collecte::http::decoder(&data)
}

/// Les comptes de l'onglet « Liens » (cockpit_stats_v12_liens.sql), précalculés toutes les heures.
pub async fn liens(b: &Business, ctx: &Contexte) -> Res<Value> {
    let cle = ctx.secrets.valeur(NOM_CLE, b).await?;
    let data = ctx.http.donnees(&appel(b, &cle, "cockpit_stats_liens", &json!({}))?).await?;
    crate::collecte::http::decoder(&data)
}

/// Les chiffres de l'onglet « In-app » (cockpit_stats_v19_inapp.sql), précalculés toutes les heures : global et par pays.
pub async fn inapp(b: &Business, ctx: &Contexte) -> Res<Value> {
    let cle = ctx.secrets.valeur(NOM_CLE, b).await?;
    let data = ctx.http.donnees(&appel(b, &cle, "cockpit_stats_inapp", &json!({}))?).await?;
    crate::collecte::http::decoder(&data)
}

/// Les chiffres de l'onglet « Onboarding » (cockpit_stats_v32_onboarding.sql), précalculés toutes les heures : écrans vus
/// par store, pays, restriction et version, installations des stores seulement.
pub async fn onboarding(b: &Business, ctx: &Contexte) -> Res<Value> {
    let cle = ctx.secrets.valeur(NOM_CLE, b).await?;
    let data = ctx.http.donnees(&appel(b, &cle, "cockpit_stats_onboarding", &json!({}))?).await?;
    crate::collecte::http::decoder(&data)
}

/// Les chiffres de l'onglet « Rétention » (cockpit_stats_v33_retention.sql) pour les filtres donnés (`p_boutique`,
/// `p_pays`, `p_payant`, `p_restriction`, `p_version`, `p_source` ; absent = tous), calculés à la demande sur des tables
/// tenues à jour toutes les heures.
pub async fn retention(b: &Business, ctx: &Contexte, filtres: &Value) -> Res<Value> {
    let cle = ctx.secrets.valeur(NOM_CLE, b).await?;
    let data = ctx.http.donnees(&appel(b, &cle, "cockpit_stats_retention", filtres)?.delai(60)).await?;
    crate::collecte::http::decoder(&data)
}

/// Les ventes des stores par offre réelle (cockpit_stats_v20_offres_paywalls.sql), jours de Paris inclus.
pub async fn offres(b: &Business, ctx: &Contexte, du: &str, au: &str) -> Res<Value> {
    let cle = ctx.secrets.valeur(NOM_CLE, b).await?;
    let data = ctx.http.donnees(&appel(b, &cle, "cockpit_stats_offres", &json!({"p_depuis": du, "p_jusqua": au}))?).await?;
    crate::collecte::http::decoder(&data)
}

/// Le brut et le net lus chez RevenueCat, recopiés pour les invités.
pub async fn ecrire_argent(b: &Business, ctx: &Contexte, argent: &Value) -> Res<()> {
    let cle = ctx.secrets.valeur(NOM_CLE, b).await?;
    ctx.http.donnees(&appel(b, &cle, "cockpit_stats_argent_ecrire", &json!({"p": argent}))?).await?;
    Ok(())
}

/// Le premier jour entier où les achats des stores portent leur pays (enregistré depuis le 27 nov. à midi).
pub const PAYS_DEPUIS: &str = "2026-11-28";

/// Le premier jour de ventes relu.
pub fn depuis_ventes(aujourdhui: &str) -> String { jour::decale(aujourdhui, -JOURS_RONDS).max(DEPUIS.to_string()) }

/// Une ligne de `cockpit_stats_ventes` : un jour, une plateforme, un pays du store.
#[derive(Debug, Deserialize)]
pub struct Vente {
    pub jour: String,
    pub pf: String,
    pub pays: String,
    pub brut: f64,
    pub rembourse: f64,
    pub ventes: f64,
    pub essais: f64,
}

/// Écrit chaque jour depuis `depuis_ventes`, pour le total et chaque store, tous pays puis pays par pays ; un jour sans
/// vente vaut zéro.
pub fn ecrire_ventes(store: &Store, business: &str, lues: &[Vente], aujourdhui: &str) -> Res<usize> {
    let debut = depuis_ventes(aujourdhui);
    let boutiques = [(None, None), (Some(Boutique::AppStore), Some("ios")), (Some(Boutique::PlayStore), Some("android"))];
    // les pays suivis à part (le filtre de l'en-tête), plus chaque pays réel que le serveur renvoie (cockpit_stats_v16)
    let mut pays: Vec<Option<&str>> = std::iter::once(None).chain(metrique::PAYS_STORE.map(Some)).collect();
    for v in lues {
        if v.pays != "inconnu" && !pays.contains(&Some(v.pays.as_str())) {
            pays.push(Some(v.pays.as_str()));
        }
    }
    let suivis_a_part = ["FR", "US", "CH", "BE"];
    let mut n = 0;
    let mut j = debut;
    while j.as_str() <= aujourdhui {
        for (boutique, pf) in boutiques {
            for &p in &pays {
                let mut t = [0.0; 4];
                for v in lues.iter().filter(|v| v.jour == j && pf.is_none_or(|x| v.pf == x) && p.is_none_or(|x| v.pays == x || (x == "autres" && v.pays != "inconnu" && !suivis_a_part.contains(&v.pays.as_str())))) {
                    for (t, x) in t.iter_mut().zip([v.brut, v.rembourse, v.ventes, v.essais]) {
                        *t += x;
                    }
                }
                let [brut, rembourse, ventes, essais] = t;
                for (m, valeur) in [(metrique::VENTES_NET, brut - rembourse), (metrique::VENTES_BRUT, brut),
                                    (metrique::VENTES_REMBOURSE, rembourse), (metrique::VENTES_NB, ventes),
                                    (metrique::VENTES_ESSAIS, essais)] {
                    let mut nom = boutique.map_or_else(|| m.to_string(), |b| b.metrique(m));
                    if let Some(p) = p {
                        nom = metrique::dans_pays(&nom, p);
                        // sans pays enregistré, un total par pays serait faux : pas de chiffre
                        if j.as_str() < PAYS_DEPUIS {
                            store.db.execute("delete from serie where business = ? and metrique = ? and jour = ? and heure = -1",
                                             crate::p![business, nom.as_str(), j.as_str()])?;
                            continue;
                        }
                    }
                    store.serie(business, &nom, &j, -1, valeur)?;
                    n += 1;
                }
            }
        }
        j = jour::decale(&j, 1);
    }
    Ok(n)
}

/// La première semaine reprise n'a pas de « sept jours avant » mesuré : les `_j7` que PostHog y avait laissés, presque
/// vides, feraient des écarts absurdes. Ils sont retirés ; la carte se lit alors sans écart.
pub fn effacer_semaine_davant(store: &Store, business: &str) -> Res<()> {
    store.db.execute(
        "delete from serie where business = ? and jour >= ? and jour < ? and instr(metrique, '_j7') > 0          and (metrique like 'actifs%' or metrique like 'installs%' or metrique like 'essais%' or metrique like 'ronds%')",
        crate::p![business, DEPUIS, jour::decale(DEPUIS, 7)])?;
    Ok(())
}

/// Les ronds sont relus au plus tous les quarts d'heure ; les installs détaillés et les portes, au plus toutes les heures.
const ENTRE_DEUX_DETAILS: i64 = 15 * 60;
const ENTRE_DEUX_INSTALLS: i64 = 3600;
const JOURS_RONDS: i64 = 40;
/// Moins que les 100 jours gardés par `cockpit_stats.appareil`, et assez pour un retour à 30 jours sur 6 semaines.
const JOURS_INSTALLS: i64 = 80;

/// Les ronds, et quand ils sont dus les installs détaillés et les portes, lus par `cockpit_stats_detail`.
async fn detailler(b: &Business, cle: &str, ctx: &Contexte) -> Res<usize> {
    let maintenant = jour::maintenant();
    let du = |reglage: &str, delai: i64| -> Res<bool> {
        Ok(ctx.store.reglage(reglage)?.and_then(|s| jour::depuis_iso(&s))
            .is_none_or(|d| (maintenant - d).num_seconds() >= delai))
    };
    let reglage_ronds = format!("supabase.detail.{}", b.id);
    if !du(&reglage_ronds, ENTRE_DEUX_DETAILS)? {
        return Ok(0);
    }
    let reglage_installs = format!("supabase.installs.{}", b.id);
    let aujourdhui = jour::aujourdhui();
    let borne = |jours: i64| jour::decale(&aujourdhui, -jours).max(DEPUIS.to_string());
    let debut = du(&reglage_installs, ENTRE_DEUX_INSTALLS)?.then(|| borne(JOURS_INSTALLS));
    let corps = json!({"p_depuis": borne(JOURS_RONDS), "p_installs_depuis": debut});
    let data = ctx.http.donnees(&appel(b, cle, "cockpit_stats_detail", &corps)?).await
        .map_err(|e| revenuecat::nomme(e, b))?;
    let lu = decoder_detail(&data).map_err(|e| revenuecat::nomme(e, b))?;
    ctx.store.lot(|| {
        let n = ecrire_detail(&ctx.store, &b.id, &lu, debut.as_deref(), &aujourdhui)?;
        let le = jour::iso(&maintenant);
        ctx.store.regler(&reglage_ronds, Some(&le))?;
        if debut.is_some() {
            ctx.store.regler(&reglage_installs, Some(&le))?;
        }
        Ok(n)
    })
}

/// Écrit les ronds, et si les installs ont été demandés depuis `debut`, remplace installs et portes à partir de là.
pub fn ecrire_detail(store: &Store, business: &str, lu: &Detail, debut: Option<&str>, aujourdhui: &str) -> Res<usize> {
    let ronds = points_ronds(&lu.ronds, aujourdhui);
    for (m, j, v) in &ronds {
        store.serie(business, m, j, -1, *v)?;
    }
    let mut lignes = ronds.len();
    if let Some(debut) = debut {
        let installs: Vec<Install> = lu.installs.iter().map(LigneInstall::install).collect();
        let portes: Vec<Porte> = lu.portes.iter().map(LignePorte::porte).collect();
        store.installs(business, debut, &installs)?;
        store.portes(business, debut, &portes)?;
        lignes += installs.len() + portes.len();
    }
    Ok(lignes)
}

/// Les alertes sont relues au plus toutes les quinze minutes.
const ENTRE_DEUX_VEILLES: i64 = 15 * 60;
/// Le bloc `ia` de `cockpit_stats.sante()` (coût IA en dollars, recherches par statut), gardé pour l'écran Santé.
pub const REGLAGE_IA: &str = "sante.ia";

/// Lit les faits, les compare aux seuils, garde la liste et notifie ce qui est nouveau.
async fn veiller(b: &Business, cle: &str, ctx: &Contexte) -> Res<()> {
    let avant: alertes::Etat = ctx.store.reglage(alertes::REGLAGE_ETAT)?
        .and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default();
    let maintenant = jour::maintenant();
    if jour::depuis_iso(&avant.lu).is_some_and(|d| (maintenant - d).num_seconds() < ENTRE_DEUX_VEILLES) {
        return Ok(());
    }
    let seuils = ctx.store.reglage(alertes::REGLAGE_SEUILS)?
        .and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default();
    let data = ctx.http.donnees(&requete(b, cle, &json!({"quoi": "sante"}))?).await?;
    let faits: Value = crate::collecte::http::decoder(&data)?;
    if faits.get("ia").is_some_and(|v| !v.is_null()) {
        ctx.store.regler(REGLAGE_IA, serde_json::to_string(&faits["ia"]).ok().as_deref())?;
    }
    let (liste, reperes) = alertes::evaluer(&faits, &seuils);
    let (liste, nouvelles) = alertes::suivre(&avant, liste, &jour::iso(&maintenant));
    let historique = alertes::historique(&avant, &liste, &jour::iso(&maintenant));
    let reglees = alertes::reglees(&avant, &liste);
    let etat = alertes::Etat { lu: jour::iso(&maintenant), alertes: liste, reperes, historique, reglees };
    ctx.store.regler(alertes::REGLAGE_ETAT, serde_json::to_string(&etat).ok().as_deref())?;
    for a in nouvelles.iter().take(3) {
        ctx.hote.alerter(&format!("Cockpit · {}", a.titre), &a.message, &format!("alerte:{}", a.cle));
    }
    if nouvelles.len() > 3 {
        ctx.hote.alerter("Cockpit", &format!("{} autres alertes, dans Santé", nouvelles.len() - 3), "alertes:suite");
    }
    Ok(())
}

#[derive(Debug, Deserialize)]
pub struct Lu {
    pub jours: Vec<Jour>,
    pub essais: Vec<Essais>,
    pub achats: Vec<Achat>,
}

#[derive(Debug, Deserialize)]
pub struct Jour {
    pub jour: String,
    pub pf: String,
    pub actifs: f64,
    pub installs: f64,
    pub actifs_a_cette_heure: f64,
    pub installs_a_cette_heure: f64,
}

#[derive(Debug, Deserialize)]
pub struct Essais {
    pub jour: String,
    pub pf: String,
    pub essais: f64,
    pub essais_a_cette_heure: f64,
}

#[derive(Debug, Deserialize)]
pub struct Achat {
    pub id: String,
    pub event_at: String,
    pub period_type: Option<String>,
    pub r#type: String,
    pub product_id: Option<String>,
    pub price_local: Option<f64>,
    pub currency: Option<String>,
    pub country_code: Option<String>,
}

pub fn decoder(data: &[u8]) -> Res<Lu> { crate::collecte::http::decoder(data) }

/// La réponse de `cockpit_stats_detail`.
#[derive(Debug, Deserialize)]
pub struct Detail {
    pub ronds: Vec<Ronds>,
    pub installs: Vec<LigneInstall>,
    pub portes: Vec<LignePorte>,
}

#[derive(Debug, Deserialize)]
pub struct Ronds {
    pub jour: String,
    pub pf: String,
    pub ronds: f64,
    pub ronds_a_cette_heure: f64,
}

/// Un install (iPhone ou Android) ; `client`, `pays`, `version` et `build` sont des textes vides quand ils manquent.
#[derive(Debug, Deserialize)]
pub struct LigneInstall {
    pub jour: String,
    pub loin: i64,
    pub paywall: bool,
    pub essai: bool,
    pub direct: bool,
    pub rond: bool,
    pub j1: bool,
    pub j7: bool,
    pub j14: bool,
    pub j30: bool,
    pub client: String,
    pub pays: String,
    pub version: String,
    pub build: String,
}

impl LigneInstall {
    fn install(&self) -> Install {
        let mut valeurs = BTreeMap::from([(Dimension::Loin, vec![self.loin.to_string()])]);
        for (d, v) in [(Dimension::Pays, &self.pays), (Dimension::Version, &self.version), (Dimension::Build, &self.build)] {
            if !v.is_empty() {
                valeurs.insert(d, vec![v.clone()]);
            }
        }
        if let Some(z) = Dimension::zone(&self.pays) {
            valeurs.insert(Dimension::Zone, vec![z.to_string()]);
        }
        Install {
            jour: self.jour.clone(),
            loin: self.loin,
            paywall: self.paywall,
            essai: self.essai,
            direct: self.direct,
            rond: self.rond,
            j1: self.j1,
            j7: self.j7,
            j14: self.j14,
            j30: self.j30,
            client: (!self.client.is_empty()).then(|| self.client.clone()),
            valeurs,
        }
    }
}

#[derive(Debug, Deserialize)]
pub struct LignePorte {
    pub jour: String,
    pub porte: String,
    pub vues: i64,
    pub essais: i64,
    pub directs: i64,
}

impl LignePorte {
    fn porte(&self) -> Porte {
        Porte { jour: self.jour.clone(), porte: self.porte.clone(), vues: self.vues, essais: self.essais, directs: self.directs }
    }
}

pub fn decoder_detail(data: &[u8]) -> Res<Detail> { crate::collecte::http::decoder(data) }

/// Une mesure d'un jour sur une plateforme : métrique, jour, plateforme, valeur du jour, valeur à cette heure.
type Mesure<'a> = (&'a str, &'a str, &'a str, f64, f64);

/// Les points des actifs, installs et essais.
pub fn points(lu: &Lu, aujourdhui: &str) -> Vec<(String, String, f64)> {
    let jours = lu.jours.iter().flat_map(|j| [
        (metrique::ACTIFS, j.jour.as_str(), j.pf.as_str(), j.actifs, j.actifs_a_cette_heure),
        (metrique::INSTALLS, j.jour.as_str(), j.pf.as_str(), j.installs, j.installs_a_cette_heure),
    ]);
    let essais = lu.essais.iter()
        .map(|e| (metrique::ESSAIS, e.jour.as_str(), e.pf.as_str(), e.essais, e.essais_a_cette_heure));
    cumuler(jours.chain(essais), aujourdhui)
}

/// Les points des ronds.
pub fn points_ronds(ronds: &[Ronds], aujourdhui: &str) -> Vec<(String, String, f64)> {
    cumuler(ronds.iter().map(|r| (metrique::RONDS, r.jour.as_str(), r.pf.as_str(), r.ronds, r.ronds_a_cette_heure)),
            aujourdhui)
}

/// Les points écrits : pour chaque jour depuis `DEPUIS`, le total et chaque store ; les `_j7` d'un jour sont la
/// valeur du même jour une semaine avant, arrêtée à l'heure qu'il est.
fn cumuler<'a>(mesures: impl Iterator<Item = Mesure<'a>>, aujourdhui: &str) -> Vec<(String, String, f64)> {
    let store = |pf: &str| match pf {
        "ios" => Some(Boutique::AppStore),
        "android" => Some(Boutique::PlayStore),
        _ => None,
    };
    // (métrique, jour) → (valeur du jour, valeur à cette heure)
    let mut v: HashMap<(String, String), (f64, f64)> = HashMap::new();
    for (m, jour, pf, n, heure) in mesures {
        let mut noms = vec![m.to_string()];
        noms.extend(store(pf).map(|s| s.metrique(m)));
        for nom in noms {
            let c = v.entry((nom, jour.to_string())).or_default();
            c.0 += n;
            c.1 += heure;
        }
    }
    let mut p = Vec::new();
    for ((m, j), (n, heure)) in &v {
        if j.as_str() >= DEPUIS {
            p.push((m.clone(), j.clone(), *n));
        }
        let suivant = jour::decale(j, 7);
        if j.as_str() >= DEPUIS && suivant.as_str() <= aujourdhui {
            let (base, suite) = m.split_once('.').map_or((m.as_str(), String::new()), |(b, s)| (b, format!(".{s}")));
            p.push((format!("{base}_j7{suite}"), suivant, *heure));
        }
    }
    p
}

/// Une ligne du fil, sans aucune identité : formule, prix dans la devise du client, pays.
fn evenement(a: &Achat, business: &str) -> Res<Evenement> {
    let at: Date = jour::depuis_iso(&a.event_at).ok_or_else(|| format_err(format!("date illisible : {}", a.event_at)))?;
    let essai = a.period_type.as_deref() == Some("TRIAL");
    let formule = revenuecat::formule(a.product_id.as_deref().unwrap_or(""));
    let quoi = match (essai, a.r#type.as_str()) {
        (true, _) => format!("{formule}, essai"),
        (false, "RENEWAL") => format!("{formule}, renouvellement"),
        _ => formule,
    };
    let mut morceaux = vec![quoi];
    if let (false, Some(prix), Some(devise)) = (essai, a.price_local, a.currency.as_deref()) {
        morceaux.push(revenuecat::prix(prix, devise));
    }
    if let Some(pays) = a.country_code.as_deref() {
        morceaux.push(pays_fr::nom(pays).unwrap_or(pays).to_string());
    }
    Ok(Evenement {
        id: format!("supabase:achat:{}", a.id),
        business: business.into(),
        at,
        type_: if essai { TypeFil::Essai } else { TypeFil::Achat },
        texte: morceaux.join(", "),
        lien: None,
    })
}

/// Le tableau de l'écran New data, tel que `cockpit_stats.exporter` le rend. `pays` nul : tous.
pub async fn tableau(b: &Business, ctx: &Contexte, pays: Option<&str>, plateforme: Option<&str>, jours: i64) -> Res<Value> {
    let cle = ctx.secrets.valeur(NOM_CLE, b).await?;
    let aujourdhui = jour::aujourdhui();
    let corps = json!({"quoi": "tableau", "p_pays": pays, "p_plateforme": plateforme,
                       "p_depuis": jour::decale(&aujourdhui, 1 - jours.clamp(1, 365)), "p_jusqua": aujourdhui});
    let data = ctx.http.donnees(&requete(b, &cle, &corps)?).await?;
    crate::collecte::http::decoder(&data)
}

/// « En direct » (outils/supabase/cockpit_stats_v6_direct.sql), avec la clé du propriétaire.
pub async fn direct(b: &Business, ctx: &Contexte) -> Res<Value> {
    let cle = ctx.secrets.valeur(NOM_CLE, b).await?;
    let data = ctx.http.donnees(&appel(b, &cle, "cockpit_stats_direct", &json!({}))?).await?;
    crate::collecte::http::decoder(&data)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn points_totaux_stores_et_semaine_davant() {
        let jour = |j: &str, pf: &str, actifs: f64| Jour {
            jour: j.into(), pf: pf.into(), actifs, installs: 1.0, actifs_a_cette_heure: actifs - 1.0, installs_a_cette_heure: 0.0,
        };
        let lu = Lu {
            jours: vec![jour("2026-11-25", "ios", 50.0), jour("2026-11-27", "ios", 10.0), jour("2026-11-27", "android", 5.0)],
            essais: vec![], achats: vec![],
        };
        let p = points(&lu, "2026-12-05");
        let valeur = |m: &str, j: &str| p.iter().find(|x| x.0 == m && x.1 == j).map(|x| x.2);
        assert_eq!(valeur("actifs", "2026-11-27"), Some(15.0));
        assert_eq!(valeur("actifs.play_store", "2026-11-27"), Some(5.0));
        // le 25 n'est pas un jour complet : jamais écrit
        assert_eq!(valeur("actifs", "2026-11-25"), None);
        assert_eq!(valeur("actifs_j7", "2026-12-04"), Some(13.0));
    }

    #[test]
    fn ventes_du_jour_nettes_par_store_et_pays() {
        let lues: Vec<Vente> = serde_json::from_str(r#"[
            {"jour": "2026-12-05", "pf": "ios", "pays": "FR", "brut": 90, "rembourse": 12.5, "ventes": 5, "essais": 2},
            {"jour": "2026-12-05", "pf": "android", "pays": "US", "brut": 35, "rembourse": 0, "ventes": 2, "essais": 1}]"#).unwrap();
        let s = crate::essai::store();
        s.serie("roleo", metrique::REVENU_EUR, "2026-12-05", -1, 47.0).unwrap();
        ecrire_ventes(&s, "roleo", &lues, "2026-12-05").unwrap();
        let mut l = crate::lecture::Lectures::new(&s.db, s.businesses().unwrap());
        l.maintenant = jour::depuis_iso("2026-12-05T20:00:00Z").unwrap();
        // aujourd'hui, les stores remplacent la courbe de RevenueCat
        assert_eq!(l.valeur(metrique::REVENU_EUR, "2026-12-05", false).unwrap(), Some(112.5));
        assert_eq!(l.jours(metrique::REVENU_EUR, 2, "2026-12-05", false).unwrap()[1], Some(112.5));
        l.pays = Some("US".into());
        assert_eq!(l.valeur(metrique::REVENU_EUR, "2026-12-05", false).unwrap(), Some(35.0));
        assert_eq!(l.valeur(metrique::ESSAIS, "2026-12-05", false).unwrap(), Some(1.0));
        assert_eq!(l.valeur(metrique::INSTALLS, "2026-12-05", false).unwrap(), None);
        l.boutique = Some(Boutique::AppStore);
        assert_eq!(l.valeur(metrique::REVENU_EUR, "2026-12-05", false).unwrap(), Some(0.0));
    }

    #[test]
    fn un_pays_reel_a_sa_serie_et_compte_aussi_dans_autres() {
        let lues: Vec<Vente> = serde_json::from_str(r#"[
            {"jour": "2026-12-05", "pf": "ios", "pays": "DE", "brut": 20, "rembourse": 0, "ventes": 1, "essais": 0},
            {"jour": "2026-12-05", "pf": "ios", "pays": "FR", "brut": 5, "rembourse": 0, "ventes": 1, "essais": 0},
            {"jour": "2026-12-05", "pf": "ios", "pays": "inconnu", "brut": 7, "rembourse": 0, "ventes": 1, "essais": 0}]"#).unwrap();
        let s = crate::essai::store();
        ecrire_ventes(&s, "roleo", &lues, "2026-12-05").unwrap();
        let mut l = crate::lecture::Lectures::new(&s.db, s.businesses().unwrap());
        l.maintenant = jour::depuis_iso("2026-12-05T20:00:00Z").unwrap();
        for (pays, attendu) in [("DE", 20.0), ("autres", 20.0), ("US", 0.0)] {
            l.pays = Some(pays.into());
            assert_eq!(l.valeur(metrique::REVENU_EUR, "2026-12-05", false).unwrap(), Some(attendu), "{pays}");
        }
    }

    #[test]
    fn detail_ronds_installs_et_portes() {
        let lu = decoder_detail(br#"{
            "ronds": [{"jour": "2026-11-27", "pf": "ios", "ronds": 40, "ronds_a_cette_heure": 25},
                      {"jour": "2026-11-27", "pf": "android", "ronds": 2, "ronds_a_cette_heure": 1}],
            "installs": [{"jour": "2026-11-27", "loin": 16, "paywall": true, "essai": false, "direct": true, "rond": true,
                          "j1": true, "j7": false, "j14": false, "j30": false, "client": "c1", "pays": "RE",
                          "version": "2.2.9", "build": "473058"},
                         {"jour": "2026-11-28", "loin": 0, "paywall": false, "essai": false, "direct": false, "rond": false,
                          "j1": false, "j7": false, "j14": false, "j30": false, "client": "", "pays": "",
                          "version": "", "build": ""}],
            "portes": [{"jour": "2026-11-27", "porte": "auto", "vues": 9, "essais": 0, "directs": 1}]}"#)
            .unwrap();
        let s = crate::essai::store();
        // une ligne d'avant la reprise, venue de PostHog : elle reste
        s.portes("zest", "2026-11-01", &[Porte { jour: "2026-11-19".into(), porte: "auto".into(), vues: 3, essais: 0, directs: 0 }])
            .unwrap();
        ecrire_detail(&s, "zest", &lu, Some(DEPUIS), "2026-12-05").unwrap();
        let compte = |sql: &str| s.db.query(sql, crate::p![]).unwrap().first().and_then(|l| l.nombre("n"));
        assert_eq!(compte("select valeur as n from serie where metrique = 'ronds' and jour = '2026-11-27'"), Some(42.0));
        assert_eq!(compte("select valeur as n from serie where metrique = 'ronds_j7.app_store' and jour = '2026-12-04'"), Some(25.0));
        assert_eq!(compte("select count(*) as n from install where business = 'zest'"), Some(2.0));
        assert_eq!(compte("select count(*) as n from install where client = 'c1' and valeurs like '%outre_mer%'"), Some(1.0));
        assert_eq!(compte("select count(*) as n from install where client is null and valeurs not like '%pays%'"), Some(1.0));
        assert_eq!(compte("select sum(vues) as n from porte where business = 'zest'"), Some(12.0));
        // sans les installs demandés, rien n'est effacé
        ecrire_detail(&s, "zest", &Detail { ronds: vec![], installs: vec![], portes: vec![] }, None, "2026-12-05").unwrap();
        assert_eq!(compte("select count(*) as n from install where business = 'zest'"), Some(2.0));
    }
}
