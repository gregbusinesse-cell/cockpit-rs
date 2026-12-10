//! Les commandes de l'écran Santé : les sources répondent-elles, l'IA tient-elle (reprises, 429, latence), combien
//! coûte la journée. Les couleurs partent en nom de variable de theme.css (`succes`), l'interface écrit `var(--succes)`.
use crate::commandes::{texte, Rep};
use crate::Etat;
use noyau::alertes;
use noyau::collecte::collecteur::REGLAGE_PAUSE;
use noyau::jour;
use noyau::lecture::format as F;
use noyau::lecture::Lectures;
use noyau::metrique as M;
use noyau::modeles::{EtatPassage, Passage};
use noyau::sources::{firebase, supabase};
use serde::Serialize;
use tauri::State;

/// Une couleur par fournisseur, stable sur 14 jours ; ni vert ni rouge, réservés aux états.
const PALETTE: [&str; 5] = ["orange", "bleu", "aqua", "violet", "blanc-serie"];
const JOURS_COUT: i64 = 14;
const PASSAGES_JOURNAL: i64 = 30;

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Sante {
    sous_titre: String,
    kpis: Vec<Kpi>,
    pause: bool,
    sources: Vec<LigneSource>,
    ia: Vec<LigneIA>,
    cout: Cout,
    journal: Vec<LigneJournal>,
    /// Le menu du journal : chaque source, dans l'ordre du collecteur.
    choix: Vec<Choix>,
    alertes: Vec<LigneAlerte>,
    /// Les contrôles passés et leur heure de relevé.
    reperes: Vec<String>,
    alertes_lues: Option<String>,
    seuils: alertes::Seuils,
    /// Les alertes terminées : de quand à quand.
    historique: Vec<LigneHistorique>,
}

#[derive(Serialize)]
pub struct LigneHistorique {
    grave: bool,
    titre: String,
    message: String,
    quand: String,
}

#[derive(Serialize)]
pub struct LigneAlerte {
    /// La clé d'une alerte Supabase, qu'on peut cocher « Réglé » ; None pour une source en panne.
    cle: Option<String>,
    reglee: bool,
    grave: bool,
    titre: String,
    message: String,
    quand: String,
    conseil: Option<&'static str>,
}

/// Une carte KPI ; `format` dit comment l'interface écrit la valeur (`entier`, `euros`).
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Kpi {
    titre: &'static str,
    valeur: Option<f64>,
    format: &'static str,
    delta: Option<String>,
    ton: &'static str,
    serie: Option<Vec<Option<f64>>>,
}

#[derive(Serialize)]
pub struct EtatSource {
    texte: &'static str,
    pub couleur: &'static str,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LigneSource {
    id: &'static str,
    nom: &'static str,
    etat: EtatSource,
    en_cours: bool,
    cadence: String,
    dernier: String,
    dernier_aide: Option<String>,
    duree: String,
    lignes: String,
    succes: String,
    /// L'erreur d'un passage raté, sur une ligne, et en entier pour la bulle.
    erreur: Option<Erreur>,
    /// Pour une source qui ne répond pas : la cause et la marche à suivre.
    conseil: Option<&'static str>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Erreur {
    ligne: String,
    entiere: String,
    couleur: &'static str,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LigneIA {
    nom: String,
    couleur: &'static str,
    requetes: String,
    part: String,
    q429: Taux,
    erreurs: Taux,
    latence: String,
    /// Les requêtes de chaque heure, pour les barres empilées.
    heures: Vec<f64>,
}

/// Une part d'échecs, en alerte dès le premier.
#[derive(Serialize)]
pub struct Taux {
    texte: String,
    aide: String,
    alerte: bool,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Cout {
    mois: Option<String>,
    jours: Vec<JourCout>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct JourCout {
    /// L'étiquette de l'axe, un jour sur quatre en partant d'aujourd'hui.
    etiquette: Option<String>,
    valeur: Option<f64>,
    /// « 18 nov. : 4,20 €, dont 1,10 € de voix ».
    texte: String,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LigneJournal {
    debut: String,
    source: String,
    couleur: &'static str,
    duree: String,
    lignes: String,
    erreur: Option<Erreur>,
}

#[derive(Serialize)]
pub struct Choix {
    id: &'static str,
    nom: &'static str,
}

/// L'écran Santé ; `hier` pour le panneau IA, `source` filtre le journal.
#[tauri::command]
pub async fn sante(etat: State<'_, Etat>, business: Option<String>, hier: bool, source: Option<String>) -> Rep<Sante> {
    let l = crate::ecrans::lectures(&etat.store, business.as_deref())?;
    let maintenant = l.maintenant;
    let jour = jour::cle(&maintenant);
    let en_cours = etat.collecteur.en_cours();
    let pause = etat.store.reglage(REGLAGE_PAUSE).map_err(texte)?.as_deref() == Some("1");
    let passages = l.derniers_passages().map_err(texte)?;
    let succes = l.derniers_succes().map_err(texte)?;
    // un invité ne collecte rien : seules les sources que le propriétaire a fait tourner ont quelque chose à dire
    // Retirer: Contenu, Firebase, Notes, Veille
    let sources: Vec<_> = etat.collecteur.sources.iter()
        .filter(|s| !matches!(s.id(), "contenu" | "firebase" | "notes" | "veille"))
        .filter(|s| !etat.invite || passages.contains_key(s.id())).cloned().collect();
    let sources = &sources;

    // une source n'est en panne qu'après deux échecs de suite : un échec isolé (réseau, délai) se rattrape seul
    let mut deux_echecs = std::collections::HashSet::new();
    for s in sources.iter() {
        let j = l.journal(Some(s.id()), 2).map_err(texte)?;
        if j.len() == 2 && j.iter().all(|p| p.etat == EtatPassage::Erreur) {
            deux_echecs.insert(s.id());
        }
    }
    let pannes: Vec<&str> = sources.iter().filter(|s| deux_echecs.contains(s.id())).map(|s| s.nom()).collect();
    let ok = sources.iter().filter(|s| passages.get(s.id()).is_some_and(|p| p.etat == EtatPassage::Ok)).count();
    let configurees = sources.iter().filter(|s| passages.get(s.id()).is_some_and(|p| p.etat != EtatPassage::NonConfigure)).count();
    let mut sous_titre = format!("{} sources",
        match (configurees, pannes.is_empty()) {
            (c, true) if c == sources.len() => "toutes configurées".into(),
            (c, true) => format!("{} configurées sur {}", c, sources.len()),
            _ => format!("{} en panne", pannes.len()),
        }
    );
    if let Some(fin) = passages.values().map(|p| p.fin).max() {
        sous_titre += &format!(", dernier passage {}", F::il_ya(&fin, &maintenant));
    }
    if pause { sous_titre += ", collecte en pause"; }

    let lignes = sources.iter().map(|s| {
        let p = passages.get(s.id());
        LigneSource {
            id: s.id(),
            nom: s.nom(),
            etat: etat_source_suivi(p, en_cours.contains(s.id()), deux_echecs.contains(s.id())),
            en_cours: en_cours.contains(s.id()),
            cadence: F::cadence(s.cadence() as f64),
            dernier: p.map(|p| F::il_ya(&p.debut, &maintenant)).unwrap_or_else(|| F::VIDE.into()),
            dernier_aide: p.map(|p| F::jour_heure(&p.debut)),
            duree: p.map(duree).unwrap_or_else(|| F::VIDE.into()),
            lignes: p.map(|p| F::entier(p.lignes as f64)).unwrap_or_else(|| F::VIDE.into()),
            succes: succes.get(s.id()).map(|d| F::il_ya(d, &maintenant)).unwrap_or_else(|| "jamais".into()),
            erreur: p.filter(|p| p.etat != EtatPassage::Ok).and_then(erreur),
            conseil: p.filter(|p| p.etat != EtatPassage::Ok).and_then(|_| conseil(s.id())),
        }
    }).collect();

    let noms: Vec<Choix> = sources.iter().map(|s| Choix { id: s.id(), nom: s.nom() }).collect();
    let journal = l.journal(source.as_deref(), PASSAGES_JOURNAL).map_err(texte)?.iter()
        .filter(|p| !matches!(p.source.as_str(), "contenu" | "firebase" | "notes" | "veille"))
        .map(|p| LigneJournal {
        debut: F::jour_heure(&p.debut),
        source: noms.iter().find(|c| c.id == p.source).map(|c| c.nom.to_string()).unwrap_or_else(|| p.source.clone()),
        couleur: etat_source(Some(p), false).couleur,
        duree: duree(p),
        lignes: F::entier(p.lignes as f64),
        erreur: erreur(p),
    }).collect();

    // les alertes : d'abord les sources en panne (depuis quand), puis celles lues dans Supabase
    let mut liste = Vec::new();
    for s in sources.iter() {
        let Some(p) = passages.get(s.id()).filter(|_| deux_echecs.contains(s.id())) else { continue };
        let depuis = etat.store.db.query(
            "select min(debut) as d from collecte where source = ? and etat = 'erreur' and debut > coalesce((select max(debut) from collecte where source = ? and etat = 'ok'), '')",
            noyau::p![s.id(), s.id()]).map_err(texte)?.first().and_then(|l| l.texte("d")).and_then(|d| jour::depuis_iso(&d));
        let ok = succes.get(s.id()).map(|d| format!(", dernier succès {}", F::jour_heure(d))).unwrap_or_else(|| ", n'a jamais réussi".into());
        liste.push(LigneAlerte {
            cle: None,
            reglee: false,
            grave: true,
            titre: format!("Source en panne : {}", s.nom()),
            message: p.erreur.as_deref().unwrap_or("").split_whitespace().collect::<Vec<_>>().join(" ").chars().take(260).collect(),
            quand: format!("{}{ok}", depuis.map(|d| format!("depuis {}", F::jour_heure(&d))).unwrap_or_default()),
            conseil: conseil(s.id()),
        });
    }
    let vues: alertes::Etat = etat.store.reglage(alertes::REGLAGE_ETAT).map_err(texte)?
        .and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default();
    let quand = |d: &Option<String>| d.as_deref().and_then(jour::depuis_iso).map(|d| F::jour_heure(&d));
    liste.extend(vues.alertes.iter().map(|a| LigneAlerte {
        cle: Some(a.cle.clone()),
        reglee: vues.reglees.contains(&a.cle),
        grave: a.grave,
        titre: a.titre.clone(),
        message: a.message.clone(),
        quand: [quand(&a.depuis).map(|d| format!("depuis {d}")), quand(&a.dernier).map(|d| format!("dernière fois {d}"))]
            .into_iter().flatten().collect::<Vec<_>>().join(", "),
        conseil: a.titre.contains("402").then_some("Recharger le crédit de la clé Gemini (Google AI Studio, facturation) : la même clé sert à la prod et aux scripts."),
    }));
    let seuils = etat.store.reglage(alertes::REGLAGE_SEUILS).map_err(texte)?
        .and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default();
    let historique = vues.historique.iter().map(|p| LigneHistorique {
        grave: p.grave,
        titre: p.titre.clone(),
        message: p.message.clone(),
        quand: match (quand(&p.debut), quand(&Some(p.fin.clone()))) {
            (Some(d), Some(f)) => format!("de {d} à {f}"),
            (None, Some(f)) => format!("terminée {f}"),
            _ => String::new(),
        },
    }).collect();
    Ok(Sante {
        historique,
        alertes: liste,
        reperes: vues.reperes,
        alertes_lues: jour::depuis_iso(&vues.lu).map(|d| F::il_ya(&d, &maintenant)),
        seuils,
        sous_titre,
        kpis: kpis(&l, &jour, &pannes, ok, &etat.store.reglage(supabase::REGLAGE_IA).map_err(texte)?
            .and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default())?,
        pause,
        sources: lignes,
        ia: ia(&l, if hier { jour::decale(&jour, -1) } else { jour.clone() }, &jour)?,
        cout: cout(&l, &jour)?,
        journal,
        choix: noms,
    })
}

/// La cause la plus probable d'une source muette sur ce PC, et l'étape à faire.
fn conseil(id: &str) -> Option<&'static str> {
    Some(match id {
        "asc" => "La clé App Store Connect est reconnue mais n'a pas le droit de lire ces rapports. App Store Connect, Utilisateurs et accès, Intégrations : créer une clé au rôle Admin ou Finances, poser son fichier AuthKey_<id>.p8 dans .appstoreconnect\\private_keys de ton dossier personnel, et vérifier l'Issuer ID dans Réglages, Business.",
        "playconsole" => "Le compte de service n'a pas accès aux rapports. Play Console, Utilisateurs et autorisations : ajouter cockpit@zest-restaurant-map-greg.iam.gserviceaccount.com avec le droit de voir les informations de l'application et de télécharger les rapports groupés (compte entier). Compter jusqu'à 24 h.",
        "firebase" => "L'API Cloud Firestore est désactivée sur le projet Firebase indiqué, et Zest ne s'en sert pas. Pour éteindre cette panne : vider « Projet Firebase » dans Réglages, Business (vérifier ensuite que Play Console reste identique).",
        "tiktok" => "Les vidéos publiques sont relevées. Les vues détaillées demandent une session dans CETTE app : une connexion dans Chrome, ou un compte suivi dans Vidéos, ne compte pas. Réglages, Sessions, TikTok, Se connecter, avec un compte suivi, puis Relancer.",
        "instagram" => "Aucun cookie de session Instagram dans cette app (une connexion dans Chrome, ou un compte suivi, ne compte pas). Réglages, Sessions, Instagram, Se connecter, puis Relancer.",
        "facebook" => "Aucune Page Facebook suivie : facultatif, à ajouter dans Vidéos.",
        "youtube" => "Aucune chaîne YouTube suivie : facultatif, à ajouter dans Vidéos.",
        "veille" => "Aucun mot-clé et plus d'écran Veille : rien à faire.",
        "contenu" => "Aucun dossier de fiches : facultatif, dans Réglages.",
        "notes" => "Réservé au Mac : rien à faire sous Windows.",
        "posthog" => "Clés PostHog à vérifier dans Réglages, Clés. Les versions récentes de l'app n'y envoient presque plus rien : Supabase a pris le relais.",
        "revenuecat" => "Vérifier la clé secrète v2 dans Réglages, Clés.",
        "adapty" => "Vérifier la clé service_role Supabase (même clé que Supabase) et l'adresse supabaseUrl du business.",
        "supabase" => "Vérifier la clé service_role dans Réglages, Clés, et l'adresse supabaseUrl du business.",
        _ => return None,
    })
}

/// `ia` : le bloc `ia` de `cockpit_stats.sante()` (tables `ai_spend` et `ai_product_lookups`), relu toutes les 15 min.
fn kpis(l: &Lectures, jour: &str, pannes: &[&str], ok: usize, ia: &serde_json::Value) -> Rep<Vec<Kpi>> {
    let _ = (l, jour);
    let n = |v: &serde_json::Value| v.as_f64();
    let releve = ia["releve"].as_str().and_then(jour::depuis_iso)
        .map(|d| format!(", relevé {}", F::il_ya(&d, &jour::maintenant()))).unwrap_or_default();
    let jours: Vec<Option<f64>> = ia["jours"].as_array().map(|a| a.iter().map(|j| n(&j[1])).collect()).unwrap_or_default();
    let recherches = ia["recherches_7j"].as_object();
    let total7: f64 = recherches.map(|r| r.values().filter_map(|v| v.as_f64()).sum()).unwrap_or(0.0);
    let echecs7 = recherches.and_then(|r| r.get("error")).and_then(|v| v.as_f64());
    let mut kpis = vec![
        Kpi {
            titre: "Sources en panne",
            valeur: Some(pannes.len() as f64),
            format: "entier",
            delta: Some(if pannes.is_empty() { format!("{ok} ok") } else { pannes.join(", ") }),
            ton: if pannes.is_empty() { "positif" } else { "negatif" },
            serie: None,
        },
        Kpi {
            titre: "Coût IA du mois",
            valeur: n(&ia["mois_usd"]),
            format: "dollars",
            delta: n(&ia["jour_usd"]).map(|j| format!("aujourd'hui {} $ (Supabase ai_spend{releve})", F::decimal(j, 2))),
            ton: "neutre",
            serie: (!jours.is_empty()).then_some(jours),
        },
        Kpi {
            titre: "Recherches IA en échec (7 j)",
            valeur: echecs7,
            format: "entier",
            delta: (total7 > 0.0).then(|| format!("sur {} recherches de produit (ai_product_lookups)", F::entier(total7))),
            ton: if echecs7.unwrap_or(0.0) > 0.0 { "negatif" } else { "neutre" },
            serie: None,
        },
    ];
    // Messages ouverts retiré : il venait de Firebase, source morte pour Zest
    kpis.retain(|k| k.valeur.is_some());
    Ok(kpis)
}

/// Les fournisseurs appelés ce jour-là, les plus sollicités d'abord ; la couleur suit l'ordre sur 14 jours.
fn ia(l: &Lectures, jour: String, aujourdhui: &str) -> Rep<Vec<LigneIA>> {
    let mut lus = Vec::new();
    for (i, f) in l.fournisseurs_ia(&jour::decale(aujourdhui, 1 - JOURS_COUT)).map_err(texte)?.into_iter().enumerate() {
        let valeur = |m: String, moyenne: bool| l.valeur(&m, &jour, moyenne).map_err(texte);
        let Some(n) = valeur(M::requetes_ia(&f), false)?.filter(|n| *n > 0.0) else { continue };
        let heures = l.heures(&M::requetes_ia(&f), &jour, false).map_err(texte)?.into_iter().map(|v| v.unwrap_or(0.0)).collect();
        lus.push((i, n, valeur(M::q429_ia(&f), false)?.unwrap_or(0.0), valeur(M::erreurs_ia(&f), false)?.unwrap_or(0.0),
                  valeur(M::latence_ia(&f), true)?, heures, f));
    }
    lus.sort_by(|a, b| b.1.total_cmp(&a.1));
    let total: f64 = lus.iter().map(|x| x.1).sum();
    let taux = |n: f64| Taux {
        texte: F::pourcent(n / total, 1),
        aide: format!("{} sur {}", F::entier(n), F::entier(total)),
        alerte: n > 0.0,
    };
    Ok(lus.into_iter().map(|(i, n, q429, erreurs, latence, heures, f)| LigneIA {
        nom: firebase::nom_fournisseur(&f),
        couleur: PALETTE[i.min(PALETTE.len() - 1)],
        requetes: F::entier(n),
        part: F::pourcent(n / total, 0),
        q429: taux(q429),
        erreurs: taux(erreurs),
        latence: latence.map(|ms| format!("{} ms", F::entier(ms))).unwrap_or_else(|| F::VIDE.into()),
        heures,
    }).collect())
}

/// Le coût des 14 derniers jours et le total du mois en cours.
fn cout(l: &Lectures, jour: &str) -> Rep<Cout> {
    let cles = jour::derniers(JOURS_COUT, jour);
    let valeurs = l.jours(M::COUT_IA, JOURS_COUT, jour, false).map_err(texte)?;
    let jour_du_mois: i64 = jour[8..].parse().map_err(texte)?;
    let mois: Vec<f64> = l.jours(M::COUT_IA, jour_du_mois, jour, false).map_err(texte)?.into_iter().flatten().collect();
    let mut jours = Vec::new();
    for (i, (c, v)) in cles.iter().zip(valeurs).enumerate() {
        let voix = l.valeur(M::COUT_VOIX, c, false).map_err(texte)?;
        jours.push(JourCout {
            etiquette: (cles.len() - 1 - i).is_multiple_of(4).then(|| F::jour_court_cle(c)),
            valeur: v,
            texte: format!("{} : {}{}", F::jour_court_cle(c), v.map(F::euros).unwrap_or_else(|| F::VIDE.into()),
                           voix.map(|x| format!(", {}", F::dont_voix(x))).unwrap_or_default()),
        });
    }
    Ok(Cout { mois: (!mois.is_empty()).then(|| format!("Ce mois : {}", F::euros(mois.iter().sum()))), jours })
}

/// L'état d'une source tel que le point le montre : en cours, jamais lue, ok, partiel, à régler ou en panne.
pub fn etat_source(p: Option<&Passage>, en_cours: bool) -> EtatSource { etat_source_suivi(p, en_cours, true) }

/// Comme `etat_source`, mais un échec isolé (`deux_echecs` faux) se lit « 1 échec », pas « panne » ; un passage qui a
/// relevé une partie des chiffres (TikTok : vidéos et vues, pas les abonnés) se lit « partiel ».
pub fn etat_source_suivi(p: Option<&Passage>, en_cours: bool, deux_echecs: bool) -> EtatSource {
    let (texte, couleur) = match p {
        _ if en_cours => ("…", "texte"),
        None => ("jamais lue", "tertiaire"),
        Some(p) => match p.etat {
            EtatPassage::Ok => ("ok", "succes"),
            EtatPassage::NonConfigure if p.erreur.as_deref().is_some_and(|e| e.contains("relevées")) => ("partiel", "ambre"),
            EtatPassage::NonConfigure => ("à régler", "tertiaire"),
            EtatPassage::Erreur if !deux_echecs => ("1 échec", "ambre"),
            EtatPassage::Erreur => ("panne", "danger"),
        },
    };
    EtatSource { texte, couleur }
}

fn duree(p: &Passage) -> String { F::passage((p.fin - p.debut).num_milliseconds() as f64 / 1000.0) }

/// L'erreur d'un passage, ambre si c'est une panne, sur une ligne.
fn erreur(p: &Passage) -> Option<Erreur> {
    let e = p.erreur.as_ref()?;
    Some(Erreur {
        ligne: e.split_whitespace().collect::<Vec<_>>().join(" "),
        entiere: e.clone(),
        couleur: if p.etat == EtatPassage::Erreur { "ambre" } else { "secondaire" },
    })
}


/// Coche ou décoche « Réglé » sur une alerte Supabase : cochée, elle n'allume plus la pastille de l'onglet Santé.
#[tauri::command]
pub async fn regler_alerte(etat: State<'_, Etat>, cle: String, reglee: bool) -> Rep<()> {
    let mut e: alertes::Etat = etat.store.reglage(alertes::REGLAGE_ETAT).map_err(texte)?
        .and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default();
    e.reglees.retain(|c| *c != cle);
    if reglee {
        e.reglees.push(cle);
    }
    etat.store.regler(alertes::REGLAGE_ETAT, serde_json::to_string(&e).ok().as_deref()).map_err(texte)?;
    etat.store.a_change();
    Ok(())
}
