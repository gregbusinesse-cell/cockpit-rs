//! Le chiffre d'affaires brut et net. Jours complets : calculé par RevenueCat (noyau::sources::argent) au total, par
//! boutique, offre et durée. Aujourd'hui et par pays : les ventes des stores, comme le reste de Cockpit, avec un net
//! estimé. Rien n'est affiché tant que RevenueCat n'a pas été lu.
use crate::commandes::Rep;
use crate::Etat;
use noyau::jour;
use noyau::lecture::fenetre::{Fenetre, Periode};
use noyau::lecture::format::{self as fmt, VIDE};
use noyau::lecture::Lectures;
use noyau::metrique::{self as m, Boutique};
use noyau::sources::argent::{Argent, AVANT, BRUT, HORS_TAXES, NET, TOTAL};
use noyau::sources::supabase::PAYS_DEPUIS;
use serde::Serialize;
use tauri::State;

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TableauArgent {
    titre: String,
    entetes: [&'static str; 6],
    lignes: Vec<Ligne>,
    notes: Vec<String>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Ligne {
    cases: Vec<String>,
    /// Un intertitre : « Par pays ».
    groupe: bool,
}

fn lu(l: &Lectures) -> Option<Argent> { Argent::rangee(l.db) }

fn nom_boutique(b: Boutique) -> &'static str {
    if b == Boutique::AppStore { "App Store" } else { "Play Store" }
}

/// Les pays du store suivis par Cockpit, nommés.
const PAYS: [(&str, &str); 5] = [("FR", "France"), ("US", "États-Unis"), ("CH", "Suisse"), ("BE", "Belgique"), ("autres", "Autres pays")];

fn cle(b: Option<Boutique>) -> String { b.map_or_else(|| TOTAL.to_string(), |b| format!("boutique|{}", nom_boutique(b))) }

fn francais(nom: &str) -> String {
    match nom {
        "Play Store" => "Google Play".into(),
        "P1Y" => "Annuel".into(),
        "P1M" => "Mensuel".into(),
        "P1W" => "Hebdomadaire".into(),
        "Unknown" => "Inconnu".into(),
        n if n.ends_with("(default)") => "Offre standard".into(),
        n if n.ends_with("(winback)") => "Offre de retour".into(),
        n => n.into(),
    }
}

fn euros(v: Option<f64>) -> String { v.map(|v| format!("{} €", fmt::decimal(v, 2))).unwrap_or_else(|| VIDE.into()) }

fn heure(a: &Argent) -> String {
    jour::depuis_iso(&a.lu).map(|d| format!("{} à {}", fmt::jour_court(&d), fmt::heure(&d))).unwrap_or_else(|| a.lu.clone())
}

/// La lecture couvre-t-elle la fenêtre ? Une somme à laquelle manquent des jours ne s'affiche pas.
fn couvre(a: &Argent, f: &Fenetre) -> bool {
    let lu = a.lu.get(..10).unwrap_or("");
    if f.jour() { lu >= f.fin().as_str() } else { lu > f.fin().as_str() }
}

/// La part que RevenueCat laisse en net sur le brut payé, sur les 30 jours complets avant sa lecture.
fn part_nette(a: &Argent, cle: &str) -> Option<f64> {
    let au = jour::decale(a.lu.get(..10)?, -1);
    let s = a.somme(cle, &jour::decale(&au, -29), &au)?;
    Some(s[NET]? / s[BRUT].filter(|b| *b > 0.0)?)
}

/// Les ventes des stores sur la fenêtre (jours de Paris) : avant remboursements et brut payé. None s'il manque un jour.
fn stores(l: &Lectures, boutique: Option<Boutique>, pays: Option<&str>, f: &Fenetre) -> Option<(f64, f64)> {
    let mut x = Lectures::new(l.db, l.businesses.clone());
    (x.maintenant, x.boutique, x.pays) = (l.maintenant, boutique, pays.map(String::from));
    if pays.is_some() && f.debut().as_str() < PAYS_DEPUIS {
        return None;
    }
    let somme = |m: &str| x.jours(m, f.n(), &f.fin(), false).ok()?.into_iter().sum::<Option<f64>>();
    Some((somme(m::VENTES_BRUT)?, somme(m::VENTES_NET)?))
}

/// La ligne sous le revenu de l'accueil, pour la boutique ou le pays affiché ; None quand on ne sait pas la dire.
/// Aujourd'hui et par pays, le revenu affiché vient des stores : le net en est une estimation, sur la même base.
pub(crate) fn resume(l: &Lectures, f: &Fenetre) -> Option<String> {
    let a = lu(l)?;
    if f.jour() || l.pays.is_some() {
        let brut = stores(l, l.boutique, l.pays.as_deref(), f)?.1;
        let part = part_nette(&a, &cle(l.boutique))?;
        return Some(format!("Net estimé ≈ {} : brut payé des stores {} × {}, la part nette des 30 derniers jours selon RevenueCat.",
                            euros(Some(brut * part)), euros(Some(brut)), fmt::pourcent(part, 0)));
    }
    if !couvre(&a, f) {
        return None;
    }
    let s = a.somme(&cle(l.boutique), &f.debut(), &f.fin())?;
    Some(format!("Net reçu {} (après taxes et commission des stores), hors taxes {}, brut payé {}. RevenueCat, jours UTC, lu le {}.",
                 euros(Some(s[NET]?)), euros(s[HORS_TAXES]), euros(s[BRUT]), heure(&a)))
}

/// « MRR 2 487 € brut, ≈ 1 576 € net » : le même MRR brut partout, le net par la proportion de RevenueCat.
pub(crate) fn mrr(l: &Lectures, brut: f64) -> String {
    let part = lu(l).filter(|_| l.boutique.is_none() && l.pays.is_none())
        .and_then(|a| Some(a.mrr[2]? / a.mrr[0].filter(|b| *b > 0.0)?));
    match part {
        Some(p) => format!("MRR {} brut, ≈ {} net", fmt::euros(brut), fmt::euros(brut * p)),
        None => format!("MRR {} brut", fmt::euros(brut)),
    }
}

fn groupe(titre: &str) -> Ligne { Ligne { cases: vec![titre.into()], groupe: true } }

/// Une ligne tirée des ventes des stores : le net est estimé avec la part de RevenueCat.
fn estimee(nom: &str, (avant, brut): (f64, f64), part: f64) -> Ligne {
    Ligne { cases: vec![nom.into(), euros(Some(avant)), euros(Some(brut)), String::new(), format!("≈ {}", euros(Some(brut * part))), String::new()],
            groupe: false }
}

/// Les pays du store sur la fenêtre ; rien si elle commence avant que le pays soit enregistré.
fn par_pays(l: &Lectures, a: &Argent, f: &Fenetre) -> Vec<Ligne> {
    let Some(part) = part_nette(a, TOTAL) else { return Vec::new() };
    let lignes: Vec<Ligne> = PAYS.iter().filter_map(|(code, nom)| {
        let s = stores(l, None, Some(code), f)?;
        (s.0.abs() > 0.004 || s.1.abs() > 0.004).then(|| estimee(nom, s, part))
    }).collect();
    if lignes.is_empty() { lignes } else { std::iter::once(groupe("Par pays du compte de la boutique")).chain(lignes).collect() }
}

const NOTE_PAYS: &str = "Par pays : ventes des stores, jours de Paris, selon le pays du compte de la boutique (enregistré depuis le 27 nov. à midi, jours entiers à partir du 28 ; aucune ligne pour une période qui commence avant). Net estimé avec la part nette globale.";

const ENTETES: [&str; 6] = ["", "Avant remboursements", "Brut payé", "Hors taxes", "Net", "Net / brut"];

/// Aujourd'hui : seulement les ventes des stores, les mêmes que l'Accueil, et un net estimé.
fn aujourdhui(l: &Lectures, a: &Argent, f: &Fenetre) -> Option<TableauArgent> {
    let part = part_nette(a, TOTAL)?;
    let mut lignes = vec![estimee("Total", stores(l, None, None, f)?, part)];
    let boutiques: Vec<Ligne> = [(Boutique::AppStore, "App Store"), (Boutique::PlayStore, "Google Play")].into_iter()
        .filter_map(|(b, nom)| {
            let s = stores(l, Some(b), None, f)?;
            Some(estimee(nom, s, part_nette(a, &cle(Some(b)))?))
        }).collect();
    if !boutiques.is_empty() {
        lignes.push(groupe("Par boutique"));
        lignes.extend(boutiques);
    }
    lignes.extend(par_pays(l, a, f));
    Some(TableauArgent {
        titre: "Brut et net aujourd'hui (jour en cours)".into(),
        entetes: ENTETES,
        lignes,
        notes: vec![
            format!("Brut : ventes reçues des stores, jour de Paris, remboursements du jour déduits. ≈ : net estimé avec la part nette des 30 derniers jours selon RevenueCat (lu le {}) ; hors taxes, offres et durées : sur les jours complets.", heure(a)),
            NOTE_PAYS.into(),
        ],
    })
}

fn tableau(l: &Lectures, a: &Argent, f: &Fenetre) -> Option<TableauArgent> {
    if f.jour() {
        return aujourdhui(l, a, f);
    }
    let (du, au) = (f.debut(), f.fin());
    let ligne = |nom: String, s: [Option<f64>; 4]| {
        let part = s[NET].zip(s[BRUT]).filter(|x| x.1 > 0.0).map(|(n, b)| fmt::pourcent(n / b, 0)).unwrap_or_default();
        let avant = s[AVANT].map(|v| euros(Some(v))).unwrap_or_default();
        Ligne { cases: vec![nom, avant, euros(s[BRUT]), euros(s[HORS_TAXES]), euros(s[NET]), part], groupe: false }
    };
    if !couvre(a, f) {
        return None;
    }
    let total = a.somme(TOTAL, &du, &au).filter(|t| t[BRUT].is_some())?;
    let mut lignes = vec![ligne("Total".into(), total)];
    let mut stripe = false;
    for (prefixe, titre) in [("boutique", "Par boutique"), ("offre", "Par offre"), ("duree", "Par durée")] {
        let debut = format!("{prefixe}|");
        let mut vues: Vec<(String, [Option<f64>; 4])> = a.lignes.keys().filter_map(|k| {
            let nom = k.strip_prefix(&debut)?;
            let s = a.somme(k, &du, &au)?;
            s.iter().any(|v| v.unwrap_or(0.0).abs() > 0.004).then(|| (nom.to_string(), s))
        }).collect();
        if vues.is_empty() {
            continue;
        }
        vues.sort_by(|x, y| y.1[BRUT].unwrap_or(0.0).total_cmp(&x.1[BRUT].unwrap_or(0.0)));
        stripe = stripe || vues.iter().any(|v| v.0 == "Stripe");
        lignes.push(groupe(titre));
        lignes.extend(vues.iter().map(|(n, s)| ligne(francais(n), *s)));
        if prefixe == "boutique" {
            lignes.extend(par_pays(l, a, f));
        }
    }
    let mut notes = vec![
        format!("RevenueCat, en euros, jours UTC, lu le {} (relu toutes les 30 min par l'ordinateur du propriétaire).", heure(a)),
        "Brut payé : payé par les clients, taxes comprises, remboursements déduits. Hors taxes : TVA et taxes retirées. Net : taxes et commission Apple ou Google retirées, calculées par RevenueCat (ce n'est pas un relevé de versement).".into(),
        NOTE_PAYS.into(),
        "Par paywall : RevenueCat ne rattache aucune vente à un paywall ; voir Segments, Paywalls, pour les abonnés par variante.".into(),
    ];
    if stripe {
        notes.push("Stripe : la part retirée dans le net est une estimation de RevenueCat, pas le relevé Stripe.".into());
    }
    Some(TableauArgent {
        titre: format!("Brut et net, du {} au {}", fmt::jour_court_cle(&du), fmt::jour_court_cle(&au)),
        entetes: ENTETES,
        lignes,
        notes,
    })
}

#[tauri::command]
pub async fn argent(etat: State<'_, Etat>, business: Option<String>, periode: Periode) -> Rep<Option<TableauArgent>> {
    let mut l = crate::ecrans::lectures(&etat.store, business.as_deref())?;
    (l.boutique, l.pays) = (None, None);
    Ok(lu(&l).and_then(|a| tableau(&l, &a, &Fenetre { periode, maintenant: l.maintenant })))
}
