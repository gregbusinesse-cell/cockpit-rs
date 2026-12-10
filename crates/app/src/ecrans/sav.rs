//! L'écran À traiter : les tâches ouvertes par genre, l'ajout à la main et les faites. Les signalements de l'app
//! arrivent à part (commande `signalements`, ecrans/outils.rs) : Firebase n'est plus une source.
use super::sante::etat_source;
use crate::commandes::{texte, Rep};
use crate::Etat;
use noyau::jour;
use noyau::lecture::format as F;
use noyau::lecture::LigneTache;
use noyau::modeles::Ton;
use serde::Serialize;
use tauri::State;

/// Les tâches faites montrées, en jours.
const JOURS_FAITES: i64 = 7;
/// Les sources qui écrivent dans `a_traiter` autre chose que le SAV (docs/donnees.md).
const POSEUSES: [&str; 2] = ["asc", "contenu"];

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Sav {
    sous_titre: String,
    /// Les tâches ouvertes autres que le SAV, par genre ; vide, `rien` dit quand leurs sources ont lu.
    groupes: Vec<Groupe>,
    rien: Vec<SourceLue>,
    /// Le business d'une tâche ajoutée : celui affiché s'il est seul.
    ajout: Ajout,
    faites: Vec<Tache>,
}

/// Une pastille : son texte et sa couleur (nom de variable de theme.css).
#[derive(Serialize)]
pub struct Etiquette {
    pub texte: String,
    pub couleur: &'static str,
}

#[derive(Serialize)]
pub struct Groupe {
    titre: &'static str,
    compte: Etiquette,
    taches: Vec<Tache>,
}

#[derive(Serialize)]
pub struct Tache {
    id: String,
    texte: String,
    detail: Option<String>,
    faite: bool,
    alerte: bool,
    pastille: Option<Etiquette>,
    lien: Option<String>,
    supprimable: bool,
}

#[derive(Serialize)]
pub struct SourceLue {
    nom: &'static str,
    couleur: &'static str,
    lu: String,
}

#[derive(Serialize)]
pub struct Ajout {
    business: Option<String>,
    texte: String,
    /// L'échéance proposée : aujourd'hui, en clé de jour.
    jour: String,
}

/// L'écran À traiter.
#[tauri::command]
pub async fn sav(etat: State<'_, Etat>, business: Option<String>) -> Rep<Sav> {
    let l = crate::ecrans::lectures(&etat.store, business.as_deref())?;
    let maintenant = l.maintenant;
    let aujourdhui = jour::cle(&maintenant);
    let en_cours = etat.collecteur.en_cours();
    let passages = l.derniers_passages().map_err(texte)?;
    let lu = |id: &str, jamais: &str| passages.get(id).map(|p| format!("lu {}", F::il_ya(&p.fin, &maintenant))).unwrap_or_else(|| jamais.into());

    // le nom du business d'une tâche, quand « Tous » en montre plusieurs
    let tous = etat.store.businesses().map_err(texte)?;
    let nom_business = |t: &LigneTache| {
        (business.is_none() && tous.len() > 1)
            .then(|| tous.iter().find(|b| Some(&b.id) == t.business.as_ref()).map(|b| b.nom.clone()))
            .flatten()
    };
    let tache = |t: &LigneTache| ligne_tache(t, &aujourdhui, &maintenant, nom_business(t));

    let ouvertes = l.taches().map_err(texte)?;
    let sous_titre = match ouvertes.iter().filter(|t| Genre::de(t).is_some()).count() {
        0 => "Rien à traiter".to_string(),
        1 => "1 tâche à traiter".to_string(),
        n => format!("{n} tâches à traiter"),
    };
    let groupes = ranger(ouvertes, &aujourdhui).into_iter().map(|(g, ts)| Groupe {
        titre: g.titre(),
        compte: Etiquette {
            texte: F::entier(ts.len() as f64),
            couleur: if ts.iter().any(|t| urgente(t, &aujourdhui)) { "ambre" } else { "secondaire" },
        },
        taches: ts.iter().map(tache).collect(),
    }).collect::<Vec<_>>();
    let rien = if groupes.is_empty() {
        etat.collecteur.sources.iter().filter(|s| POSEUSES.contains(&s.id())).map(|s| SourceLue {
            nom: s.nom(),
            couleur: etat_source(passages.get(s.id()), en_cours.contains(s.id())).couleur,
            lu: lu(s.id(), "jamais lue"),
        }).collect()
    } else {
        vec![]
    };
    let seul = (l.businesses.len() == 1).then(|| &l.businesses[0]);

    Ok(Sav {
        sous_titre,
        groupes,
        rien,
        ajout: Ajout {
            business: seul.map(|b| b.id.clone()),
            texte: seul.map(|b| format!("Pour {}", b.nom)).unwrap_or_else(|| "Sans business".into()),
            jour: aujourdhui.clone(),
        },
        faites: l.taches_faites(JOURS_FAITES).map_err(texte)?.iter().filter(|t| Genre::de(t).is_some()).map(tache).collect(),
    })
}

#[tauri::command]
pub async fn sav_cocher(etat: State<'_, Etat>, id: String, fait: bool) -> Rep<()> {
    etat.store.cocher(&id, fait).map_err(texte)?;
    etat.store.a_change();
    Ok(())
}

/// Une tâche à la main ; `echeance` est une clé de jour (`2026-11-19`).
#[tauri::command]
pub async fn sav_ajouter(etat: State<'_, Etat>, texte_tache: String, business: Option<String>, echeance: Option<String>) -> Rep<()> {
    let t = texte_tache.trim();
    if t.is_empty() {
        return Err("tâche vide".into());
    }
    etat.store.ajouter_tache(t, business.as_deref(), echeance.as_deref()).map_err(texte)?;
    etat.store.a_change();
    Ok(())
}

#[tauri::command]
pub async fn sav_supprimer(etat: State<'_, Etat>, id: String) -> Rep<()> {
    etat.store.supprimer_tache(&id).map_err(texte)?;
    etat.store.a_change();
    Ok(())
}

fn ligne_tache(t: &LigneTache, aujourdhui: &str, maintenant: &jour::Date, business: Option<String>) -> Tache {
    let faite = t.fait_le.is_some();
    let detail = [business, t.fait_le.map(|d| format!("fait {}", F::il_ya(&d, maintenant)))].into_iter().flatten().collect::<Vec<_>>();
    Tache {
        id: t.id.clone(),
        texte: t.texte.clone(),
        detail: (!detail.is_empty()).then(|| detail.join(", ")),
        faite,
        alerte: t.ton == Ton::Alerte,
        pastille: if faite { None } else {
            t.pastille(aujourdhui).map(|p| Etiquette {
                couleur: if t.ton == Ton::Alerte || p == "retard" { "ambre" } else { "secondaire" },
                texte: p,
            })
        },
        lien: t.lien.clone(),
        supprimable: t.source == "manuel",
    }
}

/// En alerte, ou échéance passée.
fn urgente(t: &LigneTache, aujourdhui: &str) -> bool {
    t.ton == Ton::Alerte || t.echeance.as_deref().is_some_and(|e| e < aujourdhui)
}

/// Le genre d'une tâche, lu dans son id (`asc:avis:…`, docs/donnees.md), dans l'ordre des panneaux.
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Genre { Avis, Manuel, Verdict, Autre }

impl Genre {
    /// None pour un message ou un retour de l'ancien SAV Firebase, plus montrés.
    fn de(t: &LigneTache) -> Option<Genre> {
        if t.source == "manuel" {
            return Some(Genre::Manuel);
        }
        match t.id.split(':').filter(|s| !s.is_empty()).nth(1) {
            Some("msg" | "retour") => None,
            Some("avis") => Some(Genre::Avis),
            Some("verdict") => Some(Genre::Verdict),
            _ => Some(Genre::Autre),
        }
    }

    fn titre(self) -> &'static str {
        match self {
            Genre::Avis => "Avis App Store",
            Genre::Manuel => "À la main",
            Genre::Verdict => "Verdicts de vidéos",
            Genre::Autre => "Autres",
        }
    }
}

/// Les groupes, ceux qui ont de l'urgent d'abord ; dans un groupe, l'urgent d'abord, l'ordre de `taches()` ensuite.
fn ranger(taches: Vec<LigneTache>, aujourdhui: &str) -> Vec<(Genre, Vec<LigneTache>)> {
    let mut groupes: Vec<(Genre, Vec<LigneTache>)> = vec![];
    for t in taches {
        let Some(g) = Genre::de(&t) else { continue };
        match groupes.iter_mut().find(|(x, _)| *x == g) {
            Some((_, ts)) => ts.push(t),
            None => groupes.push((g, vec![t])),
        }
    }
    for (_, ts) in &mut groupes {
        ts.sort_by_key(|t| !urgente(t, aujourdhui));
    }
    groupes.sort_by_key(|(g, ts)| (!ts.iter().any(|t| urgente(t, aujourdhui)), *g));
    groupes
}
