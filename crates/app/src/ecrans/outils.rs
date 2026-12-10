//! L'écran Outils : tout ce qui fait tourner l'app sans être une source du cockpit, une ligne par outil (couleur,
//! dernière exécution, chiffre clé, lien). Et les signalements de l'app, montrés dans À traiter. Lu à la demande,
//! gardé une minute (docs/sources/outils.md).
use crate::commandes::{texte, Rep};
use crate::Etat;
use noyau::business::Business;
use noyau::jour::{self, Date};
use noyau::lecture::format as F;
use noyau::sources::outils as o;
use serde::Serialize;
use serde_json::Value;
use std::sync::Mutex;
use std::time::{Duration, Instant};
use tauri::State;

const GARDE: Duration = Duration::from_secs(60);
static CACHE: Mutex<Option<(String, Instant, VueOutils)>> = Mutex::new(None);

#[derive(Serialize, Clone)]
#[serde(rename_all = "camelCase")]
pub struct VueOutils {
    sous_titre: String,
    /// Rouges, oranges, verts : le résumé de la page.
    compte: [usize; 3],
    groupes: Vec<Groupe>,
}

#[derive(Serialize, Clone)]
pub struct Groupe {
    titre: &'static str,
    source: String,
    lignes: Vec<Ligne>,
}

/// Une ligne : la couleur (nom de variable de theme.css), le nom, la dernière exécution, le chiffre clé, ce qui
/// cloche, le lien.
#[derive(Serialize, Clone)]
pub struct Ligne {
    couleur: &'static str,
    nom: String,
    quand: String,
    chiffre: String,
    detail: Option<String>,
    lien: Option<String>,
}

const VERT: &str = "succes";
const ORANGE: &str = "ambre";
const ROUGE: &str = "danger";
const GRIS: &str = "tertiaire";

fn ligne(couleur: &'static str, nom: impl Into<String>, quand: String, chiffre: String, detail: Option<String>, lien: Option<String>) -> Ligne {
    Ligne { couleur, nom: nom.into(), quand, chiffre, detail, lien }
}

/// L'écran Outils du business choisi (le premier qui a une adresse Supabase).
#[tauri::command]
pub async fn outils(etat: State<'_, Etat>, business: Option<String>) -> Rep<VueOutils> {
    let l = crate::ecrans::lectures(&etat.store, business.as_deref())?;
    let b = l.businesses.iter().find(|b| b.config.supabase_url.is_some()).cloned()
        .ok_or("Ce business n'a pas d'adresse Supabase (Réglages, ou la graine : supabaseUrl).")?;
    if let Some(v) = CACHE.lock().ok().and_then(|c| c.as_ref().filter(|x| x.0 == b.id && x.1.elapsed() < GARDE).map(|x| x.2.clone())) {
        return Ok(v);
    }
    let ctx = etat.collecteur.contexte().map_err(texte)?;
    let maintenant = jour::maintenant();
    let (sb, win, cat, play, ph) = tokio::join!(
        o::supabase(&b, &ctx),
        o::taches_windows(),
        async { match b.config.catalogue_url.as_deref() { Some(u) => Some(o::catalogue(&ctx, u).await), None => None } },
        o::play(&b, &ctx),
        noyau::sources::posthog::tunnel_hier(&b, &ctx),
    );
    let mut groupes = vec![];
    let lien_sb = lien_supabase(&b);
    let tunnel_sb = sb.as_ref().ok().and_then(|v| v.get("tunnel_hier").cloned()).unwrap_or(Value::Null);
    match sb {
        Ok(v) => {
            groupes.push(Groupe { titre: "Données de l'app", source: format!("Supabase, lu à {}", F::heure(&maintenant)), lignes: donnees(&v, &maintenant, &lien_sb) });
            groupes.push(Groupe { titre: "Tâches Supabase (cron)", source: "Supabase cron.job_run_details".into(), lignes: crons(&v, &maintenant, &lien_sb) });
        }
        Err(e) => groupes.push(Groupe { titre: "Données de l'app", source: "Supabase".into(), lignes: vec![
            ligne(ROUGE, "Supabase", "illisible".into(), F::VIDE.into(), Some(e.to_string()), lien_sb.clone()),
        ] }),
    }
    if b.config.posthog_host.is_some() {
        let lignes = match ph {
            Ok((etapes, dernier)) => tunnel(&etapes, dernier, &tunnel_sb, &maintenant),
            Err(e) => vec![ligne(ROUGE, "PostHog", "illisible".into(), F::VIDE.into(), Some(e.to_string()), None)],
        };
        groupes.push(Groupe { titre: "PostHog, tunnel d'hier", source: format!("PostHog (HogQL) comparé à Supabase app_events, lu à {}", F::heure(&maintenant)), lignes });
    }
    let mut machine = vec![];
    if let Some(c) = cat {
        machine.push(catalogue(c, &maintenant, b.config.catalogue_url.as_deref().unwrap_or_default()));
    }
    match win {
        Ok(ts) => machine.extend(ts.iter().map(|t| windows(t, &maintenant))),
        Err(noyau::Erreur::NonConfigure(_)) => {}
        Err(e) => machine.push(ligne(ROUGE, "Planificateur de tâches", "illisible".into(), F::VIDE.into(), Some(e.to_string()), None)),
    }
    if !machine.is_empty() {
        groupes.push(Groupe { titre: "Sur ce PC", source: "Planificateur de tâches Windows et manifeste R2".into(), lignes: machine });
    }
    let claude: Vec<Ligne> = o::taches_claude().into_iter().filter_map(|t| tache_claude(t, &maintenant)).collect();
    if !claude.is_empty() {
        groupes.push(Groupe { titre: "Tâches planifiées Claude", source: "~/.claude/scheduled-tasks".into(), lignes: claude });
    }
    match play {
        Ok(v) => groupes.push(Groupe { titre: "Google Play", source: format!("API Google Play Developer, lue à {}", F::heure(&maintenant)), lignes: play_lignes(&v, &maintenant) }),
        Err(noyau::Erreur::NonConfigure(_)) => {}
        Err(e) => groupes.push(Groupe { titre: "Google Play", source: "API Google Play Developer".into(), lignes: vec![
            ligne(ROUGE, "API Google Play Developer", "illisible".into(), F::VIDE.into(), Some(e.to_string()), Some("https://play.google.com/console".into())),
        ] }),
    }
    let toutes = groupes.iter().flat_map(|g| &g.lignes);
    let compte = [ROUGE, ORANGE, VERT].map(|c| toutes.clone().filter(|l| l.couleur == c).count());
    let sous_titre = match compte {
        [0, 0, _] => format!("Tout tourne, vérifié à {}", F::heure(&maintenant)),
        [r, a, _] => [(r > 0).then(|| format!("{r} en panne")), (a > 0).then(|| format!("{a} à surveiller"))]
            .into_iter().flatten().collect::<Vec<_>>().join(", ") + &format!(", vérifié à {}", F::heure(&maintenant)),
    };
    let vue = VueOutils { sous_titre, compte, groupes };
    if let Ok(mut c) = CACHE.lock() {
        *c = Some((b.id, Instant::now(), vue.clone()));
    }
    Ok(vue)
}

/// Les signalements en attente et les avis « pas utile » commentés d'un scan, pour l'écran À traiter.
#[tauri::command]
pub async fn signalements(etat: State<'_, Etat>, business: Option<String>) -> Rep<Value> {
    let l = crate::ecrans::lectures(&etat.store, business.as_deref())?;
    let Some(b) = l.businesses.iter().find(|b| b.config.supabase_url.is_some()).cloned() else { return Ok(Value::Null) };
    let ctx = etat.collecteur.contexte().map_err(texte)?;
    let v = o::supabase(&b, &ctx).await.map_err(texte)?;
    let maintenant = jour::maintenant();
    let mut s = v.get("signalements").cloned().unwrap_or(Value::Null);
    for liste in ["liste", "avis_scan"] {
        if let Some(a) = s.get_mut(liste).and_then(Value::as_array_mut) {
            for x in a {
                let quand = x.get("quand").and_then(Value::as_str).and_then(jour::depuis_iso).map(|d| F::il_ya(&d, &maintenant));
                x["quand"] = quand.map(Value::from).unwrap_or(Value::Null);
            }
        }
    }
    s["lu"] = Value::from(format!("Supabase, lu à {}", F::heure(&maintenant)));
    Ok(s)
}

fn lien_supabase(b: &Business) -> Option<String> {
    let hote = b.config.supabase_url.as_deref()?.split("//").nth(1)?.split('.').next()?.to_string();
    Some(format!("https://supabase.com/dashboard/project/{hote}"))
}

fn n(v: &Value, p: &str) -> f64 { v.pointer(p).and_then(Value::as_f64).unwrap_or(0.0) }
fn date(v: &Value, p: &str) -> Option<Date> { v.pointer(p).and_then(Value::as_str).and_then(jour::depuis_iso) }
fn il_ya(d: Option<Date>, m: &Date) -> String { d.map(|d| F::il_ya(&d, m)).unwrap_or_else(|| "jamais".into()) }
fn heures(d: Option<Date>, m: &Date) -> f64 { d.map(|d| (*m - d).num_minutes() as f64 / 60.0).unwrap_or(f64::INFINITY) }
fn e(x: f64) -> String { F::entier(x) }

/// Le tunnel d'hier : une ligne de fraîcheur (le dernier événement reçu par PostHog), puis une par étape, PostHog
/// comparé à Supabase (vert à 5 % d'écart ou moins, orange à 20 %, rouge au-delà), et le tunnel en personnes.
fn tunnel(etapes: &[(String, i64, i64)], dernier: i64, sb: &Value, m: &Date) -> Vec<Ligne> {
    use noyau::sources::posthog::TUNNEL;
    let mut lignes = vec![];
    let recu = (dernier > 0).then(|| chrono::DateTime::from_timestamp(dernier, 0)).flatten();
    let age = heures(recu, m);
    lignes.push(ligne(
        if age > 24.0 { ROUGE } else if age > 2.0 { ORANGE } else { VERT },
        "Événements reçus par PostHog", il_ya(recu, m),
        recu.map(|d| format!("dernier événement du tunnel le {}", F::jour_heure(&d))).unwrap_or_else(|| "aucun événement sur 48 h".into()),
        (age > 2.0).then(|| "PostHog a du retard : le relais Supabase rattrape, ou ne tourne plus (voir Données de l'app)".into()),
        Some("https://us.posthog.com/events".into()),
    ));
    let trouve = |ev: &str| etapes.iter().find(|x| x.0 == ev).map(|x| (x.1, x.2)).unwrap_or((0, 0));
    for (ev, nom) in TUNNEL {
        let (n_ph, _) = trouve(ev);
        let n_sb = sb.get(ev).and_then(Value::as_i64).unwrap_or(0);
        let ecart = if n_sb > 0 { (n_ph - n_sb) as f64 / n_sb as f64 } else if n_ph > 0 { 1.0 } else { 0.0 };
        let c = if n_ph == 0 && n_sb == 0 { GRIS } else if ecart.abs() <= 0.05 { VERT } else if ecart.abs() <= 0.2 { ORANGE } else { ROUGE };
        lignes.push(ligne(c, format!("{nom} ({ev})"), "hier".into(),
            format!("PostHog {} ; Supabase {}", e(n_ph as f64), e(n_sb as f64)),
            (ecart.abs() > 0.05).then(|| format!("écart de {}{} entre PostHog et Supabase", if ecart > 0.0 { "+" } else { "" }, F::pourcent(ecart, 0))),
            None));
    }
    let [(_, a), (_, p), _, (_, z)] = TUNNEL.map(|(ev, _)| trouve(ev));
    if a > 0 {
        lignes.push(ligne(VERT, "Tunnel en personnes (PostHog)", "hier".into(),
            format!("{} voient l'onboarding, {} le paywall ({}), {} achètent ({} des onboardings)",
                e(a as f64), e(p as f64), F::pourcent(p as f64 / a as f64, 0), e(z as f64), F::pourcent(z as f64 / a as f64, 1)),
            None, Some("https://us.posthog.com/insights".into())));
    }
    lignes
}

fn donnees(v: &Value, m: &Date, lien: &Option<String>) -> Vec<Ligne> {
    let fonction = |f: &str| lien.as_ref().map(|l| format!("{l}/functions/{f}/logs"));
    let mut lignes = vec![];

    // relais PostHog
    let curseur = date(v, "/relais/curseur");
    let retard = heures(curseur, m);
    let passe = heures(date(v, "/relais/dernier"), m);
    let erreur = v.pointer("/relais/erreur").and_then(Value::as_str).filter(|s| !s.is_empty());
    let (c, detail) = if passe > 0.25 {
        (ROUGE, Some(format!("le relais ne tourne plus depuis {}", il_ya(date(v, "/relais/dernier"), m))))
    } else if retard > 2.0 {
        (ORANGE, Some(format!("rattrapage en cours : PostHog a les événements jusqu'au {}{}",
            curseur.map(|d| F::jour_heure(&d)).unwrap_or_default(), erreur.map(|e| format!(" ; dernier souci : {}", e.chars().take(120).collect::<String>())).unwrap_or_default())))
    } else if erreur.is_some() {
        (ORANGE, erreur.map(|e| e.chars().take(160).collect()))
    } else {
        (VERT, None)
    };
    lignes.push(ligne(c, "Relais Supabase vers PostHog (posthog-relay-2min)", il_ya(date(v, "/relais/dernier"), m),
        format!("{} événements envoyés au dernier passage, {} au total", e(n(v, "/relais/envoyes")), e(n(v, "/relais/total"))), detail, fonction("posthog-relay")));

    // crowdsourcing
    let vieux = n(v, "/crowd/attente_vieux");
    lignes.push(ligne(
        if vieux > 10.0 { ROUGE } else if vieux > 0.0 { ORANGE } else { VERT },
        "Crowdsourcing (process-submissions, contribute-product-photo)",
        il_ya(date(v, "/crowd/dernier"), m),
        format!("24 h : {} reçus, {} traités dont {} automatiquement, {} publiés, {} rejetés ; {} en attente",
            e(n(v, "/crowd/recus24")), e(n(v, "/crowd/traites24")), e(n(v, "/crowd/auto24")), e(n(v, "/crowd/publies24")),
            e(n(v, "/crowd/rejetes24")), e(n(v, "/crowd/attente"))),
        (vieux > 0.0).then(|| format!("{} envois attendent depuis plus de 24 h", e(vieux))),
        fonction("process-submissions"),
    ));

    // recherche IA
    let (total, echecs) = (n(v, "/ia/total7"), n(v, "/ia/echecs7"));
    let part = if total > 0.0 { echecs / total } else { 0.0 };
    let causes = v.pointer("/ia/causes").and_then(Value::as_array).map(|a| a.iter().map(|c| format!("{} ({})",
        c.get("cause").and_then(Value::as_str).unwrap_or("?"), e(c.get("n").and_then(Value::as_f64).unwrap_or(0.0)))).collect::<Vec<_>>().join(", "));
    lignes.push(ligne(
        if part > 0.3 { ROUGE } else if part > 0.1 { ORANGE } else { VERT },
        "Recherche IA d'un produit (ai-product-lookup)",
        il_ya(date(v, "/ia/dernier"), m),
        format!("7 jours : {} échecs sur {} ({}) ; {} trouvés, {} introuvables, {} douteux ; 24 h : {} échecs sur {}",
            e(echecs), e(total), F::pourcent(part, 0), e(n(v, "/ia/trouves7")), e(n(v, "/ia/introuvables7")), e(n(v, "/ia/doutes7")),
            e(n(v, "/ia/echecs24")), e(n(v, "/ia/total24"))),
        causes.filter(|c| !c.is_empty()).map(|c| format!("Causes : {c}")),
        fonction("ai-product-lookup"),
    ));

    // notifications push (l'app n'utilise Firebase que pour FCM : la vérité des envois est push_log)
    let (ok, ko) = (n(v, "/push/acceptes24"), n(v, "/push/echecs24"));
    let part = if ok + ko > 0.0 { ko / (ok + ko) } else { 0.0 };
    lignes.push(ligne(
        if heures(date(v, "/push/dernier"), m) > 24.0 { ROUGE } else if part > 0.15 { ORANGE } else { VERT },
        "Notifications push (FCM et APNs)",
        il_ya(date(v, "/push/dernier"), m),
        format!("24 h : {} acceptées, {} échecs ({}), {} sans appareil", e(ok), e(ko), F::pourcent(part, 0), e(n(v, "/push/sans_appareil24"))),
        None,
        lien.as_ref().map(|l| format!("{l}/editor")),
    ));

    // liens
    let clics = n(v, "/liens/clics24");
    let attributions = n(v, "/liens/attributions24");
    lignes.push(ligne(
        if clics > 20.0 && attributions == 0.0 { ORANGE } else { VERT },
        "Liens courts (go, attrib)",
        il_ya(date(v, "/liens/dernier_clic"), m),
        format!("24 h : {} clics hors robots, {} installs attribuées", e(clics), e(attributions)),
        (clics > 20.0 && attributions == 0.0).then(|| format!("aucune install attribuée depuis {}", il_ya(date(v, "/liens/derniere_attribution"), m))),
        fonction("attrib"),
    ));

    // traductions
    let d = date(v, "/traductions/dernier");
    lignes.push(ligne(
        if heures(d, m) > 48.0 { ORANGE } else { VERT },
        "Traduction des ingrédients (translate-ingredients)",
        il_ya(d, m),
        format!("{} traductions nouvelles en 24 h", e(n(v, "/traductions/n24"))),
        None,
        fonction("translate-ingredients"),
    ));

    // appels sortants des cron (pg_net)
    let (ok, ko) = (n(v, "/appels/ok24"), n(v, "/appels/ko24"));
    let part = if ok + ko > 0.0 { ko / (ok + ko) } else { 0.0 };
    lignes.push(ligne(
        if part > 0.2 { ROUGE } else if part > 0.05 { ORANGE } else { VERT },
        "Appels des cron vers les fonctions (pg_net)",
        "24 h".into(),
        format!("{} réussis, {} en échec ou sans réponse ({})", e(ok), e(ko), F::pourcent(part, 0)),
        None,
        lien.as_ref().map(|l| format!("{l}/logs/edge-functions")),
    ));

    // rapport Vision
    if let Some(jour_vision) = v.pointer("/vision/date").and_then(Value::as_str) {
        let maj = date(v, "/vision/maj");
        let attendu = jour::aujourdhui();
        lignes.push(ligne(
            if jour_vision >= attendu.as_str() { VERT } else if heures(maj, m) < 48.0 { ORANGE } else { ROUGE },
            "Rapport Vision de la nuit (cockpit_vision)",
            il_ya(maj, m),
            format!("dernier rapport : {jour_vision}"),
            v.pointer("/vision/tracking").and_then(Value::as_str).map(|t| format!("Santé du tracking : {t}")),
            None,
        ));
    }
    lignes
}

fn crons(v: &Value, m: &Date, lien: &Option<String>) -> Vec<Ligne> {
    let lien = lien.as_ref().map(|l| format!("{l}/integrations/cron/jobs"));
    v.get("cron").and_then(Value::as_array).into_iter().flatten().map(|j| {
        let nom = j.get("nom").and_then(Value::as_str).unwrap_or("?");
        let actif = j.get("actif").and_then(Value::as_bool).unwrap_or(false);
        let dernier = j.get("dernier").and_then(Value::as_str).and_then(jour::depuis_iso);
        let statut = j.get("statut").and_then(Value::as_str).unwrap_or("");
        let (ok, ko) = (n(j, "/succes24"), n(j, "/echecs24"));
        let (couleur, detail) = if !actif {
            (GRIS, Some("en pause".to_string()))
        } else if dernier.is_none() {
            (ORANGE, Some("jamais lancée depuis 8 jours".into()))
        } else if statut == "failed" {
            (ROUGE, j.get("message").and_then(Value::as_str).map(|s| format!("dernier passage en échec : {s}")))
        } else if heures(dernier, m) > 26.0 {
            (ROUGE, Some(format!("plus lancée depuis {}", il_ya(dernier, m))))
        } else if ko > 0.0 {
            (ORANGE, Some(format!("{} échecs sur 24 h", e(ko))))
        } else {
            (VERT, None)
        };
        let planif = j.get("planif").and_then(Value::as_str).unwrap_or("");
        ligne(couleur, nom, il_ya(dernier, m), format!("{} passages réussis sur 24 h ({planif})", e(ok)), detail, lien.clone())
    }).collect()
}

fn catalogue(c: noyau::Res<Value>, m: &Date, adresse: &str) -> Ligne {
    let lien = Some(format!("{}/manifest.json", adresse.trim_end_matches('/')));
    match c {
        Ok(v) => {
            let d = date(&v, "/generated_at");
            let h = heures(d, m);
            let lignes: f64 = v.get("rows").and_then(Value::as_object).map(|o| o.values().filter_map(Value::as_f64).sum()).unwrap_or(0.0);
            ligne(
                if h > 54.0 { ROUGE } else if h > 30.0 { ORANGE } else { VERT },
                "Catalogue R2 en ligne",
                il_ya(d, m),
                format!("{} produits, {} Mo", e(lignes), e(n(&v, "/size_bytes") / 1e6)),
                (h > 30.0).then(|| "le fichier en ligne a plus d'un jour : l'export de nuit n'a pas publié".into()),
                lien,
            )
        }
        Err(e) => ligne(ROUGE, "Catalogue R2 en ligne", "illisible".into(), F::VIDE.into(), Some(e.to_string()), lien),
    }
}

fn windows(t: &o::TacheWindows, m: &Date) -> Ligne {
    let derniere = t.derniere.as_deref().and_then(jour::depuis_iso);
    let journal_ko = t.journal.as_ref().is_some_and(|(l, _)| {
        let l = l.to_lowercase();
        ["échec", "echec", "error", "erreur", "traceback"].iter().any(|x| l.contains(x))
    });
    let sens = t.resultat.and_then(o::sens_resultat);
    let (couleur, detail) = if t.etat == "Disabled" {
        (GRIS, Some("désactivée".to_string()))
    } else if t.etat == "Running" {
        (VERT, Some("en cours".to_string()))
    } else if let Some(s) = sens.filter(|_| t.resultat != Some(0x41303)) {
        (ROUGE, Some(s))
    } else if journal_ko {
        (ROUGE, Some("le journal finit sur une erreur".into()))
    } else {
        (VERT, None)
    };
    let chiffre = t.journal.as_ref().map(|(l, quand)| format!("journal {} : {l}", jour::depuis_iso(quand).map(|d| F::il_ya(&d, m)).unwrap_or_default()))
        .unwrap_or_else(|| t.prochaine.as_deref().and_then(jour::depuis_iso).map(|d| format!("prochaine : {}", F::jour_heure(&d))).unwrap_or_default());
    ligne(couleur, &t.nom, il_ya(derniere, m), chiffre, detail, None)
}

/// Une tâche Claude ; celles sans trace ni changement depuis 30 jours (rappels ponctuels passés) ne sont pas montrées.
fn tache_claude(t: o::TacheClaude, m: &Date) -> Option<Ligne> {
    let trace = t.trace.as_deref().and_then(jour::depuis_iso);
    let modifiee = t.modifiee.as_deref().and_then(jour::depuis_iso);
    if heures(trace, m) > 24.0 * 30.0 && heures(modifiee, m) > 24.0 * 30.0 {
        return None;
    }
    let h = heures(trace, m);
    let (couleur, quand) = match trace {
        Some(_) if h <= 30.0 => (VERT, il_ya(trace, m)),
        Some(_) => (ORANGE, il_ya(trace, m)),
        None => (GRIS, "pas de trace sur le disque".into()),
    };
    Some(ligne(couleur, t.id, quand, t.description.chars().take(160).collect(), None, None))
}

fn play_lignes(v: &Value, m: &Date) -> Vec<Ligne> {
    let avis = v.get("avis").and_then(Value::as_array).cloned().unwrap_or_default();
    let etoiles: Vec<f64> = avis.iter().filter_map(|a| a.get("etoiles").and_then(Value::as_f64)).collect();
    let moyenne = if etoiles.is_empty() { 0.0 } else { etoiles.iter().sum::<f64>() / etoiles.len() as f64 };
    let mauvais = etoiles.iter().filter(|e| **e <= 2.0).count();
    let dernier = avis.iter().filter_map(|a| a.get("quand").and_then(Value::as_i64)).max()
        .and_then(|s| chrono::DateTime::from_timestamp(s, 0));
    let mut lignes = vec![ligne(
        if !etoiles.is_empty() && moyenne < 3.5 { ORANGE } else { VERT },
        "Avis Google Play, 7 derniers jours",
        il_ya(dernier, m),
        if etoiles.is_empty() { "aucun avis cette semaine".into() } else {
            format!("{} avis, moyenne {} sur 5, {} à 1 ou 2 étoiles", etoiles.len(), F::decimal(moyenne, 1), mauvais)
        },
        avis.iter().find(|a| a.get("etoiles").and_then(Value::as_f64).is_some_and(|e| e <= 2.0))
            .and_then(|a| a.get("texte").and_then(Value::as_str)).map(|t| format!("Dernier avis négatif : « {} »", t.chars().take(160).collect::<String>())),
        Some("https://play.google.com/console".into()),
    )];
    for p in v.get("pistes").and_then(Value::as_array).into_iter().flatten() {
        let piste = p.get("piste").and_then(Value::as_str).unwrap_or("?");
        let statut = p.get("statut").and_then(Value::as_str).unwrap_or("?");
        let couleur = match statut { "completed" | "inProgress" => VERT, "halted" => ROUGE, _ => GRIS };
        let part = p.get("part").and_then(Value::as_f64).map(|x| format!(", {} des appareils", F::pourcent(x, 0))).unwrap_or_default();
        let statut_fr = match statut { "completed" => "publiée", "inProgress" => "en déploiement", "halted" => "arrêtée", "draft" => "brouillon", s => s };
        lignes.push(ligne(couleur, format!("Version Play, piste {piste}"), F::VIDE.into(),
            format!("{} : {statut_fr}{part}", p.get("nom").and_then(Value::as_str).unwrap_or("?")), None, Some("https://play.google.com/console".into())));
    }
    lignes
}
