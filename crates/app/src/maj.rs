//! Version Zest : mises à jour automatiques et graine par défaut.
//!
//! - Au démarrage, toutes les 30 minutes et à chaque « Tout relancer » (bouton ↻, Ctrl+R, F5), l'app regarde
//!   `latest.json` de la dernière release GitHub (gregbusinesse-cell/cockpit-rs). S'il y a une version plus récente,
//!   elle la télécharge, vérifie sa signature et l'installe, puis redémarre.
//! - Au premier lancement, sans graine, on écrit celle de Zest (aucune clé dedans, seulement des identifiants publics).

use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;
use tauri::AppHandle;
use tauri_plugin_updater::UpdaterExt;

const GRAINE_ZEST: &str = include_str!("../graine_zest.json");

static EN_COURS: AtomicBool = AtomicBool::new(false);

/// Un updater qui, sous Windows, prépare la réouverture de l'app juste avant que l'installeur la ferme : le plugin quitte le
/// processus après avoir lancé l'installeur (`app.restart()` n'est alors jamais atteint), et la relance par l'installeur (`/R`)
/// ne suffit pas toujours. Ce relais attend la fin de l'installeur, puis rouvre Cockpit seulement s'il n'est pas déjà rouvert.
fn updater(app: &AppHandle) -> Result<tauri_plugin_updater::Updater, tauri_plugin_updater::Error> {
    app.updater_builder().on_before_exit(relance_de_secours).build()
}

#[cfg(windows)]
fn relance_de_secours() {
    use std::os::windows::process::CommandExt;
    let Ok(exe) = std::env::current_exe() else { return };
    let Some(nom) = exe.file_stem().and_then(|s| s.to_str()).map(str::to_string) else { return };
    let guillemet = |t: &str| t.replace('\'', "''");
    let script = format!(
        "$exe='{}';$n='{}';$t=Get-Date;Start-Sleep 3;\
         while(((Get-Date)-$t).TotalSeconds -lt 150){{\
           if(Get-Process -Name $n -ErrorAction SilentlyContinue){{exit}};\
           if(-not (Get-Process | Where-Object {{$_.ProcessName -like ($n+'*') -and $_.ProcessName -like '*setup*'}})){{\
             Start-Sleep 4;\
             if(-not (Get-Process -Name $n -ErrorAction SilentlyContinue)){{Start-Process -FilePath $exe}};exit}};\
           Start-Sleep 2}}",
        guillemet(&exe.display().to_string()),
        guillemet(&nom)
    );
    // sans fenêtre (CREATE_NO_WINDOW) et détaché (DETACHED_PROCESS) : il survit à la fermeture de l'app
    let _ = std::process::Command::new("powershell")
        .args(["-NoProfile", "-WindowStyle", "Hidden", "-Command", &script])
        .creation_flags(0x0800_0008)
        .spawn();
}

#[cfg(not(windows))]
fn relance_de_secours() {}

pub fn graine_par_defaut() {
    let chemin = noyau::chemins::graine();
    if chemin.exists() {
        return;
    }
    if let Some(dossier) = chemin.parent() {
        let _ = std::fs::create_dir_all(dossier);
    }
    if let Err(e) = std::fs::write(&chemin, GRAINE_ZEST) {
        eprintln!("graine : {e}");
    }
}

pub fn surveiller(app: AppHandle) {
    tauri::async_runtime::spawn(async move {
        loop {
            chercher(&app).await;
            tokio::time::sleep(Duration::from_secs(30 * 60)).await;
        }
    });
}

pub fn verifier(app: AppHandle) {
    tauri::async_runtime::spawn(async move { chercher(&app).await });
}

async fn chercher(app: &AppHandle) {
    if EN_COURS.swap(true, Ordering::SeqCst) {
        return;
    }
    if let Err(e) = installer(app).await {
        eprintln!("mise à jour : {e}");
    }
    EN_COURS.store(false, Ordering::SeqCst);
}

/// Le bouton « Actualiser » : cherche, télécharge, vérifie la signature, installe, puis relance l'app.
/// Rend le texte à afficher quand il n'y a rien à installer.
pub async fn actualiser(app: &AppHandle) -> Result<String, String> {
    if EN_COURS.swap(true, Ordering::SeqCst) {
        return Ok("Une recherche est déjà en cours".into());
    }
    let r = async {
        let courante = app.package_info().version.to_string();
        let Some(maj) = updater(app).map_err(|e| e.to_string())?.check().await.map_err(|e| e.to_string())? else {
            return Ok(format!("À jour, version {courante}"));
        };
        maj.download_and_install(|_, _| {}, || {}).await.map_err(|e| e.to_string())?;
        app.restart()
    }.await;
    EN_COURS.store(false, Ordering::SeqCst);
    r
}

async fn installer(app: &AppHandle) -> Result<(), Box<dyn std::error::Error>> {
    let Some(maj) = updater(app)?.check().await? else {
        return Ok(());
    };
    maj.download_and_install(|_, _| {}, || {}).await?;
    app.restart();
}
