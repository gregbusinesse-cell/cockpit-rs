//! Les outils qui font tourner l'app sans être une source du cockpit : tâches planifiées de Windows et de Claude, cron
//! et fonctions de Supabase (`cockpit_outils`, outils/supabase/cockpit_outils.sql), catalogue publié sur R2, Google
//! Play (avis, notes, versions). Lus à la demande par l'écran Outils, rien n'est gardé en base. Voir docs/sources/outils.md.
use crate::business::Business;
use crate::collecte::{commande, Contexte, Requete};
use crate::erreur::{format_err, Erreur, Res};
use crate::jour;
use crate::sources::{play_console, supabase};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::path::{Path, PathBuf};

/// L'état des cron, du relais PostHog, du crowdsourcing, de la recherche IA, des push, des liens et des signalements.
pub async fn supabase(b: &Business, ctx: &Contexte) -> Res<Value> {
    let cle = ctx.secrets.valeur(supabase::NOM_CLE, b).await?;
    let url = b.config.supabase_url.as_deref()
        .ok_or_else(|| Erreur::NonConfigure(format!("{} : pas d'adresse Supabase", b.nom)))?;
    let r = Requete::new(format!("{}/rest/v1/rpc/cockpit_outils", url.trim_end_matches('/')), "POST")
        .jeton(&cle).entete("apikey", &cle).json(&json!({})).delai(30);
    crate::collecte::http::decoder(&ctx.http.donnees(&r).await?)
}

// tâches planifiées de Windows

/// Une tâche du Planificateur de Windows, telle que PowerShell la rend.
#[derive(Debug, Deserialize, Serialize)]
pub struct TacheWindows {
    pub nom: String,
    pub etat: String,
    pub derniere: Option<String>,
    pub resultat: Option<i64>,
    #[serde(default, deserialize_with = "texte_ou_rien")]
    pub prochaine: Option<String>,
    pub programme: Option<String>,
    pub arguments: Option<String>,
    pub dossier: Option<String>,
    /// La dernière ligne de son journal et quand il a été écrit, quand la tâche en a un.
    #[serde(default)]
    pub journal: Option<(String, String)>,
}

fn texte_ou_rien<'de, D: serde::Deserializer<'de>>(d: D) -> Result<Option<String>, D::Error> {
    Ok(Value::deserialize(d)?.as_str().map(str::to_string))
}

const SCRIPT_TACHES: &str = "[Console]::OutputEncoding=[Text.Encoding]::UTF8; @(Get-ScheduledTask -TaskPath '\\' | ForEach-Object { $i = $_ | Get-ScheduledTaskInfo -ErrorAction SilentlyContinue; $a = $_.Actions | Select-Object -First 1; [pscustomobject]@{ nom=$_.TaskName; etat=[string]$_.State; derniere=$(if($i.LastRunTime -and $i.LastRunTime.Year -gt 2000){$i.LastRunTime.ToString('o')}); resultat=$i.LastTaskResult; prochaine=$(if($i.NextRunTime){$i.NextRunTime.ToString('o')}); programme=$a.Execute; arguments=$a.Arguments; dossier=$a.WorkingDirectory } }) | ConvertTo-Json -Compress";

/// Les tâches de la racine du Planificateur qui lancent un script du dossier personnel (hors `AppData`, où vivent
/// celles des logiciels installés). Windows seulement.
pub async fn taches_windows() -> Res<Vec<TacheWindows>> {
    if !cfg!(windows) {
        return Err(Erreur::NonConfigure("le Planificateur de tâches n'existe que sous Windows".into()));
    }
    let maison = dirs::home_dir().map(|m| m.to_string_lossy().to_lowercase()).unwrap_or_default();
    let sortie = commande::lancer("powershell", &["-NoProfile", "-NonInteractive", "-Command", SCRIPT_TACHES]).await?;
    let toutes: Vec<TacheWindows> = crate::collecte::http::decoder(&sortie)?;
    Ok(toutes.into_iter().filter(|t| a_nous(t, &maison)).map(|mut t| { t.journal = journal(&t); t }).collect())
}

fn a_nous(t: &TacheWindows, maison: &str) -> bool {
    let tout = [&t.programme, &t.arguments, &t.dossier].iter().filter_map(|x| x.as_deref()).collect::<Vec<_>>().join(" ").to_lowercase();
    !maison.is_empty() && tout.contains(maison) && !tout.contains("\\appdata\\")
}

/// Le journal d'une tâche : le fichier `.log` de ses arguments (`>> "…\x.log"`), sinon le `.log` le plus récent de son
/// dossier de travail.
fn journal(t: &TacheWindows) -> Option<(String, String)> {
    let dans_arguments = t.arguments.as_deref().and_then(|a| {
        regex::Regex::new(r#"([A-Za-z]:\\[^"<>|]+?\.log)"#).ok()?.captures(a).map(|c| PathBuf::from(&c[1]))
    });
    let fichier = dans_arguments.or_else(|| {
        let d = t.dossier.as_deref()?;
        std::fs::read_dir(d).ok()?.filter_map(|e| e.ok()).map(|e| e.path())
            .filter(|p| p.extension().is_some_and(|x| x == "log"))
            .max_by_key(|p| p.metadata().and_then(|m| m.modified()).ok())
    })?;
    derniere_ligne(&fichier)
}

/// La dernière ligne non vide d'un fichier (lue dans ses 8 derniers Ko) et sa date de modification, ISO.
fn derniere_ligne(f: &Path) -> Option<(String, String)> {
    use std::io::{Read, Seek, SeekFrom};
    let mut fichier = std::fs::File::open(f).ok()?;
    let taille = fichier.metadata().ok()?.len();
    fichier.seek(SeekFrom::Start(taille.saturating_sub(8192))).ok()?;
    let mut fin = Vec::new();
    fichier.read_to_end(&mut fin).ok()?;
    let texte = String::from_utf8_lossy(&fin);
    let ligne = texte.lines().rev().map(str::trim).find(|l| !l.is_empty())?;
    let quand = chrono::DateTime::<chrono::Utc>::from(fichier.metadata().ok()?.modified().ok()?).to_rfc3339();
    Some((ligne.chars().take(240).collect(), quand))
}

/// Ce que veut dire le dernier résultat d'une tâche Windows (code non signé), `None` quand c'est un succès.
pub fn sens_resultat(code: i64) -> Option<String> {
    Some(match code {
        0 => return None,
        0x41301 => "en cours".into(),
        0x41303 => "jamais lancée".into(),
        0x4131F => "dernière exécution non terminée".into(),
        0xC000013A => "interrompue (PC éteint ou fenêtre fermée pendant l'exécution)".into(),
        0x8007052B => "refusée : mot de passe Windows de la tâche à ressaisir".into(),
        0x80070002 => "fichier introuvable".into(),
        0x8007042B => "le script s'est arrêté brutalement".into(),
        0x800710E0 => "refusée par le Planificateur".into(),
        1 => "le script a échoué (code 1)".into(),
        c => format!("code d'erreur 0x{c:X}"),
    })
}

// tâches planifiées de Claude

/// Une tâche planifiée de Claude Code (`~/.claude/scheduled-tasks/<id>/SKILL.md`).
#[derive(Debug, Serialize)]
pub struct TacheClaude {
    pub id: String,
    pub description: String,
    /// La dernière trace laissée par une exécution (un fichier écrit à côté du SKILL.md), ISO.
    pub trace: Option<String>,
    /// La dernière modification du SKILL.md, ISO.
    pub modifiee: Option<String>,
}

pub fn taches_claude() -> Vec<TacheClaude> {
    let Some(dossier) = dirs::home_dir().map(|m| m.join(".claude").join("scheduled-tasks")) else { return vec![] };
    let Ok(lus) = std::fs::read_dir(&dossier) else { return vec![] };
    let mut taches: Vec<TacheClaude> = lus.filter_map(|e| e.ok()).filter(|e| e.path().join("SKILL.md").is_file()).map(|e| {
        let d = e.path();
        let skill = std::fs::read_to_string(d.join("SKILL.md")).unwrap_or_default();
        let description = skill.lines().find_map(|l| l.strip_prefix("description:")).unwrap_or_default().trim().to_string();
        let trace = std::fs::read_dir(&d).ok().into_iter().flatten().filter_map(|f| f.ok())
            .filter(|f| f.file_name() != "SKILL.md")
            .filter_map(|f| f.metadata().and_then(|m| m.modified()).ok())
            .max()
            .map(|t| chrono::DateTime::<chrono::Utc>::from(t).to_rfc3339());
        let modifiee = std::fs::metadata(d.join("SKILL.md")).and_then(|m| m.modified()).ok()
            .map(|t| chrono::DateTime::<chrono::Utc>::from(t).to_rfc3339());
        TacheClaude { id: e.file_name().to_string_lossy().into_owned(), description, trace, modifiee }
    }).collect();
    taches.sort_by(|a, b| a.id.cmp(&b.id));
    taches
}

// catalogue R2

/// Le manifeste public du catalogue (`<adresse>/manifest.json`) : version, date, taille, lignes par pays.
pub async fn catalogue(ctx: &Contexte, adresse: &str) -> Res<Value> {
    let r = Requete::get(format!("{}/manifest.json", adresse.trim_end_matches('/'))).delai(20);
    crate::collecte::http::decoder(&ctx.http.donnees(&r).await?)
}

// Google Play

const PORTEE_PLAY: &str = "https://www.googleapis.com/auth/androidpublisher";
const PLAY: &str = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications";

/// La clé du compte de service qui lit l'API Google Play Developer : `<business>-play-api.json` dans `~/.googleplay`
/// ou `~/.playconsole`, sinon celle des rapports Play.
pub fn cle_play(b: &Business) -> Option<PathBuf> {
    let m = dirs::home_dir()?;
    [
        m.join(".googleplay").join(format!("{}-play-api.json", b.id)),
        m.join(".playconsole").join(format!("{}-play-api.json", b.id)),
        m.join(".googleplay").join(format!("{}-play-publisher-nouveau.json", b.id)),
        m.join(".googleplay").join(format!("{}-play-publisher.json", b.id)),
    ].into_iter().find(|p| p.is_file())
}

/// Les avis de la dernière semaine (ce que l'API garde) et les versions de chaque piste. Les pistes se lisent dans
/// une édition ouverte puis supprimée sans rien valider : rien ne change sur la fiche.
pub async fn play(b: &Business, ctx: &Contexte) -> Res<Value> {
    let paquet = b.config.play_package.as_deref().filter(|p| !p.is_empty())
        .ok_or_else(|| Erreur::NonConfigure(format!("{} : pas de paquet Play", b.nom)))?;
    let fichier = cle_play(b).ok_or_else(|| Erreur::NonConfigure(format!("{} : pas de clé de compte de service Play", b.nom)))?;
    let compte = play_console::compte(&fichier)?;
    let jeton = play_console::jeton_pour(&compte, &ctx.http, &jour::maintenant(), PORTEE_PLAY).await?;
    let base = format!("{PLAY}/{paquet}");
    let avis = ctx.http.objet(&Requete::get(format!("{base}/reviews?maxResults=100")).jeton(&jeton)).await?;
    let avis: Vec<Value> = avis.get("reviews").and_then(Value::as_array).into_iter().flatten().filter_map(|r| {
        let c = r.get("comments")?.as_array()?.iter().find_map(|c| c.get("userComment"))?;
        Some(json!({
            "etoiles": c.get("starRating"),
            "texte": c.get("text").and_then(Value::as_str).map(str::trim),
            "quand": c.pointer("/lastModified/seconds").and_then(|s| s.as_str().and_then(|s| s.parse::<i64>().ok()).or(s.as_i64())),
            "version": c.get("appVersionName"),
        }))
    }).collect();
    let edition = ctx.http.objet(&Requete::new(format!("{base}/edits"), "POST").jeton(&jeton).json(&json!({}))).await?;
    let id = edition.get("id").and_then(Value::as_str).ok_or_else(|| format_err("édition Play sans identifiant"))?.to_string();
    let pistes = ctx.http.objet(&Requete::get(format!("{base}/edits/{id}/tracks")).jeton(&jeton)).await;
    let _ = ctx.http.donnees(&Requete::new(format!("{base}/edits/{id}"), "DELETE").jeton(&jeton)).await;
    let pistes: Vec<Value> = pistes?.get("tracks").and_then(Value::as_array).into_iter().flatten().flat_map(|t| {
        let piste = t.get("track").cloned().unwrap_or(Value::Null);
        t.get("releases").and_then(Value::as_array).into_iter().flatten().map(move |r| json!({
            "piste": piste,
            "nom": r.get("name"),
            "statut": r.get("status"),
            "part": r.get("userFraction"),
        })).collect::<Vec<_>>()
    }).collect();
    Ok(json!({ "avis": avis, "pistes": pistes }))
}
