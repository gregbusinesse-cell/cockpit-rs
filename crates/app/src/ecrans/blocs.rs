//! Data, « Tableau de bord » : les trois blocs Onboarding, Paywall et In-app calculés par la source `blocs`
//! (crates/noyau/src/sources/blocs.rs) et rangés dans son réglage. Au tout premier affichage, avant son premier passage,
//! la commande fait le calcul elle-même.
use crate::commandes::{texte, Rep};
use crate::Etat;
use noyau::sources::blocs;
use tauri::State;

#[tauri::command]
pub async fn blocs(etat: State<'_, Etat>, business: Option<String>) -> Rep<serde_json::Value> {
    let l = crate::ecrans::lectures(&etat.store, business.as_deref())?;
    let b = l.businesses.iter().find(|b| b.config.supabase_url.is_some()).cloned()
        .ok_or("Ce business n'a pas d'adresse Supabase (Réglages, ou la graine : supabaseUrl).")?;
    if let Some(v) = etat.store.reglage(&blocs::reglage(&b.id)).map_err(texte)? {
        return serde_json::from_str(&v).map_err(texte);
    }
    if etat.invite {
        return Err("Le Tableau de bord n'a pas encore été publié par le Cockpit du propriétaire.".into());
    }
    let ctx = etat.collecteur.contexte().map_err(texte)?;
    let cle = ctx.secrets.valeur(noyau::sources::supabase::NOM_CLE, &b).await.map_err(texte)?;
    let v = blocs::lire_et_calculer(&b, &cle, &ctx).await.map_err(texte)?;
    etat.store.regler(&blocs::reglage(&b.id), Some(&v.to_string())).map_err(texte)?;
    Ok(v)
}
