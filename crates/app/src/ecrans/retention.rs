//! L'écran Rétention : qui revient dans l'app, combien de temps, pour quoi faire. Lu à la demande dans Supabase
//! (`cockpit_stats_retention`, docs/sources/supabase.md), avec le churn des abonnés de RevenueCat, gardé cinq minutes
//! par jeu de filtres.
use crate::commandes::{texte, Rep};
use crate::Etat;
use noyau::sources::{revenuecat, supabase};
use serde_json::{json, Value};
use std::sync::Mutex;
use std::time::{Duration, Instant};
use tauri::State;

const GARDE: Duration = Duration::from_secs(300);
static CACHE: Mutex<Vec<(String, Instant, Value)>> = Mutex::new(Vec::new());

/// `plateforme` : ios ou android ; `payant` : true pour les abonnés ; `restriction` : une restriction de la liste de
/// l'appareil ; `source` : la réponse à « comment as-tu connu l'app ». Absent = tous.
#[allow(clippy::too_many_arguments)]
#[tauri::command]
pub async fn retention(etat: State<'_, Etat>, business: Option<String>, plateforme: Option<String>, pays: Option<String>,
                       payant: Option<bool>, restriction: Option<String>, version: Option<String>,
                       source: Option<String>) -> Rep<Value> {
    if etat.invite {
        return Err("La rétention se lit avec la clé Supabase du propriétaire : elle n'est pas publiée aux invités.".into());
    }
    let l = crate::ecrans::lectures(&etat.store, business.as_deref())?;
    let b = l.businesses.iter().find(|b| b.config.supabase_url.is_some()).cloned()
        .ok_or("Ce business n'a pas d'adresse Supabase (Réglages, ou la graine : supabaseUrl).")?;
    let filtres = json!({"p_boutique": plateforme, "p_pays": pays, "p_payant": payant, "p_restriction": restriction,
                         "p_version": version, "p_source": source});
    let cle = format!("{}|{filtres}", b.id);
    if let Some(v) = CACHE.lock().ok().and_then(|c| c.iter().find(|x| x.0 == cle && x.1.elapsed() < GARDE).map(|x| x.2.clone())) {
        return Ok(v);
    }
    let ctx = etat.collecteur.contexte().map_err(texte)?;
    let (chiffres, rc) = tokio::join!(supabase::retention(&b, &ctx, &filtres), revenuecat::indicateurs(&b, &ctx));
    let mut v = chiffres.map_err(texte)?;
    // le churn de RevenueCat n'existe que pour tous les abonnés : l'écran le dit quand un filtre est posé
    v["churn"] = match rc {
        Ok(r) => json!({"taux": r["churn"], "mois": r["churnMois"]}),
        Err(e) => json!({"erreur": e.to_string()}),
    };
    if let Ok(mut c) = CACHE.lock() {
        c.retain(|x| x.0 != cle && x.1.elapsed() < GARDE);
        c.push((cle, Instant::now(), v.clone()));
    }
    Ok(v)
}
