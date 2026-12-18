//! Le calcul des trois blocs, sans réseau : des événements bruts aux chiffres de la semaine et de la semaine d'avant.
//! Une semaine = les 7 × 24 h qui finissent maintenant ; la semaine d'avant, les 7 × 24 h d'avant. Chaque chiffre porte
//! sa valeur des deux semaines (`v`, `a`), sa base (`n`, `na`), son unité et son sens (1 = plus haut est mieux).
use crate::jour::{self, Date};
use chrono::{NaiveDate, TimeZone, Utc};
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashMap, HashSet};

const SEMAINE: i64 = 7 * 86_400;
/// Un pays a sa vue à partir de ce nombre d'actifs sur la semaine ; les États-Unis l'ont toujours.
pub const ACTIFS_PAYS: usize = 20;
/// Un essai a ce délai pour être annulé avant d'être compté : les essais des 3 derniers jours sont encore ouverts.
const RECUL_ESSAIS: i64 = 3 * 86_400;

/// Un événement de `public.app_events`, réduit à ce que le calcul lit. `a`, `b`, `c`, `n` dépendent de l'événement
/// (voir `champs` dans `blocs.rs`). `rc` : l'identifiant RevenueCat de l'appareil, quand l'app l'envoie.
#[derive(Debug, Clone, Default)]
pub struct Ev {
    pub dev: u32,
    pub user: Option<u32>,
    pub t: i64,
    pub recu: i64,
    pub event: String,
    pub pays: Option<String>,
    pub a: Option<String>,
    pub b: Option<String>,
    pub c: Option<String>,
    pub n: Option<f64>,
    pub rc: Option<u32>,
}

/// Une ligne de `store_events` (production). `user` et `rc` : le compte et l'identifiant RevenueCat, aux mêmes
/// numéros que ceux des événements ; `relance` : un achat de l'offre -50 %.
#[derive(Debug, Clone, Default)]
pub struct Abo {
    pub id: String,
    pub type_: String,
    pub periode: String,
    pub raison: Option<String>,
    pub t: i64,
    pub pays: Option<String>,
    pub user: Option<u32>,
    pub rc: Option<u32>,
    pub relance: bool,
}

/// Une ligne de `product_submissions` : une fiche produit envoyée par un utilisateur (crowdsourcing).
#[derive(Debug, Clone)]
pub struct Soumission {
    pub user: Option<u32>,
    pub cree: i64,
    pub revue: Option<i64>,
}

#[derive(Debug, Default)]
pub struct Donnees {
    pub evs: Vec<Ev>,
    pub abos: Vec<Abo>,
    pub soumissions: Vec<Soumission>,
    /// Le test A/B du paywall tiré par le serveur (`paywall_ab_assignments`) : appareil -> (variante, design).
    pub ab: HashMap<u32, (String, String)>,
}

/// Les noms affichés des écrans de l'onboarding (clé sans le préfixe `g_` ou `z_`).
const NOMS_ETAPES: &[(&str, &str)] = &[
    ("floHello", "Bonjour"), ("floClaim", "Promesse"), ("whom", "Pour qui"), ("name", "Prénom"), ("hello", "Salut"),
    ("source", "Connu comment"), ("restrictions", "Restrictions"), ("gWelcome", "Bienvenue"), ("question", "Question"),
    ("gWorry", "Inquiétude"), ("feel", "Ressenti"), ("answer", "Réponse"), ("noMore", "Plus jamais"), ("analyse", "Analyse"),
    ("plan", "Plan"), ("commit", "Engagement"), ("launch", "Lancement"), ("pWelcome", "Bienvenue grossesse"),
    ("weeks", "Semaines"), ("weeksConfirm", "Semaines confirmées"), ("pIntro", "Grossesse"), ("worry", "Inquiétude grossesse"),
    ("toxo", "Toxoplasmose"), ("doubts", "Doutes"), ("cravings", "Envies"), ("firstQ", "Première question"), ("age", "Âge"),
    ("expert", "Expert"),
    // 2.2.10 (`z_…`)
    ("splash", "Ouverture"), ("restriction", "Restriction choisie"), ("nice", "Enchanté"), ("country", "Pays"), ("forWho", "Pour qui"),
    ("since", "Depuis quand"), ("dietitians", "Diététiciennes"), ("noMoreReply", "Réponse plus jamais"), ("ready", "Prêt"),
    ("why", "Pourquoi"), ("looks", "Aperçu"), ("specialty", "Spécialité"), ("reviews", "Avis"), ("aisle", "Rayon"),
    ("product", "Produit"), ("days", "Jours"), ("hours", "Heures"), ("shelf", "Étagère"), ("analysis", "Analyse"),
    ("trap", "Piège"), ("store", "Magasin"), ("people", "Personnes"), ("recipes", "Recettes"), ("cooking", "Cuisine"),
    ("everywhere", "Partout"), ("withZest", "Avec Zest"),
];

fn nom_etape(cle: &str) -> String {
    let court = cle.strip_prefix("g_").or_else(|| cle.strip_prefix("z_")).unwrap_or(cle);
    NOMS_ETAPES.iter().find(|(k, _)| *k == court).map_or_else(|| court.to_string(), |(_, n)| n.to_string())
}

/// Un chiffre des deux semaines.
fn k(v: Option<f64>, a: Option<f64>, n: usize, na: usize, unite: &str, sens: i8) -> Value {
    json!({"v": v, "a": a, "n": n, "na": na, "u": unite, "s": sens})
}

fn part(x: usize, base: usize) -> Option<f64> { (base > 0).then(|| 100.0 * x as f64 / base as f64) }
fn ratio(x: f64, base: usize) -> Option<f64> { (base > 0).then(|| x / base as f64) }

fn mediane(mut v: Vec<f64>) -> Option<f64> {
    if v.is_empty() {
        return None;
    }
    v.sort_by(|a, b| a.total_cmp(b));
    let m = v.len() / 2;
    Some(if v.len() % 2 == 1 { v[m] } else { (v[m - 1] + v[m]) / 2.0 })
}

fn jour_de(t: i64) -> String { jour::cle(&Utc.timestamp_opt(t, 0).single().unwrap_or_default()) }

fn naive(cle: &str) -> Option<NaiveDate> { NaiveDate::parse_from_str(cle, "%Y-%m-%d").ok() }

/// Une fenêtre `[debut, fin)` en secondes Unix.
#[derive(Clone, Copy)]
struct Fen {
    d: i64,
    f: i64,
}

impl Fen {
    fn dedans(&self, t: i64) -> bool { t >= self.d && t < self.f }
    fn decale(&self, s: i64) -> Fen { Fen { d: self.d + s, f: self.f + s } }
}

/// Le contexte d'une vue : le filtre pays et les index communs.
struct Vue<'a> {
    d: &'a Donnees,
    pays_dev: &'a HashMap<u32, String>,
    pays_user: &'a HashMap<u32, String>,
    pays: Option<&'a str>,
    relance: &'a [Vente],
}

/// Une vente -50 % des stores (achat initial) : l'appareil quand on le retrouve, l'instant, le pays du store.
#[derive(Clone)]
struct Vente {
    dev: Option<u32>,
    t: i64,
    pays: Option<String>,
}

/// Les ventes -50 % de `store_events`, rattachées à un appareil : par l'identifiant RevenueCat, puis par le compte, puis
/// à l'appareil qui a lancé un achat -50 % dans les 10 minutes avant (le plus proche).
fn ventes_relance(d: &Donnees) -> Vec<Vente> {
    let mut par_rc: HashMap<u32, (i64, u32)> = HashMap::new();
    let mut par_user: HashMap<u32, (i64, u32)> = HashMap::new();
    for e in &d.evs {
        if let Some(r) = e.rc {
            let x = par_rc.entry(r).or_insert((e.t, e.dev));
            if e.t >= x.0 { *x = (e.t, e.dev); }
        }
        if let Some(u) = e.user {
            let x = par_user.entry(u).or_insert((e.t, e.dev));
            if e.t >= x.0 { *x = (e.t, e.dev); }
        }
    }
    let lances: Vec<(u32, i64)> = d.evs.iter()
        .filter(|e| e.event == "winback_purchase_started" || e.event == "purchase_started" && e.a.as_deref().is_some_and(|p| p.contains("winback")))
        .map(|e| (e.dev, e.t)).collect();
    d.abos.iter().filter(|a| a.relance && a.type_ == "INITIAL_PURCHASE").map(|a| {
        let dev = a.rc.and_then(|r| par_rc.get(&r)).or_else(|| a.user.and_then(|u| par_user.get(&u))).map(|x| x.1)
            .or_else(|| lances.iter().filter(|(_, t)| *t <= a.t + 60 && *t >= a.t - 600).min_by_key(|(_, t)| (a.t - t).abs()).map(|x| x.0));
        Vente { dev, t: a.t, pays: a.pays.clone() }
    }).collect()
}

impl Vue<'_> {
    fn garde(&self, dev: u32) -> bool {
        self.pays.is_none_or(|p| self.pays_dev.get(&dev).is_some_and(|x| x == p))
    }
    fn evs<'b>(&'b self, nom: &'b str, f: Fen) -> impl Iterator<Item = &'b Ev> + 'b {
        self.d.evs.iter().filter(move |e| e.event == nom && f.dedans(e.t) && self.garde(e.dev))
    }
    fn evs_de<'b>(&'b self, noms: &'b [&'b str], f: Fen) -> impl Iterator<Item = &'b Ev> + 'b {
        self.d.evs.iter().filter(move |e| noms.contains(&e.event.as_str()) && f.dedans(e.t) && self.garde(e.dev))
    }
    fn devs(&self, noms: &[&str], f: Fen) -> HashSet<u32> { self.evs_de(noms, f).map(|e| e.dev).collect() }
    fn compte(&self, noms: &[&str], f: Fen) -> usize { self.evs_de(noms, f).count() }
    fn actifs(&self, f: Fen) -> HashSet<u32> { self.devs(&["session_started"], f) }
}

/// Le pays de chaque appareil (le premier vu) et de chaque compte (celui de ses sessions).
fn pays_connus(d: &Donnees) -> (HashMap<u32, String>, HashMap<u32, String>) {
    let mut par_dev = HashMap::new();
    let mut par_user = HashMap::new();
    let mut tries: Vec<&Ev> = d.evs.iter().filter(|e| e.pays.is_some()).collect();
    tries.sort_by_key(|e| e.t);
    for e in tries {
        let p = e.pays.clone().unwrap_or_default();
        par_dev.entry(e.dev).or_insert_with(|| p.clone());
        if let Some(u) = e.user {
            par_user.entry(u).or_insert(p);
        }
    }
    (par_dev, par_user)
}

/// Tout le calcul : la liste des pays, puis une vue globale (`*`) et une par pays.
pub fn calculer(d: &Donnees, maintenant: &Date) -> Value {
    let t = maintenant.timestamp();
    let c = Fen { d: t - SEMAINE, f: t };
    let (pays_dev, pays_user) = pays_connus(d);
    let relance = ventes_relance(d);
    let globale = Vue { d, pays_dev: &pays_dev, pays_user: &pays_user, pays: None, relance: &relance };
    let mut par_pays: BTreeMap<String, usize> = BTreeMap::new();
    for dev in globale.actifs(c) {
        if let Some(p) = pays_dev.get(&dev) {
            *par_pays.entry(p.clone()).or_default() += 1;
        }
    }
    let mut pays: Vec<(String, usize)> =
        par_pays.into_iter().filter(|(p, n)| *n >= ACTIFS_PAYS || p == "US").collect();
    if !pays.iter().any(|(p, _)| p == "US") {
        pays.push(("US".into(), 0));
    }
    pays.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
    let rangs = rangs_etapes(d);
    let mut vues = serde_json::Map::new();
    vues.insert("*".into(), vue(&globale, t, &rangs));
    for (p, _) in &pays {
        let v = Vue { d, pays_dev: &pays_dev, pays_user: &pays_user, pays: Some(p), relance: &relance };
        vues.insert(p.clone(), vue(&v, t, &rangs));
    }
    json!({
        "calcule": jour::iso(maintenant),
        "debut": jour::iso(&Utc.timestamp_opt(c.d, 0).single().unwrap_or_default()),
        "pays": pays.iter().map(|(p, n)| json!({"code": p, "actifs": n})).collect::<Vec<_>>(),
        "vues": vues,
    })
}

fn vue(v: &Vue, t: i64, rangs: &HashMap<String, f64>) -> Value {
    let c = Fen { d: t - SEMAINE, f: t };
    let p = c.decale(-SEMAINE);
    json!({
        "onboarding": onboarding(v, c, p, rangs),
        "paywall": paywall(v, c, p),
        "inapp": inapp(v, c, p, t),
    })
}

// ───────── onboarding ─────────

/// Le rang médian de chaque écran dans son parcours (`step_index`) : l'ordre d'affichage.
fn rangs_etapes(d: &Donnees) -> HashMap<String, f64> {
    let mut idx: HashMap<String, Vec<f64>> = HashMap::new();
    for e in d.evs.iter().filter(|e| e.event == "onboarding_step_viewed") {
        if let (Some(s), Some(n)) = (&e.a, e.n) {
            idx.entry(s.clone()).or_default().push(n);
        }
    }
    idx.into_iter().filter_map(|(s, v)| mediane(v).map(|m| (s, m))).collect()
}

#[derive(Default)]
struct Parcours<'a> {
    premier: i64,
    vus: HashSet<&'a str>,
    dernier: (i64, &'a str),
}

struct Entonnoir {
    debuts: usize,
    paywall: usize,
    fini: usize,
    vus: HashMap<String, usize>,
    arretes: HashMap<String, usize>,
}

/// Les appareils dont le premier écran de l'onboarding tombe dans la fenêtre, et ce qu'ils ont fait ensuite.
fn entonnoir(v: &Vue, f: Fen) -> Entonnoir {
    let mut par: HashMap<u32, Parcours> = HashMap::new();
    for e in v.d.evs.iter().filter(|e| e.event == "onboarding_step_viewed" && v.garde(e.dev)) {
        let Some(s) = e.a.as_deref() else { continue };
        let p = par.entry(e.dev).or_insert_with(|| Parcours { premier: e.t, ..Default::default() });
        p.premier = p.premier.min(e.t);
        p.vus.insert(s);
        if e.t >= p.dernier.0 {
            p.dernier = (e.t, s);
        }
    }
    let paywall = v.devs(&["onboarding_reached_paywall"], Fen { d: f.d, f: i64::MAX });
    let fini = v.devs(&["onboarding_completed"], Fen { d: f.d, f: i64::MAX });
    let mut r = Entonnoir { debuts: 0, paywall: 0, fini: 0, vus: HashMap::new(), arretes: HashMap::new() };
    for (dev, p) in par.iter().filter(|(_, p)| f.dedans(p.premier)) {
        r.debuts += 1;
        let pw = paywall.contains(dev);
        let fi = fini.contains(dev);
        r.paywall += pw as usize;
        r.fini += fi as usize;
        for s in &p.vus {
            *r.vus.entry(s.to_string()).or_default() += 1;
        }
        if !pw && !fi {
            *r.arretes.entry(p.dernier.1.to_string()).or_default() += 1;
        }
    }
    r
}

fn onboarding(v: &Vue, c: Fen, p: Fen, rangs: &HashMap<String, f64>) -> Value {
    let ec = entonnoir(v, c);
    let ep = entonnoir(v, p);
    // les écrans vus par au moins 3 % de ceux qui commencent (les branches rares encombrent sans rien dire)
    let seuil = ((ec.debuts as f64) * 0.03).ceil().max(3.0) as usize;
    let mut etapes: Vec<(&String, usize)> = ec.vus.iter().filter(|(_, n)| **n >= seuil).map(|(s, n)| (s, *n)).collect();
    etapes.sort_by(|a, b| {
        let ra = rangs.get(a.0).copied().unwrap_or(99.0);
        let rb = rangs.get(b.0).copied().unwrap_or(99.0);
        ra.total_cmp(&rb).then(b.1.cmp(&a.1))
    });
    let lignes: Vec<Value> = etapes.iter().map(|(s, n)| {
        let na = ep.vus.get(*s).copied().unwrap_or(0);
        let ar = ec.arretes.get(*s).copied().unwrap_or(0);
        let ara = ep.arretes.get(*s).copied().unwrap_or(0);
        json!({
            "cle": s, "nom": nom_etape(s), "vus": n,
            "part": k(part(*n, ec.debuts), part(na, ep.debuts), ec.debuts, ep.debuts, "%", 1),
            "abandon": k(part(ar, *n), part(ara, na), *n, na, "%", -1),
        })
    }).collect();
    json!({
        "debuts": k(Some(ec.debuts as f64), Some(ep.debuts as f64), ec.debuts, ep.debuts, "nb", 1),
        "paywall": k(part(ec.paywall, ec.debuts), part(ep.paywall, ep.debuts), ec.debuts, ep.debuts, "%", 1),
        "fini": k(part(ec.fini, ec.debuts), part(ep.fini, ep.debuts), ec.debuts, ep.debuts, "%", 1),
        "etapes": lignes,
    })
}

// ───────── paywall ─────────

/// Les 4 paywalls de la 2.2.10 : design (`da1` / `da2`) × accès gratuit (`freemium`) ou non (`hard`), tels que le serveur
/// les tire (`paywall_ab_assignments`), la même source que Segments.
pub const TYPES_PAYWALL: [(&str, &str, &str, &str); 4] = [
    ("da1_freemium", "Design 1, accès gratuit", "flow_da1", "freemium"),
    ("da1_hard", "Design 1, hard paywall", "flow_da1", "hard"),
    ("da2_freemium", "Design 2, accès gratuit", "flow_da2", "freemium"),
    ("da2_hard", "Design 2, hard paywall", "flow_da2", "hard"),
];

const ACHATS: [&str; 2] = ["purchase_completed", "subscription_success"];

/// Un achat de l'app est un -50 % : son produit le dit, ou une vente -50 % des stores rattachée à l'appareil tombe à
/// 10 minutes près.
fn est_relance(v: &Vue, e: &Ev) -> bool {
    e.a.as_deref().is_some_and(|p| p.contains("winback"))
        || v.relance.iter().any(|x| x.dev == Some(e.dev) && (x.t - e.t).abs() <= 600)
}

/// Par paywall du test A/B : ceux qui ont vu un paywall, puis ceux d'entre eux qui ont acheté ou pris un essai ensuite
/// (hors -50 %).
fn types_paywall(v: &Vue, f: Fen) -> Vec<(usize, usize)> {
    let mut vu: HashMap<u32, i64> = HashMap::new();
    for e in v.evs("paywall_shown", f).filter(|e| v.d.ab.contains_key(&e.dev)) {
        let x = vu.entry(e.dev).or_insert(e.t);
        *x = (*x).min(e.t);
    }
    let mut achat: HashMap<u32, i64> = HashMap::new();
    for e in v.evs_de(&ACHATS, f).filter(|e| !est_relance(v, e)) {
        let x = achat.entry(e.dev).or_insert(e.t);
        *x = (*x).max(e.t);
    }
    TYPES_PAYWALL.iter().map(|(_, _, src, var)| {
        let design = src.trim_start_matches("flow_");
        let devs: Vec<(&u32, &i64)> = vu.iter()
            .filter(|(d, _)| v.d.ab.get(d).is_some_and(|(va, de)| va == var && de == design)).collect();
        let convertis = devs.iter().filter(|(d, t)| achat.get(d).is_some_and(|a| a >= t)).count();
        (devs.len(), convertis)
    }).collect()
}

/// Les ventes -50 % des stores dans la fenêtre (le pays est celui du store).
fn nb_ventes_relance(v: &Vue, f: Fen) -> usize {
    v.relance.iter().filter(|x| f.dedans(x.t) && v.pays.is_none_or(|p| x.pays.as_deref() == Some(p))).count()
}

/// Les trois chemins vers l'annuel -50 % : chaque marche compte ceux qui ont aussi franchi les précédentes.
fn chemins_relance(v: &Vue, f: Fen) -> [Vec<usize>; 3] {
    let evs: Vec<&Ev> = v.d.evs.iter().filter(|e| f.dedans(e.t) && v.garde(e.dev)).collect();
    let qui = |test: &dyn Fn(&Ev) -> bool| -> HashSet<u32> { evs.iter().filter(|e| test(e)).map(|e| e.dev).collect() };
    let pas = |e: &Ev, ev: &str, pas: &[&str]| e.event == ev && e.a.as_deref().is_some_and(|s| pas.contains(&s));
    // payé : une vente -50 % des stores rattachée à l'appareil (winback_purchased de l'app n'arrive pas)
    let paye: HashSet<u32> = v.relance.iter().filter(|x| f.dedans(x.t)).filter_map(|x| x.dev).filter(|d| v.garde(*d)).collect();
    let lance = qui(&|e| e.event == "winback_purchase_started");
    let page = qui(&|e| e.event == "winback_page_viewed");
    // le bouton cadeau de l'app (en bas à gauche de l'accueil et du scan)
    let b1 = qui(&|e| e.event == "winback_widget_shown");
    let b2 = qui(&|e| e.event == "winback_widget_tapped");
    // la deuxième offre en pop-up : le cadeau après la croix du paywall, ou l'offre de sortie
    let p1 = qui(&|e| pas(e, "paywall_step", &["gift", "exit_gift"]) || e.event == "premium_exit_offer");
    let p2 = qui(&|e| pas(e, "paywall_step", &["offer50", "exit_offer"]) || pas(e, "premium_exit_offer", &["offer"]));
    let p3 = qui(&|e| pas(e, "paywall_step", &["payment50", "exit_payment"])
        || e.event == "premium_exit_offer" && e.b.as_deref() == Some("accepted"));
    let chaine = |marches: Vec<HashSet<u32>>| -> Vec<usize> {
        let mut courant: Option<HashSet<u32>> = None;
        marches.into_iter().map(|m| {
            let s: HashSet<u32> = match &courant { None => m, Some(c) => c.intersection(&m).copied().collect() };
            let n = s.len();
            courant = Some(s);
            n
        }).collect()
    };
    let bouton = chaine(vec![b1, b2.clone(), page.clone(), lance.clone(), paye.clone()]);
    let p3_ou_lance: HashSet<u32> = p3.union(&lance).copied().collect();
    let popup = chaine(vec![p1.clone(), p2, p3_ou_lance, paye.clone()]);
    // d'elle-même : la page du -50 % ouverte sans le bouton ni le pop-up
    let seule: HashSet<u32> = page.iter().filter(|d| !b2.contains(d) && !p1.contains(d)).copied().collect();
    let elle = chaine(vec![seule, lance, paye]);
    [bouton, popup, elle]
}

/// Les essais des stores démarrés dans la fenêtre, et ceux que l'utilisateur a résiliés depuis.
fn essais(v: &Vue, f: Fen) -> (usize, usize) {
    let garde = |a: &Abo| v.pays.is_none_or(|p| a.pays.as_deref() == Some(p));
    let debuts: HashSet<&str> = v.d.abos.iter()
        .filter(|a| a.type_ == "INITIAL_PURCHASE" && a.periode == "TRIAL" && f.dedans(a.t) && garde(a))
        .map(|a| a.id.as_str()).collect();
    let annules: HashSet<&str> = v.d.abos.iter()
        .filter(|a| a.type_ == "CANCELLATION" && a.periode == "TRIAL" && a.raison.as_deref() == Some("UNSUBSCRIBE"))
        .map(|a| a.id.as_str()).filter(|id| debuts.contains(id)).collect();
    (debuts.len(), annules.len())
}

fn paywall(v: &Vue, c: Fen, p: Fen) -> Value {
    let tc = types_paywall(v, c);
    let tp = types_paywall(v, p);
    let types: Vec<Value> = TYPES_PAYWALL.iter().zip(tc.iter().zip(&tp)).map(|((cle, nom, _, _), ((vc, cc), (vp, cp)))| {
        json!({
            "cle": cle, "nom": nom,
            "vus": k(Some(*vc as f64), Some(*vp as f64), *vc, *vp, "nb", 1),
            "convertis": k(Some(*cc as f64), Some(*cp as f64), *vc, *vp, "nb", 1),
            "conversion": k(part(*cc, *vc), part(*cp, *vp), *vc, *vp, "%", 1),
        })
    }).collect();
    let rc = chemins_relance(v, c);
    let rp = chemins_relance(v, p);
    let marches: [(&str, &str, &[&str]); 3] = [
        ("bouton", "Bouton cadeau (en bas à gauche)", &["Affiché", "Touché", "Offre vue", "Achat lancé", "Payé"]),
        ("popup", "Pop-up deuxième offre -50 %", &["Affiché", "Offre vue", "Achat lancé", "Payé"]),
        ("elle", "Y va d'elle-même", &["Offre vue", "Achat lancé", "Payé"]),
    ];
    let chemins: Vec<Value> = marches.iter().zip(rc.iter().zip(&rp)).map(|((cle, nom, noms), (xc, xp))| {
        let entree_c = xc.first().copied().unwrap_or(0);
        let entree_p = xp.first().copied().unwrap_or(0);
        let paye_c = xc.last().copied().unwrap_or(0);
        let paye_p = xp.last().copied().unwrap_or(0);
        json!({
            "cle": cle, "nom": nom,
            "marches": noms.iter().zip(xc.iter().zip(xp)).map(|(n, (a, b))| json!({"nom": n, "v": a, "a": b})).collect::<Vec<_>>(),
            "conversion": k(part(paye_c, entree_c), part(paye_p, entree_p), entree_c, entree_p, "%", 1),
        })
    }).collect();
    let recul = |f: Fen| f.decale(-RECUL_ESSAIS);
    let (ec, ac) = essais(v, recul(c));
    let (ep, ap) = essais(v, recul(p));
    let vus_c = v.devs(&["paywall_shown"], c).len();
    let vus_p = v.devs(&["paywall_shown"], p).len();
    let achats_c = v.evs_de(&ACHATS, c).map(|e| e.dev).collect::<HashSet<_>>().len();
    let achats_p = v.evs_de(&ACHATS, p).map(|e| e.dev).collect::<HashSet<_>>().len();
    let (rv_c, rv_p) = (nb_ventes_relance(v, c), nb_ventes_relance(v, p));

    json!({
        "vus": k(Some(vus_c as f64), Some(vus_p as f64), vus_c, vus_p, "nb", 1),
        "achats": k(Some(achats_c as f64), Some(achats_p as f64), vus_c, vus_p, "nb", 1),
        "conversion": k(part(achats_c, vus_c), part(achats_p, vus_p), vus_c, vus_p, "%", 1),
        "types": types,
        "chemins": chemins,
        "essais": k(Some(ec as f64), Some(ep as f64), ec, ep, "nb", 1),
        "essais_annules": k(part(ac, ec), part(ap, ep), ec, ep, "%", -1),
        "ventes_relance": k(Some(rv_c as f64), Some(rv_p as f64), rv_c, rv_p, "nb", 1),
    })
}

// ───────── in-app ─────────

/// Rétention JN : parmi les appareils installés sur 7 jours complets finis N jours avant aujourd'hui, ceux qui ont
/// ouvert l'app N jours après l'install (`days_since_install` ou `days_since_first_open` de `session_started`).
fn retention(v: &Vue, t: i64, decalage: i64) -> Vec<(usize, usize)> {
    let aujourdhui = naive(&jour_de(t)).unwrap_or_default();
    let mut install: HashMap<u32, NaiveDate> = HashMap::new();
    let mut retours: HashMap<u32, HashSet<i64>> = HashMap::new();
    // le premier jour où l'app envoie `session_started` dans les données lues
    let depuis = v.d.evs.iter().filter(|e| e.event == "session_started").map(|e| e.t).min().and_then(|t| naive(&jour_de(t)));
    for e in v.d.evs.iter().filter(|e| e.event == "session_started" && v.garde(e.dev)) {
        let Some(n) = e.n else { continue };
        let n = n as i64;
        let Some(j) = naive(&jour_de(e.t)) else { continue };
        let i = j - chrono::Duration::days(n);
        let x = install.entry(e.dev).or_insert(i);
        *x = (*x).min(i);
        retours.entry(e.dev).or_default().insert(n);
    }
    (1..=7).map(|n| {
        let fin = aujourdhui - chrono::Duration::days(n + decalage);
        // un appareil installé avant `depuis` n'est vu que s'il revient : on coupe la cohorte à ce jour-là,
        // et sous 3 jours de cohorte il n'y a pas de chiffre
        let Some(d) = depuis else { return (0, 0) };
        let debut = (fin - chrono::Duration::days(7)).max(d);
        if fin - debut < chrono::Duration::days(3) {
            return (0, 0);
        }
        let base: Vec<&u32> = install.iter().filter(|(_, i)| **i >= debut && **i < fin).map(|(d, _)| d).collect();
        let revenus = base.iter().filter(|d| retours.get(d).is_some_and(|r| r.contains(&n))).count();
        (revenus, base.len())
    }).collect()
}

/// Jours-appareils (jour de Paris) où l'événement a eu lieu, avec un filtre sur l'événement.
fn jours_devs(v: &Vue, noms: &[&str], f: Fen, test: impl Fn(&Ev) -> bool) -> HashSet<(u32, String)> {
    v.evs_de(noms, f).filter(|e| test(e)).map(|e| (e.dev, jour_de(e.t))).collect()
}

fn est_payant(e: &Ev) -> bool { e.c.as_deref() == Some("subscriber") || e.a.as_deref() == Some("subscriber") }
fn est_gratuit(e: &Ev) -> bool { e.c.as_deref() == Some("free") || e.a.as_deref() == Some("free") }

struct Semaine {
    actifs: usize,
    scans: usize,
    trouves: usize,
    bons: usize,
    listes: usize,
    produits: usize,
    courses: usize,
    recettes: usize,
    cuisinent: usize,
    accueil: [usize; 5],
    recherches_ok: usize,
    recherches: usize,
    durees: Vec<f64>,
    gratuits_jours: usize,
    gratuits_bout: usize,
    payants_jours: usize,
    scans_payants: usize,
    ia_trouve: usize,
    ia_total: usize,
    ia_ms: Vec<f64>,
    photos: usize,
    photographes: usize,
    soumis: usize,
    reponses_h: Vec<f64>,
    en_attente: usize,
}

const COURSES: [&str; 6] = ["list_created", "courses_v7_new_list_created", "list_item_added", "catalog_product_added_to_list",
    "list_item_checked", "list_opened"];
const PHOTOS: [&str; 3] = ["product_photo_sent", "ingredients_photo_sent", "product_submission_submitted"];

fn semaine(v: &Vue, f: Fen) -> Semaine {
    let actifs = v.actifs(f).len();
    let scans: Vec<&Ev> = v.evs("scan_completed", f).collect();
    let trouves: Vec<&&Ev> = scans.iter().filter(|e| e.b.as_deref() == Some("true")).collect();
    let bons = trouves.iter().filter(|e| e.a.as_deref() == Some("compatible")).count();
    let accueil = [
        v.devs(&["engagement_tab_viewed", "engagement_leaderboard_viewed"], f).len(),
        v.devs(&["quiz_finished"], f).len(),
        v.devs(&["engagement_rating_tapped"], f).len(),
        v.evs("zest_created", f).filter(|e| e.a.as_deref() == Some("false")).map(|e| e.dev).collect::<HashSet<_>>().len(),
        v.devs(&["catalog_search_submitted"], f).len(),
    ];
    let recherches: Vec<&Ev> = v.evs("catalog_search_submitted", f).collect();
    let durees: Vec<f64> = v.evs("session_summary", f).filter_map(|e| e.n).filter(|d| *d > 0.0 && *d < 4.0 * 3600.0).collect();
    let scans_gratuits = jours_devs(v, &["scan_completed"], f, est_gratuit);
    let bout = jours_devs(v, &["scan_quota_exhausted"], f, |_| true);
    let payants = jours_devs(v, &["session_started"], f, est_payant);
    let ia: Vec<&Ev> = v.evs_de(&["lookup_found", "lookup_not_found"], f).collect();
    let soumissions: Vec<&Soumission> = v.d.soumissions.iter()
        .filter(|s| f.dedans(s.cree) && v.pays.is_none_or(|p| s.user.and_then(|u| v.pays_user.get(&u)).is_some_and(|x| x == p)))
        .collect();
    Semaine {
        actifs,
        scans: scans.len(),
        trouves: trouves.len(),
        bons,
        listes: v.compte(&["list_created", "courses_v7_new_list_created"], f),
        produits: v.compte(&["list_item_added", "catalog_product_added_to_list", "list_item_checked"], f),
        courses: v.devs(&COURSES, f).len(),
        recettes: v.devs(&["recipe_opened"], f).len(),
        cuisinent: v.devs(&["recipe_cook_started"], f).len(),
        accueil,
        recherches_ok: recherches.iter().filter(|e| e.a.as_deref() == Some("true")).count(),
        recherches: recherches.len(),
        durees,
        gratuits_jours: scans_gratuits.len(),
        gratuits_bout: scans_gratuits.iter().filter(|x| bout.contains(x)).count(),
        payants_jours: payants.len(),
        scans_payants: scans.iter().filter(|e| est_payant(e)).count(),
        ia_trouve: ia.iter().filter(|e| e.event == "lookup_found").count(),
        ia_total: ia.len(),
        ia_ms: ia.iter().filter_map(|e| e.n).collect(),
        photos: v.compte(&PHOTOS, f),
        photographes: v.devs(&PHOTOS, f).len(),
        soumis: soumissions.len(),
        reponses_h: soumissions.iter().filter_map(|s| s.revue.map(|r| (r - s.cree) as f64 / 3600.0)).collect(),
        en_attente: soumissions.iter().filter(|s| s.revue.is_none()).count(),
    }
}

fn inapp(v: &Vue, c: Fen, p: Fen, t: i64) -> Value {
    let x = semaine(v, c);
    let y = semaine(v, p);
    let rc = retention(v, t, 0);
    let rp = retention(v, t, 7);
    let moyenne = |d: &[f64]| (!d.is_empty()).then(|| d.iter().sum::<f64>() / d.len() as f64);
    let nb = |a: usize, b: usize, base_a: usize, base_b: usize| k(Some(a as f64), Some(b as f64), base_a, base_b, "nb", 1);
    let pc = |a: usize, ba: usize, b: usize, bb: usize, sens: i8| k(part(a, ba), part(b, bb), ba, bb, "%", sens);
    let noms_accueil = ["Classement", "Quiz", "Note Zest", "Profils ajoutés", "Recherches"];
    json!({
        "actifs": nb(x.actifs, y.actifs, x.actifs, y.actifs),
        "retention": rc.iter().zip(&rp).enumerate().map(|(i, ((r, b), (ra, ba)))| json!({
            "j": i + 1, "k": k(part(*r, *b), part(*ra, *ba), *b, *ba, "%", 1),
        })).collect::<Vec<_>>(),
        "scans_par_actif": k(ratio(x.scans as f64, x.actifs), ratio(y.scans as f64, y.actifs), x.actifs, y.actifs, "dec", 1),
        "scans": nb(x.scans, y.scans, x.actifs, y.actifs),
        "verdict_bon": pc(x.bons, x.trouves, y.bons, y.trouves, 0),
        "courses": {
            "personnes": pc(x.courses, x.actifs, y.courses, y.actifs, 1),
            "listes": nb(x.listes, y.listes, x.actifs, y.actifs),
            "produits": nb(x.produits, y.produits, x.actifs, y.actifs),
        },
        "recettes": {
            "ouvrent": pc(x.recettes, x.actifs, y.recettes, y.actifs, 1),
            "cuisinent": nb(x.cuisinent, y.cuisinent, x.actifs, y.actifs),
        },
        "accueil": noms_accueil.iter().enumerate().map(|(i, nom)| json!({
            "nom": nom, "k": pc(x.accueil[i], x.actifs, y.accueil[i], y.actifs, 1),
        })).collect::<Vec<_>>(),
        "recherches_trouvees": pc(x.recherches_ok, x.recherches, y.recherches_ok, y.recherches, 1),
        "temps_moyen": k(moyenne(&x.durees), moyenne(&y.durees), x.durees.len(), y.durees.len(), "s", 1),
        "quota_gratuits": pc(x.gratuits_bout, x.gratuits_jours, y.gratuits_bout, y.gratuits_jours, 0),
        "scans_jour_payants": k(ratio(x.scans_payants as f64, x.payants_jours), ratio(y.scans_payants as f64, y.payants_jours),
                                x.payants_jours, y.payants_jours, "dec", 1),
        "ia": {
            "trouve": pc(x.ia_trouve, x.ia_total, y.ia_trouve, y.ia_total, 1),
            "recherches": nb(x.ia_total, y.ia_total, x.actifs, y.actifs),
            "delai": k(mediane(x.ia_ms.clone()).map(|m| m / 1000.0), mediane(y.ia_ms.clone()).map(|m| m / 1000.0),
                       x.ia_ms.len(), y.ia_ms.len(), "s", -1),
        },
        "crowd": {
            "photos": nb(x.photos, y.photos, x.actifs, y.actifs),
            "photographes": nb(x.photographes, y.photographes, x.actifs, y.actifs),
            "fiches": nb(x.soumis, y.soumis, x.soumis, y.soumis),
            "delai": k(mediane(x.reponses_h.clone()), mediane(y.reponses_h.clone()), x.reponses_h.len(), y.reponses_h.len(), "h", -1),
            "en_attente": nb(x.en_attente, y.en_attente, x.soumis, y.soumis),
        },
        "jours": par_jour(v, t),
    })
}

/// Les 14 derniers jours de Paris : actifs, scans, paywalls vus, débuts d'onboarding.
fn par_jour(v: &Vue, t: i64) -> Vec<Value> {
    let fin = jour_de(t);
    let jours = jour::derniers(14, &fin);
    let premier = jours.first().cloned().unwrap_or_default();
    let mut actifs: HashMap<String, HashSet<u32>> = HashMap::new();
    let mut scans: HashMap<String, usize> = HashMap::new();
    let mut paywalls: HashMap<String, HashSet<u32>> = HashMap::new();
    for e in v.d.evs.iter().filter(|e| v.garde(e.dev)) {
        let quoi = match e.event.as_str() {
            "session_started" | "scan_completed" | "paywall_shown" => e.event.as_str(),
            _ => continue,
        };
        let j = jour_de(e.t);
        if j < premier {
            continue;
        }
        match quoi {
            "session_started" => { actifs.entry(j).or_default().insert(e.dev); }
            "scan_completed" => *scans.entry(j).or_default() += 1,
            _ => { paywalls.entry(j).or_default().insert(e.dev); }
        }
    }
    jours.iter().map(|j| json!({
        "jour": j,
        "actifs": actifs.get(j).map_or(0, |s| s.len()),
        "scans": scans.get(j).copied().unwrap_or(0),
        "paywalls": paywalls.get(j).map_or(0, |s| s.len()),
    })).collect()
}
