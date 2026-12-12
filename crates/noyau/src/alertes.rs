//! Les alertes : les faits lus dans Supabase (`cockpit_stats.sante`) comparés à des seuils réglables. La liste est
//! gardée dans le réglage `alertes.etat` ; une alerte nouvelle est notifiée une fois. Voir docs/sources/supabase.md.
use serde::{Deserialize, Serialize};
use serde_json::Value;

pub const REGLAGE_ETAT: &str = "alertes.etat";
pub const REGLAGE_SEUILS: &str = "alertes.seuils";

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Seuils {
    /// Base et stockage : part du quota inclus qui déclenche l'alerte, en %.
    pub quota_pct: f64,
    pub base_go: f64,
    pub stockage_go: f64,
    /// Croissance de la base depuis la veille, en Mo.
    pub croissance_mo: f64,
    pub connexions_pct: f64,
    /// Part des lectures servies par la mémoire sous laquelle le disque travaille trop, en %.
    pub cache_min_pct: f64,
    /// Plafonds de dépense IA, en % consommés.
    pub ia_pct: f64,
    /// Une fonction alerte à partir de ce nombre d'erreurs...
    pub erreurs: f64,
    /// ... si elles pèsent au moins cette part de ses appels sur 24 h, en %.
    pub erreurs_pct: f64,
    /// Erreurs réseau remontées par l'app en une heure.
    pub reseau_app_heure: f64,
}

impl Default for Seuils {
    fn default() -> Self {
        Seuils {
            quota_pct: 80.0, base_go: 8.0, stockage_go: 100.0, croissance_mo: 500.0, connexions_pct: 75.0,
            cache_min_pct: 95.0, ia_pct: 80.0, erreurs: 20.0, erreurs_pct: 20.0, reseau_app_heure: 300.0,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Alerte {
    /// Stable tant que le problème dure : sert à ne notifier qu'une fois.
    pub cle: String,
    pub grave: bool,
    pub titre: String,
    pub message: String,
    /// ISO ; quand le problème a commencé, ou quand Cockpit l'a vu pour la première fois.
    pub depuis: Option<String>,
    /// ISO ; la dernière manifestation connue.
    pub dernier: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct Etat {
    pub lu: String,
    pub alertes: Vec<Alerte>,
    /// Les contrôles passés, en une ligne chacun.
    pub reperes: Vec<String>,
    /// Les alertes terminées d'elles-mêmes ou réglées, de la plus récente à la plus ancienne (30 jours, 100 au plus).
    #[serde(default)]
    pub historique: Vec<Passee>,
    /// Les clés des alertes cochées « Réglé » dans Santé : elles n'allument plus la pastille. Une clé part d'ici
    /// quand son alerte disparaît d'elle-même.
    #[serde(default)]
    pub reglees: Vec<String>,
}

impl Etat {
    /// Les alertes en cours que personne n'a cochées : ce que compte la pastille de l'onglet Santé.
    pub fn a_regler(&self) -> usize { self.alertes.iter().filter(|a| !self.reglees.contains(&a.cle)).count() }
}

/// Une alerte qui a duré de `debut` à `fin` (ISO), pour voir après coup ce qui s'est passé.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Passee {
    pub cle: String,
    pub grave: bool,
    pub titre: String,
    pub message: String,
    pub debut: Option<String>,
    pub fin: String,
}

/// L'historique gardé : 30 jours, 100 alertes au plus.
const HISTORIQUE_JOURS: i64 = 30;
const HISTORIQUE_MAX: usize = 100;

fn nouvelle(cle: &str, grave: bool, titre: String, message: String) -> Alerte {
    Alerte { cle: cle.into(), grave, titre, message, depuis: None, dernier: None }
}

/// Les alertes et les repères tirés des faits.
pub fn evaluer(f: &Value, s: &Seuils) -> (Vec<Alerte>, Vec<String>) {
    let mut a = Vec::new();
    let mut r = Vec::new();
    let n = |v: &Value| v.as_f64();
    let texte = |v: &Value| v.as_str().map(String::from);

    if let Some(mo) = n(&f["base_mo"]) {
        let pct = 100.0 * mo / 1024.0 / s.base_go;
        r.push(format!("Base de données : {:.1} Go sur {:.0} Go ({pct:.0} %)", mo / 1024.0, s.base_go));
        if pct >= s.quota_pct {
            a.push(nouvelle("base", pct >= 95.0, "Base de données proche de la limite".into(),
                            format!("{:.1} Go sur {:.0} Go inclus ({pct:.0} %).", mo / 1024.0, s.base_go)));
        }
        if let Some(hier) = n(&f["base_hier_mo"]).filter(|h| mo - h >= s.croissance_mo) {
            a.push(nouvelle("base.croissance", false, "La base a beaucoup grossi".into(),
                            format!("+{:.0} Mo depuis le relevé de la veille ({:.1} Go aujourd'hui).", mo - hier, mo / 1024.0)));
        }
    }
    if let Some(octets) = n(&f["usage"]["stockage_octets"]) {
        let go = octets / 1_073_741_824.0;
        let pct = 100.0 * go / s.stockage_go;
        r.push(format!("Stockage de fichiers : {go:.1} Go sur {:.0} Go ({pct:.0} %)", s.stockage_go));
        if pct >= s.quota_pct {
            a.push(nouvelle("stockage", pct >= 95.0, "Stockage de fichiers proche de la limite".into(),
                            format!("{go:.1} Go sur {:.0} Go ({pct:.0} %).", s.stockage_go)));
        }
    }
    if let (Some(c), Some(max)) = (n(&f["connexions"]), n(&f["connexions_max"]).filter(|m| *m > 0.0)) {
        r.push(format!("Connexions à la base : {c:.0} sur {max:.0}"));
        if 100.0 * c / max >= s.connexions_pct {
            a.push(nouvelle("connexions", false, "Beaucoup de connexions à la base".into(), format!("{c:.0} sur {max:.0}.")));
        }
    }
    if let Some(cache) = n(&f["cache_pct"]) {
        r.push(format!("Lectures servies par la mémoire (24 h) : {cache:.1} %"));
        if cache < s.cache_min_pct {
            a.push(nouvelle("cache", false, "Le disque de la base travaille trop (budget Disk IO)".into(),
                            format!("Sur 24 h, seulement {cache:.1} % des lectures viennent de la mémoire (seuil {:.0} %).", s.cache_min_pct)));
        }
    }
    let ia = &f["ia"];
    if ia.is_object() {
        if ia["actif"] == false {
            a.push(nouvelle("ia.coupee", false, "Recherche IA coupée".into(), "ai_budget_settings est désactivé.".into()));
        }
        for (cle, nom, depense, max) in [("ia.jour", "du jour", &ia["jour_usd"], &ia["jour_max_usd"]),
                                         ("ia.mois", "du mois", &ia["mois_usd"], &ia["mois_max_usd"])] {
            if let (Some(d), Some(m)) = (n(depense), n(max).filter(|m| *m > 0.0)) {
                r.push(format!("Plafond IA {nom} : {d:.2} $ sur {m:.2} $"));
                if 100.0 * d / m >= s.ia_pct {
                    a.push(nouvelle(cle, d >= m, format!("Plafond IA {nom} presque atteint"), format!("{d:.2} $ sur {m:.2} $.")));
                }
            }
        }
    }
    for c in f["crons"].as_array().into_iter().flatten() {
        let nom = c["fonction"].as_str().unwrap_or("?");
        let mut x = nouvelle(&format!("cron.{nom}"), true, format!("Tâche planifiée en échec : {nom}"),
                             format!("{:.0} échecs d'affilée. {}", n(&c["n"]).unwrap_or(0.0), c["message"].as_str().unwrap_or("")));
        x.depuis = texte(&c["premier"]);
        x.dernier = texte(&c["dernier"]);
        a.push(x);
    }
    if f["crons"].as_array().is_some_and(|c| c.is_empty()) {
        r.push("Tâches planifiées : aucune en échec sur 24 h".into());
    }
    for c in f["fonctions"].as_array().into_iter().flatten() {
        let nom = c["fonction"].as_str().unwrap_or("?");
        let (erreurs, total) = (n(&c["erreurs"]).unwrap_or(0.0), n(&c["total"]).unwrap_or(0.0));
        let message = c["message"].as_str().unwrap_or("");
        let credit = message.contains(" 402");
        let beaucoup = erreurs >= s.erreurs && 100.0 * erreurs / total.max(1.0) >= s.erreurs_pct;
        let pic = n(&c["erreurs_1h"]).unwrap_or(0.0) >= s.erreurs;
        if !(credit || beaucoup || pic) {
            continue;
        }
        let titre = if credit { format!("Crédit Gemini refusé (erreur 402) : {nom}") } else { format!("Erreurs : {nom}") };
        let succes = c["dernier_succes"].as_str().map(|d| format!(" Dernier succès : {}.", d.get(..16).unwrap_or(d).replace('T', " à ") + " UTC"));
        let mut x = nouvelle(&format!("fonction.{nom}"), credit || pic, titre,
                             format!("{erreurs:.0} erreurs sur {total:.0} appels en 24 h. {message}{}", succes.unwrap_or_default()));
        x.depuis = texte(&c["premier"]);
        x.dernier = texte(&c["dernier"]);
        a.push(x);
    }
    if let Some(reseau) = n(&f["reseau_app_1h"]).filter(|x| *x >= s.reseau_app_heure) {
        a.push(nouvelle("reseau.app", false, "Pic d'erreurs réseau dans l'app".into(), format!("{reseau:.0} en une heure.")));
    }
    let mails = &f["mails"];
    if mails["sain"] == false {
        let mut x = nouvelle("mails", true, "Veille des mails : des envois manquent".into(), mails["problemes"].to_string());
        x.dernier = texte(&mails["at"]);
        a.push(x);
    } else if mails["sain"] == true {
        r.push("Veille des mails : saine".into());
    }
    (a, r)
}

/// L'historique d'après : les alertes d'avant absentes de `actuelles` y entrent, closes à `maintenant`.
pub fn historique(avant: &Etat, actuelles: &[Alerte], maintenant: &str) -> Vec<Passee> {
    let mut h: Vec<Passee> = avant.alertes.iter().filter(|a| !actuelles.iter().any(|x| x.cle == a.cle)).map(|a| Passee {
        cle: a.cle.clone(), grave: a.grave, titre: a.titre.clone(), message: a.message.clone(),
        debut: a.depuis.clone(), fin: maintenant.to_string(),
    }).collect();
    let limite = crate::jour::depuis_iso(maintenant).map(|m| crate::jour::iso(&(m - chrono::Duration::days(HISTORIQUE_JOURS))));
    h.extend(avant.historique.iter().filter(|p| limite.as_ref().is_none_or(|l| p.fin >= *l)).cloned());
    h.truncate(HISTORIQUE_MAX);
    h
}

/// Reprend le début des alertes déjà connues, date les autres, et rend celles qui sont nouvelles.
pub fn suivre(avant: &Etat, mut alertes: Vec<Alerte>, maintenant: &str) -> (Vec<Alerte>, Vec<Alerte>) {
    let mut nouvelles = Vec::new();
    for a in &mut alertes {
        match avant.alertes.iter().find(|x| x.cle == a.cle) {
            Some(x) => a.depuis = x.depuis.clone().or(a.depuis.take()),
            None => {
                a.depuis.get_or_insert_with(|| maintenant.to_string());
                nouvelles.push(a.clone());
            }
        }
    }
    alertes.sort_by_key(|a| !a.grave);
    (alertes, nouvelles)
}

/// Les coches gardées : seulement celles dont l'alerte dure encore.
pub fn reglees(avant: &Etat, actuelles: &[Alerte]) -> Vec<String> {
    avant.reglees.iter().filter(|c| actuelles.iter().any(|a| &a.cle == *c)).cloned().collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn credit_refuse_quota_et_nouveaute() {
        let faits = json!({"base_mo": 7500, "crons": [], "fonctions": [
            {"fonction": "ia", "erreurs": 1, "total": 100, "erreurs_1h": 0, "message": "gemini 402", "premier": "2026-11-29T07:00:00Z"},
            {"fonction": "calme", "erreurs": 3, "total": 4, "erreurs_1h": 0, "message": "x"}]});
        let (a, _) = evaluer(&faits, &Seuils::default());
        assert_eq!(a.iter().map(|x| x.cle.as_str()).collect::<Vec<_>>(), ["base", "fonction.ia"]);
        let (suivies, nouvelles) = suivre(&Etat::default(), a.clone(), "2026-11-30T00:00:00Z");
        assert_eq!(nouvelles.len(), 2);
        let (_, encore) = suivre(&Etat { alertes: suivies, ..Default::default() }, a, "2026-11-30T01:00:00Z");
        assert!(encore.is_empty());
    }

    #[test]
    fn alerte_partie_va_dans_l_historique() {
        let faits = json!({"cache_pct": 90.0});
        let (a, _) = evaluer(&faits, &Seuils::default());
        let (suivies, _) = suivre(&Etat::default(), a, "2026-12-08T10:00:00Z");
        let avant = Etat { alertes: suivies, ..Default::default() };
        assert!(historique(&avant, &avant.alertes, "2026-12-08T10:15:00Z").is_empty());
        let h = historique(&avant, &[], "2026-12-08T11:00:00Z");
        assert_eq!(h.len(), 1);
        assert_eq!((h[0].cle.as_str(), h[0].debut.as_deref(), h[0].fin.as_str()), ("cache", Some("2026-12-08T10:00:00Z"), "2026-12-08T11:00:00Z"));
        let coche = Etat { alertes: avant.alertes.clone(), reglees: vec!["cache".into()], ..Default::default() };
        assert_eq!(coche.a_regler(), 0);
        assert_eq!(reglees(&coche, &coche.alertes), ["cache"]);
        assert!(reglees(&coche, &[]).is_empty());
        let vieux = Etat { historique: h, ..Default::default() };
        assert!(historique(&vieux, &[], "2027-02-01T00:00:00Z").is_empty());
    }
}
