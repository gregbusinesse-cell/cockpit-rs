//! L'écran Équipe : l'accès intégré ou la connexion d'un invité par code e-mail (docs/sources/equipe.md). La connexion et la
//! déconnexion redémarrent l'app, qui s'ouvre alors sur l'autre base.
use crate::commandes::{texte, Rep};
use crate::Etat;
use noyau::equipe;
use serde::Serialize;
use tauri::{AppHandle, State};

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct VueEquipe {
    invite: bool,
    /// L'accès vient de l'installeur privé : rien à saisir ni à déconnecter.
    integre: bool,
    email: Option<String>,
    /// La clé qui publie l'instantané est dans le coffre : ce Cockpit est celui du propriétaire.
    proprietaire: bool,
}

#[tauri::command]
pub async fn equipe_etat(etat: State<'_, Etat>) -> Rep<VueEquipe> {
    let email = equipe::session().map_err(texte)?.map(|s| s.email);
    let proprietaire = !etat.invite && etat.store.businesses().map_err(texte)?.iter()
        .any(|b| etat.collecteur.secrets.dans_trousseau(noyau::sources::supabase::NOM_CLE, b));
    let integre = etat.invite && equipe::jeton().map_err(texte)?.is_some();
    Ok(VueEquipe { invite: etat.invite, integre, email, proprietaire })
}

#[tauri::command]
pub async fn equipe_demander_code(etat: State<'_, Etat>, email: String) -> Rep<()> {
    equipe::demander_code(&etat.collecteur.http, &email).await.map_err(texte)
}

#[tauri::command]
pub async fn equipe_verifier_code(app: AppHandle, etat: State<'_, Etat>, email: String, code: String) -> Rep<()> {
    equipe::verifier_code(&etat.collecteur.http, &email, &code).await.map_err(texte)?;
    app.restart();
}

#[tauri::command]
pub async fn equipe_quitter(app: AppHandle, etat: State<'_, Etat>) -> Rep<()> {
    if etat.invite {
        equipe::quitter(&etat.store).map_err(texte)?;
        app.restart();
    }
    Ok(())
}
