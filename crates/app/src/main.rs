//! Cockpit, l'app de bureau (Windows, Mac, Linux) : la fenêtre, le tray, la collecte en fond.
//! L'interface est dans `ui/` ; elle ne parle qu'aux commandes de `commandes.rs` et de `ecrans/`, jamais au réseau.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod commandes;
mod ecrans;
mod hote;
mod maj;
mod tray;

use noyau::collecte::collecteur::Collecteur;
use noyau::store::Store;
use std::sync::Arc;
use std::time::Duration;
#[cfg(target_os = "macos")]
use tauri::RunEvent;
use tauri::{Emitter, Manager, WindowEvent};

/// Ce que partagent les commandes.
pub struct Etat {
    pub store: Arc<Store>,
    pub collecteur: Arc<Collecteur>,
    /// Un accès d'équipe est ouvert : base à part, aucune collecte, lecture seule.
    pub invite: bool,
}

/// L'événement envoyé à l'interface quand la base change ou qu'une source démarre ou finit.
const EVENEMENT: &str = "cockpit";
const ENTRE_DEUX_PARTAGES: u64 = 60;

fn main() {
    maj::graine_par_defaut();
    let invite = match noyau::equipe::ouvrir_l_acces() {
        Ok(oui) => oui,
        Err(e) => {
            eprintln!("accès d'équipe : {e}");
            false
        }
    };
    let ouverture = if invite { Store::ouvrir_a(&noyau::equipe::base_invite(), None) } else { Store::ouvrir() };
    let store = match ouverture {
        Ok(s) => Arc::new(s),
        Err(e) => {
            eprintln!("Cockpit ne démarre pas : {e}");
            std::process::exit(1);
        }
    };
    let pages = hote::Pages::default();
    let veille = pages.clone();
    tauri::Builder::default()
        .menu(menu)
        .plugin(tauri_plugin_notification::init())
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_updater::Builder::new().build())
        .plugin(
            tauri::plugin::Builder::<tauri::Wry, ()>::new("veille")
                .invoke_handler(tauri::generate_handler![commandes::message])
                .setup(move |app, _| {
                    app.manage(veille);
                    Ok(())
                })
                .build(),
        )
        .setup(move |app| {
            let hote = Arc::new(hote::HoteApp { app: app.handle().clone(), pages });
            let collecteur = Collecteur::new(store.clone(), noyau::sources::toutes(), hote);
            if invite {
                collecteur.couper();
            }
            app.manage(Etat { store: store.clone(), collecteur: collecteur.clone(), invite });
            app.manage(ecrans::barre::EtatBarre::default());
            tenir_dans_l_ecran(app.handle());
            app.asset_protocol_scope().allow_directory(noyau::chemins::cache(), true)?;
            tray::creer(app.handle())?;
            maj::surveiller(app.handle().clone());
            let poignee = app.handle().clone();
            tauri::async_runtime::spawn(async move {
                if invite {
                    tauri::async_runtime::spawn(lire_l_equipe(store.clone(), collecteur.clone()));
                } else {
                    collecteur.demarrer();
                    tauri::async_runtime::spawn(publier_pour_l_equipe(store.clone(), collecteur.clone()));
                }
                surveiller(poignee, store, collecteur).await;
            });
            Ok(())
        })
        .on_window_event(|fenetre, e| {
            // fermer la fenêtre garde l'app dans le tray, comme la barre de menus du Mac
            if let WindowEvent::CloseRequested { api, .. } = e {
                if fenetre.label() == "main" {
                    api.prevent_close();
                    if let Err(e) = fenetre.hide() {
                        eprintln!("fenêtre : {e}");
                    }
                }
            }
        })
        .invoke_handler(ecrans::commandes())
        .build(tauri::generate_context!())
        .unwrap_or_else(|e| {
            eprintln!("Cockpit ne démarre pas : {e}");
            std::process::exit(1);
        })
        .run(|_app, _e| {
            // le clic sur l'icône du Dock (Mac) ; ailleurs, c'est le tray qui remontre la fenêtre
            #[cfg(target_os = "macos")]
            if let RunEvent::Reopen { .. } = _e {
                tray::montrer(_app);
            }
        });
}

/// La barre des menus du Mac, en français (celle de Tauri est en anglais). Windows n'a pas de menu : la fenêtre
/// dessine sa propre barre.
fn menu(app: &tauri::AppHandle) -> tauri::Result<tauri::menu::Menu<tauri::Wry>> {
    use tauri::menu::{Menu, PredefinedMenuItem as P, Submenu};
    if !cfg!(target_os = "macos") {
        return Menu::new(app);
    }
    let cockpit = Submenu::with_items(app, "Cockpit", true, &[
        &P::about(app, Some("À propos de Cockpit"), None)?,
        &P::separator(app)?,
        &P::hide(app, Some("Masquer Cockpit"))?,
        &P::hide_others(app, Some("Masquer les autres"))?,
        &P::show_all(app, Some("Tout afficher"))?,
        &P::separator(app)?,
        &P::quit(app, Some("Quitter Cockpit"))?,
    ])?;
    let edition = Submenu::with_items(app, "Édition", true, &[
        &P::undo(app, Some("Annuler"))?,
        &P::redo(app, Some("Rétablir"))?,
        &P::separator(app)?,
        &P::cut(app, Some("Couper"))?,
        &P::copy(app, Some("Copier"))?,
        &P::paste(app, Some("Coller"))?,
        &P::select_all(app, Some("Tout sélectionner"))?,
    ])?;
    let fenetre = Submenu::with_items(app, "Fenêtre", true, &[
        &P::minimize(app, Some("Réduire"))?,
        &P::maximize(app, Some("Zoom"))?,
        &P::fullscreen(app, Some("Plein écran"))?,
        &P::separator(app)?,
        &P::close_window(app, Some("Fermer la fenêtre"))?,
    ])?;
    Menu::with_items(app, &[&cockpit, &edition, &fenetre])
}

/// La hauteur d'écran, en points, sous laquelle la fenêtre de 920 points ne tient pas, barre des tâches comprise.
const ECRAN_TROP_BAS: f64 = 980.0;

/// Une taille « normale » sensée pour l'écran (celle de la config, réduite si l'écran est petit) et centrée.
fn forcer_taille_normale(fenetre: &tauri::WebviewWindow) {
    let Ok(Some(ecran)) = fenetre.current_monitor() else { return };
    let echelle = ecran.scale_factor();
    let (ew, eh) = (f64::from(ecran.size().width) / echelle, f64::from(ecran.size().height) / echelle);
    let largeur = 1320_f64.min(ew * 0.92).max(1080_f64.min(ew));
    let hauteur = 920_f64.min(eh - 80.0).max(720_f64.min(eh));
    let _ = fenetre.set_size(tauri::LogicalSize::new(largeur, hauteur));
    let _ = fenetre.center();
}

/// Après « restaurer » : si Windows rend un petit carré (fenêtre ouverte agrandie, jamais vue à sa taille normale), on la remet à
/// une taille normale ; sinon on laisse la taille d'avant.
pub fn verifier_taille_restauree(fenetre: &tauri::WebviewWindow) {
    let (Ok(Some(ecran)), Ok(taille)) = (fenetre.current_monitor(), fenetre.inner_size()) else { return };
    let echelle = ecran.scale_factor();
    let (l, h) = (f64::from(taille.width) / echelle, f64::from(taille.height) / echelle);
    let (ew, eh) = (f64::from(ecran.size().width) / echelle, f64::from(ecran.size().height) / echelle);
    if l < 1080_f64.min(ew) - 1.0 || h < 600_f64.min(eh) - 1.0 || l > ew + 1.0 || h > eh + 1.0 {
        forcer_taille_normale(fenetre);
    }
}

/// Sur un portable (1080 pixels à 125 % : 864 points) le bas de la fenêtre sortait de l'écran : elle s'ouvre agrandie.
fn tenir_dans_l_ecran(app: &tauri::AppHandle) {
    let Some(fenetre) = app.get_webview_window("main") else { return };
    if let Ok(Some(ecran)) = fenetre.current_monitor() {
        if f64::from(ecran.size().height) / ecran.scale_factor() < ECRAN_TROP_BAS {
            // d'abord une taille normale sensée : c'est elle que « restaurer » rendra plus tard
            forcer_taille_normale(&fenetre);
            if let Err(e) = fenetre.maximize() {
                eprintln!("fenêtre : {e}");
            }
        }
    }
}

/// Un invité relit les chiffres partagés à l'ouverture puis toutes les minutes (seuls les morceaux changés sont rapatriés).
async fn lire_l_equipe(store: Arc<Store>, collecteur: Arc<Collecteur>) {
    loop {
        if let Err(e) = noyau::equipe::synchroniser(&collecteur.http, &store).await {
            eprintln!("équipe : {e}");
        }
        tokio::time::sleep(Duration::from_secs(ENTRE_DEUX_PARTAGES)).await;
    }
}

/// Le propriétaire publie après ses collectes : au plus toutes les minutes, et seulement si la base a changé.
async fn publier_pour_l_equipe(store: Arc<Store>, collecteur: Arc<Collecteur>) {
    // le temps des premières collectes
    tokio::time::sleep(Duration::from_secs(90)).await;
    let mut publiee = u64::MAX;
    loop {
        if store.version() != publiee && collecteur.en_cours().is_empty() {
            match noyau::equipe::publier(&collecteur).await {
                Ok(_) => publiee = store.version(),
                Err(e) => eprintln!("publication pour l'équipe : {e}"),
            }
            tokio::time::sleep(Duration::from_secs(ENTRE_DEUX_PARTAGES)).await;
        } else {
            tokio::time::sleep(Duration::from_secs(20)).await;
        }
    }
}

/// Prévient l'interface à chaque écriture de la base et à chaque source qui démarre ou finit ; met le tray à jour.
async fn surveiller(app: tauri::AppHandle, store: Arc<Store>, collecteur: Arc<Collecteur>) {
    let mut vu = (u64::MAX, Vec::new());
    loop {
        let mut en_cours: Vec<String> = collecteur.en_cours().into_iter().collect();
        en_cours.sort();
        let etat = (store.version(), en_cours);
        if etat != vu {
            if let Err(e) = app.emit(EVENEMENT, serde_json::json!({ "version": etat.0, "enCours": etat.1 })) {
                eprintln!("événement : {e}");
            }
            if etat.0 != vu.0 {
                tray::actualiser(&app);
            }
            vu = etat;
        }
        tokio::time::sleep(Duration::from_millis(400)).await;
    }
}
