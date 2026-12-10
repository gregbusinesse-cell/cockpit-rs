use super::gcloud::GCloud;
use super::http::{Http, Requete};
use crate::business::Business;
use crate::erreur::{Erreur, Res};
use base64::Engine;
use parking_lot::Mutex;
use serde_json::Value;
use std::collections::HashMap;
use std::sync::Arc;

/// Le service des clés dans le trousseau du système (Trousseau macOS, Gestionnaire d'identification Windows,
/// Secret Service sous Linux).
pub const SERVICE: &str = "cockpit";

/// Les clés des sources. Ordre : variable d'environnement du même nom, trousseau du système
/// (service `cockpit`, compte `<business>.<NOM>`), Secret Manager du projet Firebase du business.
/// Une valeur n'est jamais écrite sur le disque, dans la base ni dans un log.
pub struct Secrets {
    gcloud: Arc<GCloud>,
    http: Http,
    cache: Mutex<HashMap<String, String>>,
}

impl Secrets {
    pub fn new(gcloud: Arc<GCloud>, http: Http) -> Secrets { Secrets { gcloud, http, cache: Mutex::new(HashMap::new()) } }

    pub async fn valeur(&self, nom: &str, b: &Business) -> Res<String> {
        let compte = format!("{}.{nom}", b.id);
        if let Some(v) = std::env::var(nom).ok().filter(|v| !v.is_empty()) {
            return Ok(v);
        }
        if let Some(v) = self.cache.lock().get(&compte) {
            return Ok(v.clone());
        }
        if let Some(v) = trousseau::lire(&compte)? {
            self.cache.lock().insert(compte, v.clone());
            return Ok(v);
        }
        let Some(projet) = b.config.firebase_project.as_deref() else {
            return Err(Erreur::NonConfigure(format!("clé {nom} absente du trousseau du système pour {}", b.nom)));
        };
        let v = self.secret_manager(nom, projet).await?;
        self.cache.lock().insert(compte, v.clone());
        Ok(v)
    }

    /// Range une clé dans le trousseau (Réglages).
    pub fn enregistrer(&self, nom: &str, b: &Business, valeur: &str) -> Res<()> {
        let compte = format!("{}.{nom}", b.id);
        trousseau::ecrire(&compte, valeur)?;
        self.cache.lock().insert(compte, valeur.to_string());
        Ok(())
    }

    pub fn effacer(&self, nom: &str, b: &Business) -> Res<()> {
        let compte = format!("{}.{nom}", b.id);
        trousseau::effacer(&compte)?;
        self.cache.lock().remove(&compte);
        Ok(())
    }

    /// Si la clé est dans le trousseau, sans la chercher ailleurs : pour Réglages.
    pub fn dans_trousseau(&self, nom: &str, b: &Business) -> bool {
        matches!(trousseau::lire(&format!("{}.{nom}", b.id)), Ok(Some(_)))
    }

    async fn secret_manager(&self, nom: &str, projet: &str) -> Res<String> {
        let jeton = self.gcloud.jeton().await?;
        let url = format!("https://secretmanager.googleapis.com/v1/projects/{projet}/secrets/{nom}/versions/latest:access");
        let r = Requete::get(url).jeton(&jeton).entete("x-goog-user-project", projet);
        let reponse = match self.http.objet(&r).await {
            Err(Erreur::Http(404 | 403, _)) => {
                return Err(Erreur::NonConfigure(format!("clé {nom} absente du trousseau du système et de Secret Manager ({projet})")))
            }
            x => x?,
        };
        let b64 = reponse.get("payload").and_then(|p| p.get("data")).and_then(Value::as_str);
        let data = b64
            .and_then(|s| base64::engine::general_purpose::STANDARD.decode(s).ok())
            .ok_or_else(|| Erreur::Format(format!("Secret Manager, {nom} sans payload")))?;
        Ok(String::from_utf8_lossy(&data).trim().to_string())
    }
}

/// Mots de passe génériques du trousseau du système.
///
/// Sur Mac (10 déc. 2026, demande d'Adam) : l'app est signée « ad hoc », donc chaque mise à jour est une nouvelle app pour
/// le Trousseau, qui redemandait le mot de passe de session à chaque version. Les clés vivent donc dans un fichier réservé
/// à l'utilisateur (`~/Library/Application Support/Cockpit/cles.json`, droits 600), repris une seule fois du Trousseau :
/// une dernière fenêtre au premier passage, puis plus aucune. Windows et Linux gardent le gestionnaire du système.
pub mod trousseau {
    use crate::erreur::{Erreur, Res};

    #[cfg(not(target_os = "macos"))]
    pub fn lire(compte: &str) -> Res<Option<String>> { systeme::lire(compte) }
    #[cfg(not(target_os = "macos"))]
    pub fn ecrire(compte: &str, valeur: &str) -> Res<()> { systeme::ecrire(compte, valeur) }
    #[cfg(not(target_os = "macos"))]
    pub fn effacer(compte: &str) -> Res<()> { systeme::effacer(compte) }

    #[cfg(target_os = "macos")]
    pub fn lire(compte: &str) -> Res<Option<String>> { fichier::lire(compte) }
    #[cfg(target_os = "macos")]
    pub fn ecrire(compte: &str, valeur: &str) -> Res<()> { fichier::ecrire(compte, valeur) }
    #[cfg(target_os = "macos")]
    pub fn effacer(compte: &str) -> Res<()> { fichier::effacer(compte) }

    #[cfg_attr(target_os = "macos", allow(dead_code))]
    mod systeme {
        use super::super::SERVICE;
        use super::erreur;
        use crate::erreur::Res;

        fn entree(compte: &str) -> Res<keyring::Entry> { keyring::Entry::new(SERVICE, compte).map_err(erreur) }

        pub fn lire(compte: &str) -> Res<Option<String>> {
            match entree(compte)?.get_password() {
                Ok(v) => Ok(Some(v)),
                Err(keyring::Error::NoEntry) => Ok(None),
                Err(e) => Err(erreur(e)),
            }
        }

        pub fn ecrire(compte: &str, valeur: &str) -> Res<()> { entree(compte)?.set_password(valeur).map_err(erreur) }

        pub fn effacer(compte: &str) -> Res<()> {
            match entree(compte)?.delete_credential() {
                Ok(()) | Err(keyring::Error::NoEntry) => Ok(()),
                Err(e) => Err(erreur(e)),
            }
        }
    }

    /// Le fichier des clés du Mac : `valeurs` (compte → clé) et `repris` (comptes déjà cherchés une fois dans le Trousseau,
    /// trouvés ou non, pour ne plus jamais l'interroger, ni faire revenir une clé effacée).
    #[cfg(any(target_os = "macos", test))]
    mod fichier {
        use super::erreur_fichier;
        use crate::erreur::Res;
        use parking_lot::Mutex;
        use serde::{Deserialize, Serialize};
        use std::collections::{BTreeMap, BTreeSet};
        use std::path::{Path, PathBuf};

        #[derive(Default, Serialize, Deserialize)]
        pub(super) struct Cles {
            #[serde(default)]
            pub valeurs: BTreeMap<String, String>,
            #[serde(default)]
            pub repris: BTreeSet<String>,
        }

        static VERROU: Mutex<()> = Mutex::new(());

        fn chemin() -> PathBuf { crate::chemins::donnees().join("cles.json") }

        pub(super) fn charger(p: &Path) -> Res<Cles> {
            match std::fs::read(p) {
                Ok(b) => serde_json::from_slice(&b).map_err(|e| erreur_fichier(&e.to_string())),
                Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(Cles::default()),
                Err(e) => Err(erreur_fichier(&e.to_string())),
            }
        }

        /// Écrit à côté puis renomme (jamais de fichier à moitié écrit), lisible par l'utilisateur seul.
        pub(super) fn garder(p: &Path, c: &Cles) -> Res<()> {
            let dossier = p.parent().ok_or_else(|| erreur_fichier("dossier introuvable"))?;
            std::fs::create_dir_all(dossier).map_err(|e| erreur_fichier(&e.to_string()))?;
            let tmp = p.with_extension("json.tmp");
            let octets = serde_json::to_vec_pretty(c).map_err(|e| erreur_fichier(&e.to_string()))?;
            {
                use std::io::Write;
                let mut o = std::fs::OpenOptions::new();
                o.write(true).create(true).truncate(true);
                #[cfg(unix)]
                {
                    use std::os::unix::fs::OpenOptionsExt;
                    o.mode(0o600);
                }
                let mut f = o.open(&tmp).map_err(|e| erreur_fichier(&e.to_string()))?;
                f.write_all(&octets).map_err(|e| erreur_fichier(&e.to_string()))?;
                f.sync_all().map_err(|e| erreur_fichier(&e.to_string()))?;
            }
            std::fs::rename(&tmp, p).map_err(|e| erreur_fichier(&e.to_string()))
        }

        /// `ancien` : la lecture dans le Trousseau, faite une seule fois par compte.
        pub(super) fn lire_avec(p: &Path, compte: &str, ancien: impl FnOnce(&str) -> Res<Option<String>>) -> Res<Option<String>> {
            let _v = VERROU.lock();
            let mut c = charger(p)?;
            if let Some(v) = c.valeurs.get(compte) {
                return Ok(Some(v.clone()));
            }
            if c.repris.contains(compte) {
                return Ok(None);
            }
            // un Trousseau refusé (« Refuser ») ne bloque rien : le compte sera redemandé au prochain lancement
            let v = ancien(compte)?;
            c.repris.insert(compte.to_string());
            if let Some(v) = &v {
                c.valeurs.insert(compte.to_string(), v.clone());
            }
            garder(p, &c)?;
            Ok(v)
        }

        pub(super) fn ecrire_dans(p: &Path, compte: &str, valeur: &str) -> Res<()> {
            let _v = VERROU.lock();
            let mut c = charger(p)?;
            c.valeurs.insert(compte.to_string(), valeur.to_string());
            c.repris.insert(compte.to_string());
            garder(p, &c)
        }

        pub(super) fn effacer_dans(p: &Path, compte: &str) -> Res<()> {
            let _v = VERROU.lock();
            let mut c = charger(p)?;
            c.valeurs.remove(compte);
            c.repris.insert(compte.to_string());
            garder(p, &c)
        }

        #[cfg(target_os = "macos")]
        pub fn lire(compte: &str) -> Res<Option<String>> { lire_avec(&chemin(), compte, super::systeme::lire) }
        #[cfg(target_os = "macos")]
        pub fn ecrire(compte: &str, valeur: &str) -> Res<()> { ecrire_dans(&chemin(), compte, valeur) }
        #[cfg(target_os = "macos")]
        pub fn effacer(compte: &str) -> Res<()> { effacer_dans(&chemin(), compte) }
        #[cfg(not(target_os = "macos"))]
        #[allow(dead_code)]
        fn _chemin() -> PathBuf { chemin() }
    }

    fn erreur(e: keyring::Error) -> Erreur { Erreur::Commande(format!("trousseau du système : {e}")) }

    #[cfg(any(target_os = "macos", test))]
    fn erreur_fichier(e: &str) -> Erreur { Erreur::Commande(format!("fichier des clés : {e}")) }

    #[cfg(test)]
    mod tests {
        use super::fichier::*;
        use std::cell::Cell;

        #[test]
        fn reprend_le_trousseau_une_seule_fois_puis_ne_le_demande_plus() {
            let d = tempfile_dossier();
            let p = d.join("cles.json");
            let appels = Cell::new(0);
            let ancien = |_: &str| { appels.set(appels.get() + 1); Ok(Some("secret".to_string())) };
            assert_eq!(lire_avec(&p, "zest.CLE", ancien).unwrap().as_deref(), Some("secret"));
            assert_eq!(lire_avec(&p, "zest.CLE", |_: &str| panic!("Trousseau redemandé")).unwrap().as_deref(), Some("secret"));
            assert_eq!(appels.get(), 1);
            // un compte absent du Trousseau n'est cherché qu'une fois
            assert_eq!(lire_avec(&p, "zest.AUTRE", |_: &str| Ok(None)).unwrap(), None);
            assert_eq!(lire_avec(&p, "zest.AUTRE", |_: &str| panic!("Trousseau redemandé")).unwrap(), None);
            // une clé effacée ne revient pas du Trousseau
            effacer_dans(&p, "zest.CLE").unwrap();
            assert_eq!(lire_avec(&p, "zest.CLE", |_: &str| panic!("Trousseau redemandé")).unwrap(), None);
            ecrire_dans(&p, "zest.CLE", "nouveau").unwrap();
            assert_eq!(lire_avec(&p, "zest.CLE", |_: &str| panic!("Trousseau redemandé")).unwrap().as_deref(), Some("nouveau"));
            #[cfg(unix)]
            {
                use std::os::unix::fs::PermissionsExt;
                assert_eq!(std::fs::metadata(&p).unwrap().permissions().mode() & 0o777, 0o600);
            }
            let _ = std::fs::remove_dir_all(&d);
        }

        fn tempfile_dossier() -> std::path::PathBuf {
            let d = std::env::temp_dir().join(format!("cockpit-cles-{}", std::process::id()));
            std::fs::create_dir_all(&d).unwrap();
            d
        }
    }
}
