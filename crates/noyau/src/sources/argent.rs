//! Le chiffre d'affaires brut et net, calculé par RevenueCat (graphique `revenue` de l'API v2, en euros) : brut avant
//! remboursements, brut payé (taxes comprises), hors taxes, puis net (« proceeds » : taxes et commission du store
//! retirées), au total, par boutique, offre et durée. Gardé dans le réglage `argent.rc` et recopié dans Supabase
//! pour les invités. Voir docs/sources/revenuecat.md § Brut et net.
use crate::business::Business;
use crate::collecte::http::decoder;
use crate::collecte::{Contexte, Requete, Source};
use crate::erreur::{format_err, Erreur, Res};
use crate::jour;
use crate::sources::{revenuecat, supabase};
use async_trait::async_trait;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::BTreeMap;

pub const REGLAGE: &str = "argent.rc";
const HISTORIQUE: i64 = 90;
/// Pause entre deux graphiques : RevenueCat limite leur débit.
const PAUSE: std::time::Duration = std::time::Duration::from_secs(5);

/// Les colonnes d'un montant, dans cet ordre.
pub const AVANT: usize = 0;
pub const BRUT: usize = 1;
pub const HORS_TAXES: usize = 2;
pub const NET: usize = 3;
const DEFINITIONS: [&str; 4] = ["revenue_before_refunds", "revenue", "revenue_net_of_taxes", "proceeds"];
/// Les découpages demandés à RevenueCat : (préfixe de la clé, segment). Le total vient du découpage par boutique.
const DECOUPAGES: [(&str, &str); 3] = [("boutique", "store"), ("offre", "offering_identifier"), ("duree", "product_duration")];

pub const TOTAL: &str = "total";

/// Jour → montants ; None quand RevenueCat n'a pas été interrogé pour cette définition.
pub type Jours = BTreeMap<String, [Option<f64>; 4]>;

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Argent {
    /// Quand RevenueCat a été lu (ISO).
    pub lu: String,
    /// Le premier jour lu.
    pub depuis: String,
    /// `total`, `boutique|App Store`, `offre|…`, `duree|P1Y`.
    pub lignes: BTreeMap<String, Jours>,
    /// MRR du jour : brut, hors taxes, net.
    pub mrr: [Option<f64>; 3],
}

impl Argent {
    /// Les montants d'une ligne, sommés de `du` à `au` compris ; None si la ligne n'existe pas ou commence après `du`.
    pub fn somme(&self, cle: &str, du: &str, au: &str) -> Option<[Option<f64>; 4]> {
        if du < self.depuis.as_str() {
            return None;
        }
        let jours = self.lignes.get(cle)?;
        let mut r = [None; 4];
        for v in jours.range(du.to_string()..=au.to_string()).map(|x| x.1) {
            for i in 0..4 {
                if let Some(x) = v[i] {
                    r[i] = Some(r[i].unwrap_or(0.0) + x);
                }
            }
        }
        Some(r)
    }

    pub fn lire(texte: Option<String>) -> Option<Argent> { serde_json::from_str(&texte?).ok() }

    /// La dernière lecture rangée dans cette base.
    pub fn rangee(db: &crate::db::Database) -> Option<Argent> {
        let l = db.query("select valeur from reglage where cle = ?", crate::p![REGLAGE]).ok()?;
        Argent::lire(l.first()?.texte("valeur"))
    }
}

/// Range les jours d'un graphique `revenue` segmenté dans `a`, sous la colonne `definition`. Le segment total ne se
/// garde que pour le découpage par boutique.
pub fn ajouter(a: &mut Argent, data: &[u8], prefixe: &str, definition: usize) -> Res<()> {
    #[derive(Deserialize)]
    struct Reponse { segments: Option<Vec<Segment>>, values: Vec<Point> }
    #[derive(Deserialize)]
    struct Segment { display_name: String, #[serde(default)] is_total: bool }
    #[derive(Deserialize)]
    struct Point { cohort: f64, measure: i64, segment: Option<usize>, value: Option<f64> }
    let r: Reponse = decoder(data)?;
    let segments = r.segments.ok_or_else(|| format_err("graphique du revenu sans segments"))?;
    for p in r.values.iter().filter(|p| p.measure == 0) {
        let (Some(s), Some(v)) = (p.segment.and_then(|i| segments.get(i)), p.value) else { continue };
        let cle = if !s.is_total {
            format!("{prefixe}|{}", s.display_name)
        } else if prefixe == "boutique" {
            TOTAL.into()
        } else {
            continue;
        };
        let Some(le) = chrono::DateTime::from_timestamp(p.cohort as i64, 0) else { continue };
        // minuit UTC du jour : la date UTC est le jour du graphique
        let jour = le.format("%Y-%m-%d").to_string();
        let case = &mut a.lignes.entry(cle).or_default().entry(jour).or_default()[definition];
        *case = Some((v * 100.0).round() / 100.0);
    }
    Ok(())
}

pub async fn lire(b: &Business, cle: &str, ctx: &Contexte) -> Res<Argent> {
    let lire = |chemin: String| {
        let r = Requete::get(format!("{}{chemin}", revenuecat::BASE)).jeton(cle);
        async move { ctx.http.donnees(&r).await }
    };
    let projet = revenuecat::projet(&lire("/projects".into()).await?, &b.nom)?;
    let aujourdhui = jour::aujourdhui();
    let depuis = jour::decale(&aujourdhui, 1 - HISTORIQUE);
    let mut a = Argent { lu: jour::iso(&jour::maintenant()), depuis: depuis.clone(), ..Argent::default() };
    for (prefixe, segment) in DECOUPAGES {
        for (i, definition) in DEFINITIONS.iter().enumerate() {
            // les remboursements ne se détaillent qu'au total et par boutique
            if i == AVANT && prefixe != "boutique" {
                continue;
            }
            tokio::time::sleep(PAUSE).await;
            let selection = format!("%7B%22revenue_type%22%3A%22{definition}%22%7D");
            let data = lire(format!("/projects/{projet}/charts/revenue?resolution=0&start_date={depuis}&end_date={aujourdhui}\
                &currency=EUR&segment={segment}&selectors={selection}")).await?;
            ajouter(&mut a, &data, prefixe, i)?;
        }
    }
    for (i, definition) in DEFINITIONS[BRUT..].iter().enumerate() {
        tokio::time::sleep(PAUSE).await;
        let selection = format!("%7B%22revenue_type%22%3A%22{definition}%22%7D");
        let data = lire(format!("/projects/{projet}/charts/mrr?resolution=0&start_date={}&end_date={aujourdhui}\
            &currency=EUR&selectors={selection}", jour::decale(&aujourdhui, -2))).await?;
        a.mrr[i] = dernier(&data)?;
    }
    Ok(a)
}

/// La dernière valeur de la première mesure d'un graphique non segmenté.
pub fn dernier(data: &[u8]) -> Res<Option<f64>> {
    let j: Value = decoder(data)?;
    Ok(j["values"].as_array().into_iter().flatten()
        .filter(|v| v["measure"].as_i64() == Some(0))
        .filter_map(|v| Some((v["cohort"].as_f64()?, v["value"].as_f64()?)))
        .max_by(|a, b| a.0.total_cmp(&b.0))
        .map(|x| x.1))
}

pub struct SourceArgent;

#[async_trait]
impl Source for SourceArgent {
    fn id(&self) -> &'static str { "argent" }
    fn nom(&self) -> &'static str { "Argent brut et net" }
    fn cadence(&self) -> i64 { 30 * 60 }

    async fn collecte(&self, ctx: &Contexte) -> Res<usize> {
        let mut configures = 0;
        let mut lignes = 0;
        // un réglage unique : le premier business qui a la clé et une base Supabase
        for b in ctx.businesses.iter().filter(|b| b.config.supabase_url.is_some()).take(1) {
            let cle = match ctx.secrets.valeur(revenuecat::NOM_CLE, b).await {
                Ok(c) => c,
                Err(Erreur::NonConfigure(_)) => continue,
                Err(e) => return Err(revenuecat::nomme(e, b)),
            };
            configures += 1;
            let a = lire(b, &cle, ctx).await.map_err(|e| revenuecat::nomme(e, b))?;
            ctx.store.regler(REGLAGE, Some(&serde_json::to_string(&a)?))?;
            lignes += a.lignes.len();
            // pour les invités ; un échec se voit dans Santé, la lecture locale est déjà rangée
            supabase::ecrire_argent(b, ctx, &json!(a)).await.map_err(|e| revenuecat::nomme(e, b))?;
        }
        if configures == 0 {
            return Err(Erreur::NonConfigure(format!("aucun business avec {} et une base Supabase", revenuecat::NOM_CLE)));
        }
        Ok(lignes)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn range_les_segments_et_somme() {
        let g = |v: f64| format!(r#"{{"segments":[{{"display_name":"Total","is_total":true}},{{"display_name":"App Store"}}],
            "values":[{{"cohort":1796083200,"measure":0,"segment":0,"value":{v}}},{{"cohort":1796083200,"measure":0,"segment":1,"value":4}},
            {{"cohort":1796083200,"measure":1,"segment":0,"value":99}}]}}"#);
        let mut a = Argent { depuis: "2026-11-01".into(), ..Argent::default() };
        ajouter(&mut a, g(10.0).as_bytes(), "boutique", BRUT).unwrap();
        ajouter(&mut a, g(6.0).as_bytes(), "boutique", NET).unwrap();
        assert_eq!(a.somme(TOTAL, "2026-11-01", "2026-12-31"), Some([None, Some(10.0), None, Some(6.0)]));
        assert_eq!(a.somme("boutique|App Store", "2026-11-01", "2026-12-31").unwrap()[BRUT], Some(4.0));
        assert_eq!(a.somme(TOTAL, "2026-10-01", "2026-12-31"), None);
        assert_eq!(a.somme("pays|France", "2026-11-01", "2026-12-31"), None);
    }
}
