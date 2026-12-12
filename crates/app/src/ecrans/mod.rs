//! Les commandes des écrans : chacune rend la lecture toute faite d'un écran, que l'interface ne fait qu'afficher.
//! Un fichier par écran ; chaque commande prend `business: Option<String>` (None = tous) quand l'écran en dépend.
pub mod accueil;
pub mod apps;
pub mod argent;
pub mod barre;
pub mod blocs;
pub mod data;
pub mod equipe;
pub mod outils;
pub mod palette;
pub mod reglages;
pub mod retention;
pub mod sante;
pub mod sav;
pub mod veille;
pub mod videos;
pub mod vision;

use crate::commandes::{self, texte, Rep};
use noyau::lecture::Lectures;
use noyau::metrique::Boutique;
use noyau::store::Store;

/// Les lectures des business affichés (tous, ou celui choisi), sur le store choisi (réglage `boutique`).
pub fn lectures<'a>(store: &'a Store, business: Option<&str>) -> Rep<Lectures<'a>> {
    let tous = store.businesses().map_err(texte)?;
    let affiches = match business.and_then(|id| tous.iter().find(|b| b.id == id)) {
        Some(b) => vec![b.clone()],
        None => tous,
    };
    let mut l = Lectures::new(&store.db, affiches);
    l.boutique = store.reglage("boutique").map_err(texte)?.as_deref().and_then(Boutique::depuis);
    Ok(l)
}

/// Le pays du store choisi sur l'Accueil et Data (réglage `pays`) ; None = tous.
pub fn pays_choisi(store: &Store) -> Rep<Option<String>> {
    Ok(store.reglage("pays").map_err(texte)?.filter(|p| noyau::metrique::PAYS_STORE.contains(&p.as_str())
        || (p.len() == 2 && p.chars().all(|c| c.is_ascii_uppercase()))))
}

/// Ce que dit le sous-titre quand un pays est choisi.
pub fn avec_pays(sous_titre: String, pays: Option<&str>) -> String {
    match pays {
        Some(p) => format!("{sous_titre}. Pays du store : {p} ; seuls le revenu, les achats et les essais ont ce pays, depuis le 27 nov. à midi (jours entiers à partir du 28)."),
        None => sous_titre,
    }
}

/// Ce que montre l'icône du tray : le nombre de choses à traiter et les chiffres du jour.
pub struct ResumeTray {
    pub a_traiter: usize,
    pub bulle: String,
}

pub fn resume_tray(store: &Store) -> ResumeTray {
    let resume = lectures(store, None).and_then(|l| l.resume_widget().map_err(texte));
    match resume {
        Ok(r) => ResumeTray {
            a_traiter: r.a_traiter.max(0) as usize,
            bulle: format!("Cockpit, aujourd'hui {} ({}), {}", r.revenu, r.hier, r.detail),
        },
        Err(e) => ResumeTray { a_traiter: 0, bulle: format!("Cockpit : {e}") },
    }
}

/// Les seules commandes d'un invité : des lectures, et les réglages de sa propre base. Tout le reste, qui écrit vers
/// une source, lit une clé ou montre un écran non partagé, est refusé ici.
const INVITE: [&str; 27] = [
    "etat", "reglage", "regler", "ecrire_reglage", "relancer", "lien", "musique", "accueil", "data", "arbre", "new_data", "direct", "segments", "suivi", "liens", "argent", "sante",
    "barre", "barre_ouvrir", "barre_cacher", "barre_taille", "quitter", "mise_a_jour", "maj_dispo", "agrandir", "equipe_etat", "equipe_quitter",
];
/// En plus pour un membre `complet` (docs/sources/equipe.md § Accès complet) : tous les écrans, en lecture. Les
/// actions qui écrivent chez une source (répondre au SAV, suivre un compte, relancer…) restent sur l'ordinateur du
/// propriétaire, qui a les clés.
const INVITE_COMPLET: [&str; 11] =
    ["sav", "apps", "videos", "handle_compte", "veille", "fiche_veille", "chercher", "blocs", "vision_rapport", "inapp", "onboarding"];
pub const REFUS_COMPLET: &str =
    "Action réservée au Cockpit du propriétaire (il a les clés) : en accès complet, tout se lit, rien ne part chez les sources.";

/// Ce que l'invité a le droit d'appeler, selon son niveau lu dans sa base.
fn invite_peut(store: &noyau::store::Store, commande: &str) -> Result<(), &'static str> {
    if INVITE.contains(&commande) {
        return Ok(());
    }
    let complet = store.reglage(noyau::equipe::REGLAGE_NIVEAU).ok().flatten().as_deref() == Some("complet");
    match (complet, INVITE_COMPLET.contains(&commande)) {
        (true, true) => Ok(()),
        (true, false) => Err(REFUS_COMPLET),
        _ => Err("Non disponible en mode invité : lecture seule."),
    }
}

pub fn commandes() -> impl Fn(tauri::ipc::Invoke) -> bool + Send + Sync + 'static {
    let toutes: Box<dyn Fn(tauri::ipc::Invoke) -> bool + Send + Sync> = Box::new(tauri::generate_handler![
        commandes::etat,
        commandes::reglage,
        commandes::regler,
        commandes::ecrire_reglage,
        commandes::pause,
        commandes::relancer,
        commandes::mise_a_jour,
        commandes::maj_dispo,
        commandes::agrandir,
        commandes::session,
        commandes::lien,
        commandes::musique,
        reglages::reglages_business,
        reglages::enregistrer_business,
        reglages::supprimer_business,
        reglages::reglages_cles,
        reglages::ranger_cle,
        reglages::effacer_cle,
        reglages::ranger_cle_scrappeur,
        reglages::effacer_cle_scrappeur,
        reglages::reglages_notifs,
        reglages::reglages_collecte,
        reglages::montrer_base,
        reglages::reglages_sessions,
        barre::barre,
        barre::barre_ouvrir,
        barre::barre_cacher,
        barre::barre_taille,
        barre::quitter,
        palette::chercher,
        sante::sante,
        sante::regler_alerte,
        sav::sav,
        outils::outils,
        outils::signalements,
        retention::retention,
        sav::sav_cocher,
        sav::sav_ajouter,
        sav::sav_supprimer,
        apps::apps,
        apps::apps_suivre,
        apps::apps_ne_plus_suivre,
        videos::videos,
        videos::handle_compte,
        videos::suivre_compte,
        videos::activer_compte,
        videos::retirer_compte,
        videos::ouvrir_fiche,
        veille::veille,
        veille::ajouter_mot,
        veille::activer_mot,
        veille::retirer_mot,
        veille::lire_video,
        veille::fiche_veille,
        veille::regler_videos,
        veille::demander_veille,
        accueil::accueil,
        accueil::cocher_tache,
        accueil::ouvrir_notes,
        data::data,
        data::arbre,
        data::new_data,
        data::direct,
        data::segments,
        data::suivi,
        data::liens,
        data::inapp,
        data::onboarding,
        blocs::blocs,
        vision::vision_rapport,
        argent::argent,
        equipe::equipe_etat,
        equipe::equipe_demander_code,
        equipe::equipe_verifier_code,
        equipe::equipe_quitter,
    ]);
    move |appel| {
        use tauri::Manager;
        let etat = appel.message.webview_ref().try_state::<crate::Etat>();
        // sans état, on refuse comme pour un invité ; un invité `complet` lit tout, n'écrit rien chez les sources
        let refus = match etat {
            None => (!INVITE.contains(&appel.message.command())).then_some("Non disponible en mode invité : lecture seule."),
            Some(e) if e.invite => invite_peut(&e.store, appel.message.command()).err(),
            Some(_) => None,
        };
        if let Some(m) = refus {
            appel.resolver.reject(m);
            return true;
        }
        toutes(appel)
    }
}
