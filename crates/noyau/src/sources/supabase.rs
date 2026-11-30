//! Les chiffres de l'app lus dans les cumuls Supabase (schéma `cockpit_stats`, outils/supabase/) : actifs, installs
//! et essais du jour, le fil des achats, et le tableau de l'écran New data. Une seule porte, la fonction
//! `cockpit_stats_lire`, réservée à la clé service_role du trousseau. Voir docs/sources/supabase.md.
use crate::alertes;
use crate::business::Business;
use crate::collecte::{Contexte, Requete, Source};
use crate::erreur::{format_err, Erreur, Res};
use crate::jour::{self, Date};
use crate::metrique::{self, Boutique};
use crate::modeles::{Evenement, TypeFil};
use crate::store::Store;
use crate::sources::{pays_fr, revenuecat};
use async_trait::async_trait;
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::HashMap;

pub struct Supabase;

pub const NOM_CLE: &str = "SUPABASE_KEY";
/// Premier jour entièrement mesuré par l'app dans Supabase. À partir de ce jour, PostHog (que les nouvelles versions
/// n'alimentent plus) n'écrit plus les actifs, installs et essais.
pub const DEPUIS: &str = "2026-11-26";
/// Les métriques que Supabase reprend à PostHog.
pub const REPRISES: [&str; 6] = [
    metrique::ACTIFS, metrique::ACTIFS_J7, metrique::INSTALLS, metrique::INSTALLS_J7, metrique::ESSAIS, metrique::ESSAIS_J7,
];

/// Appelle `public.cockpit_stats_lire`, en lecture seule.
pub fn requete(b: &Business, cle: &str, corps: &Value) -> Res<Requete> {
    let url = b.config.supabase_url.as_deref()
        .ok_or_else(|| Erreur::NonConfigure(format!("{} : pas d'adresse Supabase", b.nom)))?;
    Ok(Requete::new(format!("{}/rest/v1/rpc/cockpit_stats_lire", url.trim_end_matches('/')), "POST")
        .jeton(cle)
        .entete("apikey", cle)
        .json(corps)
        .delai(30))
}

#[async_trait]
impl Source for Supabase {
    fn id(&self) -> &'static str { "supabase" }
    fn nom(&self) -> &'static str { "Supabase" }
    fn cadence(&self) -> i64 { 5 * 60 }

    async fn collecte(&self, ctx: &Contexte) -> Res<usize> {
        let mut lignes = 0;
        let mut configures = 0;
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
            let corps = json!({"quoi": "series", "p_depuis": jour::decale(&aujourdhui, -40)});
            let data = ctx.http.donnees(&requete(b, &cle, &corps)?).await.map_err(|e| revenuecat::nomme(e, b))?;
            let lu = decoder(&data).map_err(|e| revenuecat::nomme(e, b))?;
            let points = points(&lu, &aujourdhui);
            ctx.store.lot(|| {
                effacer_semaine_davant(&ctx.store, &b.id)?;
                for (m, j, v) in &points {
                    ctx.store.serie(&b.id, m, j, -1, *v)?;
                }
                Ok(())
            })?;
            lignes += points.len();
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
        Ok(lignes)
    }
}

/// La première semaine reprise n'a pas de « sept jours avant » mesuré : les `_j7` que PostHog y avait laissés, presque
/// vides, feraient des écarts absurdes. Ils sont retirés ; la carte se lit alors sans écart.
pub fn effacer_semaine_davant(store: &Store, business: &str) -> Res<()> {
    store.db.execute(
        "delete from serie where business = ? and jour >= ? and jour < ? and instr(metrique, '_j7') > 0          and (metrique like 'actifs%' or metrique like 'installs%' or metrique like 'essais%')",
        crate::p![business, DEPUIS, jour::decale(DEPUIS, 7)])?;
    Ok(())
}

/// Les alertes sont relues au plus toutes les quinze minutes.
const ENTRE_DEUX_VEILLES: i64 = 15 * 60;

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
    let (liste, reperes) = alertes::evaluer(&faits, &seuils);
    let (liste, nouvelles) = alertes::suivre(&avant, liste, &jour::iso(&maintenant));
    let etat = alertes::Etat { lu: jour::iso(&maintenant), alertes: liste, reperes };
    ctx.store.regler(alertes::REGLAGE_ETAT, serde_json::to_string(&etat).ok().as_deref())?;
    for a in nouvelles.iter().take(3) {
        ctx.hote.notifier(&format!("Cockpit · {}", a.titre), &a.message, &format!("alerte:{}", a.cle));
    }
    if nouvelles.len() > 3 {
        ctx.hote.notifier("Cockpit", &format!("{} autres alertes, dans Santé", nouvelles.len() - 3), "alertes:suite");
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

/// Les points écrits : pour chaque jour depuis `DEPUIS`, le total et chaque store ; les `_j7` d'un jour sont la
/// valeur du même jour une semaine avant, arrêtée à l'heure qu'il est.
pub fn points(lu: &Lu, aujourdhui: &str) -> Vec<(String, String, f64)> {
    let store = |pf: &str| match pf {
        "ios" => Some(Boutique::AppStore),
        "android" => Some(Boutique::PlayStore),
        _ => None,
    };
    // (métrique, jour) → (valeur du jour, valeur à cette heure)
    let mut v: HashMap<(String, String), (f64, f64)> = HashMap::new();
    let mut ajoute = |m: &str, jour: &str, pf: &str, n: f64, heure: f64| {
        let mut noms = vec![m.to_string()];
        noms.extend(store(pf).map(|s| s.metrique(m)));
        for nom in noms {
            let c = v.entry((nom, jour.to_string())).or_default();
            c.0 += n;
            c.1 += heure;
        }
    };
    for j in &lu.jours {
        ajoute(metrique::ACTIFS, &j.jour, &j.pf, j.actifs, j.actifs_a_cette_heure);
        ajoute(metrique::INSTALLS, &j.jour, &j.pf, j.installs, j.installs_a_cette_heure);
    }
    for e in &lu.essais {
        ajoute(metrique::ESSAIS, &e.jour, &e.pf, e.essais, e.essais_a_cette_heure);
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
}
