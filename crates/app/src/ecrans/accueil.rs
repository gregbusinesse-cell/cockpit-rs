//! Les commandes de l'écran accueil : les réseaux à gauche, les chiffres de la période au centre, le plan de Notes à
//! droite. Tout arrive écrit ; l'interface n'ajoute que les couleurs.
use crate::commandes::{texte, Rep};
use crate::Etat;
use noyau::collecte::miniatures;
use noyau::jour::{self, Date};
use noyau::lecture::accueil::{self, VIDEOS_PAR_JOUR};
use noyau::lecture::fenetre::{Chiffres, Cumul, Fenetre, Periode};
use noyau::lecture::format::{self as fmt, VIDE};
use noyau::lecture::{Lectures, SEUIL_VIDEO};
use noyau::metrique as m;
use noyau::modeles::{Evenement, LignePlan, Ton};
use noyau::sources::classements::nom_genre;
use serde::Serialize;
use tauri::{AppHandle, State};
use tauri_plugin_opener::OpenerExt;

/// Le ton d'un écart, comme `Ton` en Swift : vert s'il va dans le bon sens, rouge sinon, neutre sans écart.
pub(crate) fn ton(ecart: Option<f64>, inverse: bool) -> &'static str {
    match ecart {
        Some(e) if e != 0.0 => if (e > 0.0) != inverse { "positif" } else { "negatif" },
        _ => "neutre",
    }
}

/// Une carte KPI : `valeur` sert à faire rouler le chiffre, `texte` est ce qui s'affiche.
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct Carte {
    pub titre: String,
    pub valeur: Option<f64>,
    pub texte: String,
    pub delta: Option<String>,
    pub ton: &'static str,
    pub note: Option<String>,
    pub serie: Vec<Option<f64>>,
    pub inverse: bool,
    /// La fin du dernier passage réussi de la source du chiffre (« mis à jour il y a X min »).
    #[serde(skip_serializing_if = "Option::is_none")]
    pub maj: Option<String>,
}

/// La plus récente des fins de passage réussi des `sources` : l'heure réelle d'un chiffre.
pub(crate) fn maj(l: &Lectures, sources: &[&str]) -> noyau::Res<Option<String>> {
    let mut d: Option<Date> = None;
    for s in sources {
        d = d.max(l.dernier_succes(s)?);
    }
    Ok(d.map(|d| d.to_rfc3339()))
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct VueAccueil {
    sous_titre: String,
    boutique: Option<String>,
    pays: Option<String>,
    pays_vus: Vec<(String, String)>,
    reseau_ouvert: bool,
    plan_ouvert: bool,
    heros: Heros,
    kpis: Vec<Carte>,
    semaine: Semaine,
    score: VueScore,
    actifs: Actifs,
    fil: Vec<Evenement>,
    videos: PanneauVideos,
    reseau: Reseau,
    plan: Plan,
    taches: Vec<Tache>,
}

/// Le revenu de la période en héros, et sa courbe cumulée. Tout est écrit en clair : aucun chiffre ne demande le
/// survol pour être compris.
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Heros {
    periode: Periode,
    periodes: Vec<Choix>,
    /// « Revenu d'aujourd'hui, depuis minuit », « Revenu des 7 derniers jours ».
    titre: String,
    /// La boutique ou le pays affiché, s'il y a un filtre : « App Store seulement ».
    portee: Option<String>,
    valeur: Option<f64>,
    texte: String,
    /// Ce que veut dire le grand chiffre.
    sens: String,
    delta: Option<String>,
    /// Contre quoi l'écart se compare.
    delta_sens: Option<String>,
    ton: &'static str,
    /// Les chiffres qui composent la période, chacun avec son explication.
    faits: Vec<Fait>,
    /// Au-dessus de la courbe : ce qu'elle cumule et son total.
    courbe_titre: String,
    points: Vec<PointRevenu>,
}

/// Un chiffre du héros et sa phrase d'explication, toujours visible.
#[derive(Serialize)]
struct Fait {
    libelle: String,
    texte: String,
    aide: String,
    ton: &'static str,
}

#[derive(Serialize)]
struct Choix {
    id: Periode,
    libelle: String,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct PointRevenu {
    jour: String,
    euros: f64,
    texte: String,
}

/// Une série de barres contre la même d'avant, avec ses repères et ses infobulles.
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Barres {
    titre: String,
    legende: [String; 2],
    valeurs: Vec<Option<f64>>,
    avant: Vec<Option<f64>>,
    courante: Option<usize>,
    axe: Vec<String>,
    aides: Vec<String>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct MiniChiffre {
    libelle: &'static str,
    valeur: Option<f64>,
    texte: String,
    /// La phrase qui dit ce que compte le chiffre, toujours visible.
    aide: String,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Semaine {
    chiffres: Vec<MiniChiffre>,
    barres: Barres,
    /// Le revenu de chaque jour écrit au-dessus de sa barre (vide pour un jour à venir).
    textes: Vec<String>,
    /// Pour un jour à venir : le revenu du même jour la semaine d'avant, écrit en gris sur sa barre fantôme.
    textes_avant: Vec<String>,
    /// Le tableau jour par jour : tout est écrit, rien au survol.
    jours: Vec<JourSemaine>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct JourSemaine {
    nom: String,
    revenu: String,
    avant: String,
    essais: String,
    payants: String,
    courant: bool,
    a_venir: bool,
}

type Actifs = Barres;

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct AxeRadar {
    nom: String,
    note: Option<i64>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct VueScore {
    axes: Vec<AxeRadar>,
    global: Option<i64>,
    faible: String,
    aide: String,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct PanneauVideos {
    titre: &'static str,
    vide: &'static str,
    seuil: String,
    lignes: Vec<LigneVideo>,
}

/// Une ligne du tableau des vidéos, cellules écrites.
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct LigneVideo {
    id: String,
    titre: String,
    age: String,
    vues: String,
    gain: String,
    gagne: bool,
    partages: String,
    enreg: String,
    /// None sans compteur, sinon le seuil atteint ou non.
    seuil: Option<bool>,
    aide: String,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Reseau {
    /// « 4 / 9 vidéos » et la part de la jauge ; None sans compte actif.
    jauge: Option<Jauge>,
    comptes: Vec<CompteReseau>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Jauge {
    texte: String,
    part: f64,
    tenue: bool,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct CompteReseau {
    id: String,
    plateforme: &'static str,
    avatar: String,
    handle: String,
    actif: bool,
    detail: String,
    tenu: bool,
    abonnes: String,
    gain: Option<String>,
    ton_gain: &'static str,
    aide: String,
    aide_rail: String,
    profil: String,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Plan {
    date: String,
    vide: String,
    sections: Vec<SectionPlan>,
    restantes: usize,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct SectionPlan {
    nom: String,
    compte: Option<String>,
    lignes: Vec<LignePlan>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct Tache {
    id: String,
    texte: String,
    faite: bool,
    alerte: bool,
    detail: String,
    pastille: Option<String>,
    pastille_ambre: bool,
    lien: Option<String>,
}

fn entier(v: Option<f64>) -> String { v.map(fmt::entier).unwrap_or_else(|| VIDE.into()) }
fn euros(v: Option<f64>) -> String { v.map(fmt::euros).unwrap_or_else(|| VIDE.into()) }

#[allow(clippy::too_many_arguments)]
fn carte(titre: impl Into<String>, c: &Chiffres, texte: String, delta: Option<String>, ton: &'static str,
         note: Option<String>, serie: Vec<Option<f64>>, inverse: bool) -> Carte {
    Carte { titre: titre.into(), valeur: c.valeur, texte, delta, ton, note, serie, inverse, maj: None }
}

#[tauri::command]
pub async fn accueil(etat: State<'_, Etat>, business: Option<String>, periode: Periode) -> Rep<VueAccueil> {
    let mut l = crate::ecrans::lectures(&etat.store, business.as_deref())?;
    l.pays = crate::ecrans::pays_choisi(&etat.store)?;
    let f = Fenetre { periode, maintenant: l.maintenant };
    let aujourdhui = jour::cle(&l.maintenant);
    let ouvert = |cle: &str| -> Rep<bool> { Ok(etat.store.reglage(cle).map_err(texte)?.as_deref() != Some("0")) };
    let fil_au = if f.jour() { None } else { Some(f.au()) };
    let erreur_notes = l.derniers_passages().map_err(texte)?.remove("notes").and_then(|p| p.erreur);
    Ok(VueAccueil {
        sous_titre: crate::ecrans::avec_pays(f.sous_titre(), l.pays.as_deref()),
        boutique: l.boutique.map(|b| b.brut().to_string()),
        pays: l.pays.clone(),
        pays_vus: crate::ecrans::argent::choix_pays(&l),
        reseau_ouvert: ouvert("accueil.reseau")?,
        plan_ouvert: ouvert("accueil.plan")?,
        heros: heros(&l, &f).map_err(texte)?,
        kpis: six(&l, &f).map_err(texte)?,
        semaine: semaine(&l, &aujourdhui).map_err(texte)?,
        score: score(&l, &aujourdhui).map_err(texte)?,
        actifs: actifs(&l, &f).map_err(texte)?,
        fil: titres_entiers(&l, l.fil(Some(&f.du()), fil_au.as_ref(), 40).map_err(texte)?),
        videos: videos(&l, &f).map_err(texte)?,
        reseau: reseau(&l).map_err(texte)?,
        plan: plan(l.plan().map_err(texte)?, erreur_notes, &l.maintenant),
        taches: taches(&l, business.is_none()).map_err(texte)?,
    })
}

/// Les événements vidéo écrits avant que le fil garde le titre entier : leur titre coupé à 60 signes est remplacé par
/// le titre complet relu dans la table `video` (id `<source>:pub:<vidéo>` ou `<source>:palier:<vidéo>:<palier>`).
fn titres_entiers(l: &Lectures, mut fil: Vec<Evenement>) -> Vec<Evenement> {
    use noyau::sources::tiktok::titre_long;
    for e in fil.iter_mut().filter(|e| e.texte.contains('…')) {
        let video = e.id.split_once(":pub:").map(|(_, v)| v.to_string())
            .or_else(|| e.id.split_once(":palier:").and_then(|(_, r)| r.rsplit_once(':')).map(|(v, _)| v.to_string()));
        let Some(video) = video else { continue };
        let Ok(lignes) = l.db.query("select legende, titre from video where id = ?", noyau::p![video]) else { continue };
        let Some(v) = lignes.first() else { continue };
        let (legende, titre) = (v.texte("legende"), v.texte("titre"));
        if let (Some(court), Some(long)) = (titre_long(legende.as_deref(), titre.as_deref(), 60), titre_long(legende.as_deref(), titre.as_deref(), 200)) {
            e.texte = e.texte.replace(&court, &long);
        }
    }
    fil
}

/// Le revenu brut de la période en euros ; la courbe le cumule jour par jour, sur 30 jours pour aujourd'hui.
fn heros(l: &Lectures, f: &Fenetre) -> noyau::Res<Heros> {
    let revenu = f.mesure(l, m::REVENU_EUR, None, Cumul::Somme)?;
    let (delta, delta_sens, ton_delta) = if f.jour() {
        (None, None, "neutre")
    } else {
        (revenu.couverture().or_else(|| fmt::evolution(revenu.valeur, revenu.avant)),
         Some(format!("contre les {} jours d'avant", f.n())), ton(fmt::ecart(revenu.valeur, revenu.avant), false))
    };
    // aujourd'hui : la courbe couvre la même période que « 28 derniers jours » de RevenueCat (aujourd'hui + 28 jours avant)
    let n = if f.jour() { 29 } else { f.n() };
    let points: Vec<PointRevenu> = l.revenu_cumule(n, &f.fin())?.into_iter()
        .map(|p| PointRevenu { texte: fmt::euros(p.euros), jour: fmt::jour_court_cle(&p.jour), euros: p.euros })
        .collect();
    let quand = if f.jour() { "aujourd'hui".to_string() } else { format!("sur ces {} jours", f.n()) };
    let titre = if f.jour() { "Revenu d'aujourd'hui, depuis minuit".to_string() } else { format!("Revenu des {} derniers jours (jusqu'à hier)", f.n()) };
    let portee = [l.boutique.map(|b| if b == m::Boutique::AppStore { "App Store seulement" } else { "Play Store seulement" }.to_string()),
                  l.pays.as_ref().map(|p| format!("pays : {p}"))].into_iter().flatten().collect::<Vec<_>>();

    let mut faits = Vec::new();
    let ventes = if f.jour() { l.ventes_du_jour()? } else { None };
    if let Some(v) = &ventes {
        faits.push(Fait { libelle: "Ventes".into(), texte: fmt::euros(v.brut), ton: "neutre",
                          aide: format!("payé par les clients {quand}, avant remboursements") });
        if v.rembourse > 0.0 {
            faits.push(Fait { libelle: "Remboursés".into(), texte: format!("− {}", fmt::euros(v.rembourse)), ton: "negatif",
                              aide: "rendus aux clients par Apple ou Google, déjà retirés du grand chiffre".into() });
        }
    }
    if let Some((net, estime)) = super::argent::net(l, f) {
        faits.push(Fait { libelle: "Net pour nous".into(), texte: format!("{}{}", if estime { "≈ " } else { "" }, fmt::euros(net)), ton: "positif",
                          aide: if estime { "ce qui nous reste après TVA et commission Apple / Google (estimé)".into() }
                                else { "ce qui nous reste après TVA et commission Apple / Google (RevenueCat)".into() } });
    }
    let essais = f.mesure(l, m::ESSAIS, Some(m::ESSAIS_J7), Cumul::Somme)?.valeur;
    if let Some(e) = essais {
        faits.push(Fait { libelle: "Essais gratuits".into(), texte: fmt::entier(e), ton: "neutre",
                          aide: format!("essais commencés {quand} : pas encore payants") });
    }
    if let Some(a) = f.mesure(l, m::ACHATS, None, Cumul::Somme)?.valeur {
        let (libelle, aide) = if l.pays.is_some() {
            ("Ventes", format!("paiements {quand}, renouvellements compris"))
        } else {
            ("Nouveaux abonnés", format!("personnes qui ont payé {quand} pour la première fois"))
        };
        faits.push(Fait { libelle: libelle.into(), texte: fmt::entier(a), ton: "neutre", aide });
    }
    let total = points.last().map(|p| p.euros);
    Ok(Heros {
        periode: f.periode,
        periodes: Periode::TOUTES.iter().map(|&p| Choix { id: p, libelle: p.texte() }).collect(),
        titre,
        portee: (!portee.is_empty()).then(|| portee.join(", ")),
        valeur: revenu.valeur,
        texte: euros(revenu.valeur),
        sens: "Brut encaissé : ce que les clients ont payé, remboursements déduits, avant TVA et commission".into(),
        delta,
        delta_sens,
        ton: ton_delta,
        faits,
        courbe_titre: courbe_titre(l, f, n, total)?,
        points,
    })
}

/// Le titre de la courbe. Aujourd'hui, tous stores et tous pays : la même période et le même montant que le
/// « Revenue, last 28 days » de RevenueCat, en euros puis en dollars comme sur son tableau de bord.
fn courbe_titre(l: &Lectures, f: &Fenetre, n: i64, total: Option<f64>) -> noyau::Res<String> {
    let total = total.map(|t| format!(" : {} au total", fmt::euros(t))).unwrap_or_default();
    if !f.jour() {
        return Ok(format!("Brut encaissé, cumulé sur les {n} derniers jours{total}"));
    }
    let debut = fmt::jour_court_cle(&jour::decale(&f.fin(), -(n - 1)));
    let usd = if l.boutique.is_none() && l.pays.is_none() { l.valeur(m::REVENU_28J, &f.fin(), false)? } else { None };
    let rc = usd.map(|u| format!(", soit {} $ comme « 28 derniers jours » sur RevenueCat", fmt::entier(u))).unwrap_or_default();
    Ok(format!("Brut encaissé depuis le {debut}{total}{rc}"))
}

/// Abonnés, essais, installs, actifs, vues TikTok, et le rang de l'app quand elle a un classement. Une carte sans
/// chiffre ne s'affiche pas.
fn six(l: &Lectures, f: &Fenetre) -> noyau::Res<Vec<Carte>> {
    let mut cartes = Vec::new();
    let abonnes = f.mesure(l, m::ABONNES, None, Cumul::Dernier)?;
    let ecart = fmt::ecart(abonnes.valeur, abonnes.avant);
    let mrr = f.mesure(l, m::MRR_EUR, None, Cumul::Dernier)?.valeur;
    cartes.push(carte("Abonnés", &abonnes, entier(abonnes.valeur), fmt::unites(ecart), ton(ecart, false),
                      mrr.map(|v| super::argent::mrr(l, v)), abonnes.serie.clone(), false));

    let essais = f.mesure(l, m::ESSAIS, Some(m::ESSAIS_J7), Cumul::Somme)?;
    let ecart = fmt::ecart(essais.valeur, essais.avant);
    let en_cours = f.mesure(l, m::ESSAIS_ACTIFS, None, Cumul::Dernier)?.valeur;
    cartes.push(carte("Essais", &essais, entier(essais.valeur), essais.couverture().or_else(|| fmt::unites(ecart)),
                      ton(ecart, false), en_cours.map(|v| format!("{} en cours", fmt::entier(v))), essais.serie.clone(), false));

    let installs = f.mesure(l, m::INSTALLS, Some(m::INSTALLS_J7), Cumul::Somme)?;
    cartes.push(carte("Installs", &installs, entier(installs.valeur),
                      installs.couverture().or_else(|| fmt::evolution(installs.valeur, installs.avant)),
                      ton(fmt::ecart(installs.valeur, installs.avant), false),
                      None, installs.serie.clone(), false));

    let actifs = f.mesure(l, m::ACTIFS, Some(m::ACTIFS_J7), Cumul::Moyenne)?;
    let ronds = f.mesure(l, m::RONDS, Some(m::RONDS_J7), Cumul::Somme)?.valeur;
    cartes.push(carte(if f.jour() { "Actifs" } else { "Actifs / jour" }, &actifs, entier(actifs.valeur),
                      actifs.couverture().or_else(|| fmt::evolution(actifs.valeur, actifs.avant)),
                      ton(fmt::ecart(actifs.valeur, actifs.avant), false),
                      fmt::nombre(ronds, "scan"), actifs.serie.clone(), false));

    let vues = f.mesure(l, m::VUES_TIKTOK, Some(m::VUES_TIKTOK_J7), Cumul::Somme)?;
    let publiees: f64 = l.publications(f.n(), &f.fin())?.iter().sum();
    let note = fmt::nombre(Some(publiees), "vidéo").unwrap_or_else(|| VIDE.into())
        + if publiees < 2.0 { " publiée" } else { " publiées" };
    cartes.push(carte("Vues TikTok", &vues, entier(vues.valeur),
                      vues.couverture().or_else(|| fmt::evolution(vues.valeur, vues.avant)),
                      ton(fmt::ecart(vues.valeur, vues.avant), false), Some(note), vues.serie.clone(), false));

    if let Some(r) = l.rang_principal()? {
        let gain = r.ligne.gain(&r.cle).map(|g| g as f64);
        let aujourdhui = jour::cle(&l.maintenant);
        let note = Cumul::Dernier.de(&l.jours(m::NOTE, 7, &aujourdhui, false)?);
        let avis = Cumul::Dernier.de(&l.jours(m::NB_NOTES, 7, &aujourdhui, false)?);
        let rang = r.ligne.rangs.get(&r.cle).copied();
        let texte = match rang {
            Some(p) => fmt::rang(p),
            None if r.ligne.lu.is_none() => VIDE.into(),
            None => "hors top".into(),
        };
        let note = note.map(|n| format!("note {}{}", fmt::decimal(n, 2),
                                        avis.map(|a| format!(", {} avis", fmt::entier(a))).unwrap_or_default()));
        cartes.push(Carte {
            titre: format!("Rang {} {}", nom_genre(r.cle.genre), r.cle.pays.to_uppercase()),
            valeur: rang.map(|p| p as f64),
            texte,
            delta: fmt::unites(gain),
            ton: ton(gain, false),
            note,
            serie: l.rang_jours(r.ligne.id(), &r.cle, if f.jour() { 14 } else { f.n() })?,
            inverse: true,
            maj: None,
        });
    }
    cartes.retain(|c| c.valeur.is_some() || c.texte == "hors top");
    for c in cartes.iter_mut() {
        let sources: &[&str] = match c.titre.as_str() {
            "Abonnés" => &["revenuecat"],
            "Vues TikTok" => &["tiktok"],
            t if t.starts_with("Rang") => &["classements"],
            _ => &["supabase", "posthog"],
        };
        c.maj = maj(l, sources)?;
    }
    Ok(cartes)
}

/// Le revenu brut jour par jour du lundi au dimanche contre la semaine d'avant, et les cumuls depuis lundi.
fn semaine(l: &Lectures, aujourdhui: &str) -> noyau::Res<Semaine> {
    const NOMS: [&str; 7] = ["Lundi", "Mardi", "Mercredi", "Jeudi", "Vendredi", "Samedi", "Dimanche"];
    let jours = accueil::semaine(aujourdhui);
    let courante = jours.iter().position(|j| j == aujourdhui).unwrap_or(jours.len().saturating_sub(1));
    let dimanche = jours.last().cloned().unwrap_or_else(|| aujourdhui.to_string());
    let revenu = |fin: &str| -> noyau::Res<Vec<Option<f64>>> {
        l.jours(m::REVENU_EUR, 7, fin, false)
    };
    let depuis_lundi = |v: &[Option<f64>]| Cumul::Somme.de(&v[..(courante + 1).min(v.len())]);
    let a = revenu(&dimanche)?;
    let b = revenu(&jour::decale(&dimanche, -7))?;
    let essais_j = l.jours(m::ESSAIS, 7, &dimanche, false)?;
    let achats_j = l.jours(m::ACHATS, 7, &dimanche, false)?;
    let essais = depuis_lundi(&essais_j);
    let achats = depuis_lundi(&achats_j);
    let par_pays = l.pays.is_some();
    let libelle_achats = if par_pays { "Ventes depuis lundi" } else { "Nouveaux abonnés payants depuis lundi" };
    let revenu_lundi = depuis_lundi(&a);
    let avant_lundi = Cumul::Somme.de(&b[..(courante + 1).min(b.len())]);
    let lignes = jours.iter().enumerate().map(|(i, j)| {
        let a_venir = i > courante;
        let tiret = |s: String| if a_venir { VIDE.to_string() } else { s };
        JourSemaine {
            nom: format!("{} {}", NOMS[i % 7], fmt::jour_court_cle(j)),
            revenu: tiret(euros(a[i])),
            avant: euros(b[i]),
            essais: tiret(entier(essais_j.get(i).copied().flatten())),
            payants: tiret(entier(achats_j.get(i).copied().flatten())),
            courant: i == courante,
            a_venir,
        }
    }).collect();
    let textes = a.iter().enumerate().map(|(i, v)| if i > courante { String::new() } else { euros(*v) }).collect();
    let textes_avant = b.iter().enumerate().map(|(i, v)| if i > courante && v.is_some() { format!("{} sem. d'avant", euros(*v)) } else { String::new() }).collect();
    Ok(Semaine {
        chiffres: [
            MiniChiffre { libelle: "Revenu brut depuis lundi", valeur: revenu_lundi, texte: euros(revenu_lundi),
                          aide: format!("payé par les clients, remboursements déduits ; la semaine d'avant au même jour : {}", euros(avant_lundi)) },
            MiniChiffre { libelle: "Essais gratuits commencés", valeur: essais, texte: entier(essais),
                          aide: "personnes qui ont lancé l'essai depuis lundi (elles ne paient pas encore)".into() },
            MiniChiffre { libelle: libelle_achats, valeur: achats, texte: entier(achats),
                          aide: if par_pays { "paiements reçus, renouvellements compris".into() } else { "personnes qui ont payé pour la première fois depuis lundi".into() } },
        ].into_iter().filter(|c| c.valeur.is_some()).collect(),
        barres: Barres {
            titre: "Cette semaine".into(),
            legende: ["Cette semaine (brut)".into(), "Même jour, semaine d'avant".into()],
            valeurs: a,
            avant: b,
            courante: Some(courante),
            axe: NOMS.iter().zip(&jours).map(|(n, j)| format!("{} {}", &n[..3].to_lowercase(), j.get(8..10).unwrap_or("").trim_start_matches('0'))).collect(),
            aides: Vec::new(),
        },
        textes,
        textes_avant,
        jours: lignes,
    })
}

/// Le score des sept jours complets jusqu'à hier contre les sept d'avant.
fn score(l: &Lectures, aujourdhui: &str) -> noyau::Res<VueScore> {
    let s = l.score(&jour::decale(aujourdhui, -1))?;
    let global = s.global();
    let faible = match s.faible() {
        Some(a) if a.note.is_some() => format!("Point faible : {}, {} % de la semaine d'avant",
                                               a.nom.to_lowercase(), a.note.unwrap_or_default()),
        _ if global.is_none() => "Pas encore deux semaines relevées.".into(),
        _ => "Tout tient ou progresse.".into(),
    };
    let aide = s.axes.iter().filter(|a| a.note.is_some())
        .map(|a| format!("{} : {}", a.nom, a.note.map(|n| n.to_string()).unwrap_or_else(|| VIDE.into())))
        .collect::<Vec<_>>().join(", ");
    let axes = s.axes.into_iter().filter(|a| a.note.is_some()).map(|a| AxeRadar { nom: a.nom, note: a.note }).collect();
    Ok(VueScore { axes, global, faible, aide })
}

/// Aujourd'hui heure par heure contre le même jour une semaine avant ; sinon jour par jour contre la fenêtre d'avant.
fn actifs(l: &Lectures, f: &Fenetre) -> noyau::Res<Actifs> {
    let fin = f.fin();
    // heure par heure seulement si la série est encore écrite (actifs_h ne l'est plus pour Zest depuis le 29/11)
    let a = if f.jour() { l.heures(m::ACTIFS_HEURE, &fin, false)? } else { Vec::new() };
    if a.iter().any(Option::is_some) {
        let semaine = fmt::jour_semaine(&l.maintenant);
        let b = l.heures(m::ACTIFS_HEURE, &jour::decale(&fin, -7), false)?;
        let aides = (0..a.len())
            .map(|h| format!("{h} h : {}, une semaine avant {}", entier(a[h]), entier(b.get(h).copied().flatten())))
            .collect();
        return Ok(Barres {
            titre: "Actifs par heure".into(),
            legende: ["Aujourd'hui".into(), format!("{} dernier", fmt::majuscule(&semaine))],
            valeurs: a,
            avant: b,
            courante: Some(jour::heure(&l.maintenant) as usize),
            axe: [0, 4, 8, 12, 16, 20, 23].map(|h| format!("{h} h")).to_vec(),
            aides,
        });
    }
    let n = if f.jour() { 7 } else { f.n() };
    let deux = l.jours(m::ACTIFS, 2 * n, &fin, false)?;
    let (b, a) = deux.split_at(deux.len() - n as usize);
    let jours = jour::derniers(n, &fin);
    let mut reperes: Vec<usize> = (0..(n - 1) as usize).step_by((n / 6).max(1) as usize).collect();
    reperes.push(n as usize - 1);
    let aides = jours.iter().enumerate()
        .map(|(i, j)| format!("{} : {}, {n} jours avant : {}", fmt::jour_court_cle(j), entier(a[i]), entier(b[i])))
        .collect();
    Ok(Barres {
        titre: "Actifs par jour".into(),
        legende: [format!("{n} derniers jours"), format!("{n} jours d'avant")],
        valeurs: a.to_vec(),
        avant: b.to_vec(),
        courante: None,
        axe: reperes.iter().map(|&i| fmt::jour_court_cle(&jours[i])).collect(),
        aides,
    })
}

/// Aujourd'hui, les vidéos qui ont pris des vues sur 24 h ; sur N jours, celles publiées dans la fenêtre.
fn videos(l: &Lectures, f: &Fenetre) -> noyau::Res<PanneauVideos> {
    let mut toutes = l.videos(1000)?;
    let (titre, vide) = if f.jour() {
        toutes.retain(|v| v.gain24h.unwrap_or(0) > 0);
        toutes.sort_by_key(|v| std::cmp::Reverse(v.gain24h.unwrap_or(0)));
        ("Vidéos qui prennent des vues", "Aucune vidéo n'a pris de vues sur 24 h.")
    } else {
        let (du, au) = (f.du(), f.au());
        toutes.retain(|v| v.publiee_le.is_some_and(|d| d >= du && d < au));
        ("Vidéos publiées", "Aucune vidéo publiée sur la période.")
    };
    let part = |p: Option<f64>| p.map(|p| fmt::pourcent(p, 1)).unwrap_or_else(|| VIDE.into());
    let lignes = toutes.into_iter().take(8).map(|v| LigneVideo {
        titre: if v.titre.is_empty() { v.id.clone() } else { v.titre.clone() },
        age: v.publiee_le.map(|d| fmt::age(&d, &l.maintenant)).unwrap_or_else(|| VIDE.into()),
        vues: fmt::entier(v.vues as f64),
        gain: v.gain24h.map(|g| fmt::delta(g as f64, true)).unwrap_or_else(|| VIDE.into()),
        gagne: v.gain24h.unwrap_or(0) > 0,
        partages: part(v.part_partages()),
        enreg: part(v.part_enreg()),
        seuil: (v.part_partages().is_some() || v.part_enreg().is_some()).then(|| v.seuil_atteint()),
        aide: format!("@{} · relevé {}", v.compte, fmt::il_ya(&v.releve_le, &l.maintenant)),
        id: v.id,
    }).collect();
    Ok(PanneauVideos { titre, vide, seuil: format!("seuil partages et enreg. {}", fmt::pourcent(SEUIL_VIDEO, 1)), lignes })
}

/// Chaque compte suivi, actifs d'abord, et les vidéos du jour contre trois par compte actif.
fn reseau(l: &Lectures) -> noyau::Res<Reseau> {
    let lignes = l.reseau()?;
    let (actifs, en_pause): (Vec<_>, Vec<_>) = lignes.into_iter().partition(|r| r.compte.actif);
    let faites: i64 = actifs.iter().map(|r| r.aujourdhui).sum();
    let visees = actifs.len() as i64 * VIDEOS_PAR_JOUR;
    // sans aucune publication lue pour un compte actif, le compte du jour n'est pas calculable
    let lus = actifs.iter().all(|r| r.derniere.is_some());
    let jauge = (visees > 0 && lus).then(|| Jauge {
        texte: format!("{faites} / {visees} vidéos"),
        part: (faites as f64 / visees as f64).clamp(0.0, 1.0),
        tenue: faites >= visees,
    });
    let comptes = actifs.into_iter().chain(en_pause).map(|r| {
        let c = &r.compte;
        let detail = if c.actif && r.derniere.is_none() {
            String::new()
        } else if c.actif {
            format!("{} / {VIDEOS_PAR_JOUR}{}", r.aujourdhui,
                    r.derniere.map(|d| format!(" · {}", fmt::il_ya(&d, &l.maintenant))).unwrap_or_else(|| " aujourd'hui".into()))
        } else {
            "en pause".into()
        };
        let releve = c.releve_le.map(|d| format!("Relevé {}", fmt::il_ya(&d, &l.maintenant))).unwrap_or_else(|| "Pas encore relevé".into());
        CompteReseau {
            id: c.id.clone(),
            plateforme: c.plateforme.brut(),
            avatar: miniatures::avatar(&c.id),
            handle: c.handle.clone(),
            actif: c.actif,
            detail,
            tenu: r.aujourdhui >= VIDEOS_PAR_JOUR,
            abonnes: c.abonnes.map(|a| fmt::compact(a as f64)).unwrap_or_default(),
            gain: c.gain7j.map(|g| fmt::delta(g as f64, true)),
            ton_gain: ton(c.gain7j.map(|g| g as f64), false),
            aide: releve + &r.vues24h.map(|v| format!(", {} vues sur 24 h", fmt::entier(v as f64))).unwrap_or_default(),
            aide_rail: if r.derniere.is_some() { format!("@{}, {} / {VIDEOS_PAR_JOUR} aujourd'hui", c.handle, r.aujourdhui) } else { format!("@{}", c.handle) },
            profil: c.plateforme.profil(&c.handle),
        }
    }).collect();
    Ok(Reseau { jauge, comptes })
}

/// Le plan de la note « Cockpit », regroupé par section dans l'ordre de la note.
fn plan(lignes: Vec<LignePlan>, erreur: Option<String>, maintenant: &Date) -> Plan {
    let restantes = lignes.iter().filter(|p| p.coche && !p.fait).count();
    let mut sections: Vec<SectionPlan> = Vec::new();
    for p in lignes {
        match sections.last_mut() {
            Some(s) if s.nom == p.section => s.lignes.push(p),
            _ => sections.push(SectionPlan { nom: p.section.clone(), compte: None, lignes: vec![p] }),
        }
    }
    for s in &mut sections {
        let cases = s.lignes.iter().filter(|p| p.coche).count();
        let faits = s.lignes.iter().filter(|p| p.coche && p.fait).count();
        s.compte = (cases > 0).then(|| format!("{faits} / {cases}"));
    }
    Plan {
        date: fmt::date_longue(maintenant),
        vide: erreur.unwrap_or_else(|| {
            "Crée une note « Cockpit » dans Notes : intertitres pour les sections, cases à cocher pour les tâches.".into()
        }),
        sections,
        restantes,
    }
}

/// Les tâches ouvertes ; le nom du business quand « Tous » en montre plusieurs.
pub(crate) fn taches(l: &Lectures, tous: bool) -> noyau::Res<Vec<Tache>> {
    let aujourdhui = jour::cle(&l.maintenant);
    let plusieurs = tous && l.businesses.len() > 1;
    Ok(l.taches()?.into_iter().map(|t| {
        let nom = t.business.as_ref().filter(|_| plusieurs)
            .and_then(|id| l.businesses.iter().find(|b| &b.id == id)).map(|b| b.nom.clone());
        let pastille = t.fait_le.is_none().then(|| t.pastille(&aujourdhui)).flatten();
        // une note en étoiles : c'est un avis de l'App Store, à quoi elle correspond se lit sans deviner
        let avis = pastille.as_deref().and_then(|p| p.strip_suffix('★')).map(|n| format!("Avis App Store noté {} sur 5 : à lire et répondre", n.trim()));
        let detail: Vec<String> = [avis, nom, t.fait_le.map(|d| format!("fait {}", fmt::il_ya(&d, &l.maintenant)))]
            .into_iter().flatten().collect();
        let alerte = t.ton == Ton::Alerte;
        Tache {
            pastille_ambre: alerte || pastille.as_deref() == Some("retard"),
            faite: t.fait_le.is_some(),
            alerte,
            detail: detail.join(", "),
            pastille,
            lien: t.lien,
            texte: t.texte,
            id: t.id,
        }
    }).collect())
}

/// Coche ou décoche une tâche « À traiter ».
#[tauri::command]
pub async fn cocher_tache(etat: State<'_, Etat>, id: String, fait: bool) -> Rep<()> {
    etat.store.cocher(&id, fait).map_err(texte)?;
    etat.store.a_change();
    Ok(())
}

/// Ouvre l'app Notes, où vit la note « Cockpit ».
#[tauri::command]
pub async fn ouvrir_notes(app: AppHandle) -> Rep<()> {
    if cfg!(target_os = "macos") {
        app.opener().open_path("/System/Applications/Notes.app", None::<&str>).map_err(texte)
    } else {
        Err("Notes n'existe que sur Mac.".into())
    }
}
