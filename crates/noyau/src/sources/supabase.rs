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
            // comme les alertes : sans le détail, le passage reste bon, et il sera redemandé au suivant
            match detailler(b, &cle, ctx).await {
                Ok(n) => lignes += n,
                Err(e) => eprintln!("détail : {e}"),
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
        Ok(lignes)
    }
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

/// Un install iPhone ; `client`, `pays`, `version` et `build` sont des textes vides quand ils manquent.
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
