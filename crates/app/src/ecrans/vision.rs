//! Vision : le rapport quotidien écrit par un agent dans la table Supabase `cockpit_vision` (date, contenu JSON,
//! docs/VISION_FORMAT.md). Lu à la demande, en lecture seule, avec la clé de la source Supabase ; une table absente
//! ou vide rend `{"etat": "absent"}` ou `{"etat": "vide"}`, jamais une erreur.
use crate::commandes::{texte, Rep};
use crate::Etat;
use noyau::collecte::Requete;
use noyau::erreur::Erreur;
use serde_json::{json, Value};
use tauri::State;

/// Le dernier rapport et l'historique : 30 jours au plus.
const JOURS: usize = 30;

#[tauri::command]
pub async fn vision_rapport(etat: State<'_, Etat>, business: Option<String>) -> Rep<Value> {
    let l = crate::ecrans::lectures(&etat.store, business.as_deref())?;
    let b = l.businesses.iter().find(|b| b.config.supabase_url.is_some()).cloned()
        .ok_or("Ce business n'a pas d'adresse Supabase (Réglages, ou la graine : supabaseUrl).")?;
    // un invité `complet` lit la copie publiée par le propriétaire (noyau::equipe::complet)
    if etat.invite {
        let v = etat.store.reglage(&format!("{}{}", noyau::equipe::complet::REGLAGE_VISION, b.id)).map_err(texte)?;
        return Ok(v.and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_else(|| json!({"etat": "vide"})));
    }
    let url = b.config.supabase_url.as_deref().unwrap_or_default().trim_end_matches('/').to_string();
    let ctx = etat.collecteur.contexte().map_err(texte)?;
    let cle = ctx.secrets.valeur(noyau::sources::supabase::NOM_CLE, &b).await.map_err(texte)?;
    let r = Requete::get(format!("{url}/rest/v1/cockpit_vision?select=date,contenu,maj&order=date.desc&limit={JOURS}"))
        .jeton(&cle).entete("apikey", &cle).delai(30);
    match ctx.http.json::<Vec<Value>>(&r).await {
        Ok(lignes) if lignes.is_empty() => Ok(json!({"etat": "vide"})),
        Ok(lignes) => Ok(json!({"etat": "ok", "rapports": lignes})),
        // table pas encore créée : PostgREST répond 404 (PGRST205) ou 42P01
        Err(Erreur::Http(code, m)) if code == 404 || m.contains("PGRST205") || m.contains("42P01") => Ok(json!({"etat": "absent"})),
        Err(e) => Err(texte(e)),
    }
}
