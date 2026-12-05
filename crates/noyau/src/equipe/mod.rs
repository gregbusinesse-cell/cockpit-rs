//! L'équipe (docs/sources/equipe.md). Le propriétaire publie un instantané après ses collectes (`publier`, avec sa
//! clé service_role) ; un invité se connecte par un code reçu par e-mail et lit cet instantané (`synchroniser`) avec
//! la seule clé publique. Un invité n'a ni clé ni collecte, et sa base est à part de celle du propriétaire.
pub mod partage;

use crate::business::Business;
use crate::collecte::collecteur::Collecteur;
use crate::collecte::http::{decoder, Http, Requete};
use crate::collecte::secrets::trousseau;
use crate::erreur::{format_err, Erreur, Res};
use crate::jour;
use crate::sources::{revenuecat, supabase};
use crate::store::Store;
use parking_lot::Mutex;
use partage::Part;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::BTreeMap;

pub const URL: &str = "https://riudbtyyqehibxomwhnn.supabase.co";
/// La clé publique (rôle anon) du projet, la même que dans l'app mobile : elle ne donne aucun droit sur ces données.
pub const CLE_PUBLIQUE: &str = include_str!("cle_publique.txt");

/// L'entrée du gestionnaire d'identifiants qui garde la session de l'invité ; sa présence fait le mode invité.
const COMPTE_SESSION: &str = "equipe.session";
/// Réglages de la base de l'invité.
pub const REGLAGE_PUBLIE: &str = "equipe.publie";
pub const REGLAGE_LU: &str = "equipe.lu";
pub const REGLAGE_ERREUR: &str = "equipe.erreur";
const REGLAGE_PARTS: &str = "equipe.parts";
/// Côté propriétaire : les empreintes déjà publiées, par business.
const REGLAGE_PUBLIEES: &str = "equipe.publiees";
pub const REFUS: &str = "Cette adresse n'a pas (ou n'a plus) accès à l'équipe.";

/// Le jeton de rafraîchissement seul tient dans une entrée du gestionnaire d'identifiants de Windows.
#[derive(Clone, Serialize, Deserialize)]
pub struct Session {
    pub email: String,
    refresh: String,
}

/// La base de l'invité, à côté de celle du propriétaire qu'elle ne touche jamais.
pub fn base_invite() -> std::path::PathBuf { crate::chemins::donnees().join("invite.sqlite") }

pub fn session() -> Res<Option<Session>> {
    trousseau::lire(COMPTE_SESSION)?.map(|s| serde_json::from_str(&s).map_err(Erreur::from)).transpose()
}

fn garder(s: &Session) -> Res<()> { trousseau::ecrire(COMPTE_SESSION, &serde_json::to_string(s)?) }

/// Oublie la session et vide la base de l'invité.
pub fn quitter(store: &Store) -> Res<()> {
    partage::appliquer(store, &[])?;
    for r in [REGLAGE_PARTS, REGLAGE_PUBLIE, REGLAGE_LU, REGLAGE_ERREUR] {
        store.regler(r, None)?;
    }
    trousseau::effacer(COMPTE_SESSION)
}

fn requete(chemin: &str, corps: &Value) -> Requete {
    Requete::new(format!("{URL}{chemin}"), "POST").entete("apikey", CLE_PUBLIQUE.trim()).json(corps).delai(30)
}

fn email_propre(email: &str) -> Res<String> {
    let e = email.trim().to_lowercase();
    if e.len() > 200 || !e.contains('@') || e.contains(char::is_whitespace) {
        return Err(Erreur::Commande("Adresse e-mail invalide.".into()));
    }
    Ok(e)
}

/// Un message d'erreur de connexion lisible, sans recopier la réponse du serveur.
fn dire(e: Erreur) -> Erreur {
    match e {
        Erreur::Http(429, _) => Erreur::Commande("Trop de demandes : attendre quelques minutes puis réessayer.".into()),
        Erreur::Http(400 | 401 | 403 | 422, _) => {
            Erreur::Commande("Refusé : vérifier l'adresse, et que le code est le dernier reçu et pas expiré.".into())
        }
        e => e,
    }
}

/// Demande l'envoi d'un code à usage unique.
pub async fn demander_code(http: &Http, email: &str) -> Res<()> {
    let corps = json!({"email": email_propre(email)?, "create_user": true});
    http.donnees(&requete("/auth/v1/otp", &corps)).await.map_err(dire)?;
    Ok(())
}

#[derive(Deserialize)]
struct Jetons {
    access_token: String,
    refresh_token: String,
}

/// L'accès en cours, en mémoire seulement : (jeton, expire à).
static ACCES: Mutex<Option<(String, i64)>> = Mutex::new(None);
/// Un seul rafraîchissement à la fois : le jeton de rafraîchissement ne sert qu'une fois.
static VERROU: tokio::sync::Mutex<()> = tokio::sync::Mutex::const_new(());
const DUREE_ACCES: i64 = 50 * 60;

fn retenir(j: &Jetons) {
    *ACCES.lock() = Some((j.access_token.clone(), jour::maintenant().timestamp() + DUREE_ACCES));
}

/// Vérifie le code, vérifie que l'adresse est membre, puis garde la session.
pub async fn verifier_code(http: &Http, email: &str, code: &str) -> Res<()> {
    let email = email_propre(email)?;
    let code: String = code.chars().filter(char::is_ascii_alphanumeric).collect();
    let corps = json!({"type": "email", "email": email, "token": code});
    let data = http.donnees(&requete("/auth/v1/verify", &corps)).await.map_err(dire)?;
    let j: Jetons = decoder(&data)?;
    lire_avec(http, &j.access_token, &json!({"quoi": "manifeste"})).await?;
    retenir(&j);
    garder(&Session { email, refresh: j.refresh_token })
}

async fn acces(http: &Http) -> Res<String> {
    let _un = VERROU.lock().await;
    if let Some((jeton, fin)) = ACCES.lock().clone() {
        if jour::maintenant().timestamp() < fin {
            return Ok(jeton);
        }
    }
    let mut s = session()?.ok_or_else(|| Erreur::NonConfigure("aucune session d'équipe".into()))?;
    let corps = json!({"refresh_token": s.refresh});
    let data = http.donnees(&requete("/auth/v1/token?grant_type=refresh_token", &corps)).await.map_err(|e| match e {
        Erreur::Http(400 | 401 | 403, _) => {
            Erreur::Commande("Session expirée : se déconnecter dans Équipe puis redemander un code.".into())
        }
        e => e,
    })?;
    let j: Jetons = decoder(&data)?;
    s.refresh = j.refresh_token.clone();
    garder(&s)?;
    retenir(&j);
    Ok(j.access_token)
}

async fn lire_avec(http: &Http, jeton: &str, corps: &Value) -> Res<Value> {
    let r = requete("/rest/v1/rpc/cockpit_equipe_lire", corps).jeton(jeton);
    let data = http.donnees(&r).await.map_err(|e| match e {
        Erreur::Http(401 | 403, _) => Erreur::Commande(REFUS.into()),
        e => e,
    })?;
    decoder(&data)
}

#[derive(Deserialize)]
struct Manifeste {
    publie: Option<String>,
    parts: Vec<Entree>,
}

#[derive(Deserialize)]
struct Entree {
    business: String,
    cle: String,
    empreinte: String,
}

#[derive(Deserialize)]
struct Recue {
    business: String,
    cle: String,
    empreinte: String,
    contenu: Value,
}

/// La clé du morceau qui porte les indicateurs RevenueCat de New data : gardé en réglage, pas dans une table.
const INDICATEURS: &str = "indicateurs";
const REGLAGE_INDICATEURS: &str = "equipe.indicateurs";

/// Une lecture de l'invité : le manifeste, puis les seuls morceaux changés. Rend vrai si la base a changé.
/// Un accès retiré vide la base : l'invité désactivé ne garde pas les chiffres à l'écran.
pub async fn synchroniser(http: &Http, store: &Store) -> Res<bool> {
    let r = lire_et_appliquer(http, store).await;
    match &r {
        Ok(_) => store.regler(REGLAGE_ERREUR, None)?,
        Err(e) => {
            if matches!(e, Erreur::Commande(m) if m == REFUS) {
                partage::appliquer(store, &[])?;
                for reglage in [REGLAGE_PARTS, REGLAGE_PUBLIE, REGLAGE_INDICATEURS] {
                    store.regler(reglage, None)?;
                }
            }
            store.regler(REGLAGE_ERREUR, Some(&e.to_string()))?;
        }
    }
    store.a_change();
    r
}

async fn lire_et_appliquer(http: &Http, store: &Store) -> Res<bool> {
    let jeton = acces(http).await?;
    let m: Manifeste = serde_json::from_value(lire_avec(http, &jeton, &json!({"quoi": "manifeste"})).await?)?;
    let mut gardes: BTreeMap<String, Part> = store.reglage(REGLAGE_PARTS)?
        .and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default();
    let nom = |b: &str, c: &str| format!("{b}/{c}");
    let voulus: BTreeMap<String, &str> =
        m.parts.iter().map(|e| (nom(&e.business, &e.cle), e.empreinte.as_str())).collect();
    let avant = gardes.len();
    gardes.retain(|k, _| voulus.contains_key(k));
    let manquants: Vec<&String> = voulus.iter()
        .filter(|(k, e)| gardes.get(*k).is_none_or(|p| p.empreinte != **e)).map(|(k, _)| k).collect();
    let change = !manquants.is_empty() || gardes.len() != avant;
    if !manquants.is_empty() {
        let recus: Vec<Recue> = serde_json::from_value(
            lire_avec(http, &jeton, &json!({"quoi": "parts", "p_cles": manquants})).await?)?;
        for r in recus {
            gardes.insert(nom(&r.business, &r.cle), Part { cle: r.cle, empreinte: r.empreinte, contenu: r.contenu });
        }
    }
    store.lot(|| {
        if change {
            let (indicateurs, tables): (Vec<Part>, Vec<Part>) =
                gardes.values().cloned().partition(|p| p.cle == INDICATEURS);
            // le business d'abord : les autres tables s'y rapportent
            partage::appliquer(store, &tables)?;
            store.regler(REGLAGE_INDICATEURS, indicateurs.first().map(|p| p.contenu.to_string()).as_deref())?;
            store.regler(REGLAGE_PARTS, Some(&serde_json::to_string(&gardes)?))?;
        }
        store.regler(REGLAGE_PUBLIE, m.publie.as_deref())?;
        store.regler(REGLAGE_LU, Some(&jour::iso(&jour::maintenant())))
    })?;
    Ok(change)
}

/// Les indicateurs RevenueCat de New data, tels que le propriétaire les a publiés.
pub fn indicateurs(store: &Store) -> Value {
    store.reglage(REGLAGE_INDICATEURS).ok().flatten().and_then(|s| serde_json::from_str(&s).ok())
        .unwrap_or_else(|| json!({}))
}

/// New data pour un invité.
pub async fn tableau(http: &Http, pays: Option<&str>, plateforme: Option<&str>, jours: i64) -> Res<Value> {
    let jeton = acces(http).await?;
    let auj = jour::aujourdhui();
    lire_avec(http, &jeton, &json!({"quoi": "tableau", "p_pays": pays, "p_plateforme": plateforme,
                                   "p_depuis": jour::decale(&auj, 1 - jours.clamp(1, 365)), "p_jusqua": auj})).await
}

/// « En direct » pour un invité.
pub async fn direct(http: &Http) -> Res<Value> {
    let jeton = acces(http).await?;
    lire_avec(http, &jeton, &json!({"quoi": "direct"})).await
}

/// Les indicateurs RevenueCat se calculent sur des mois : relus au plus tous les quarts d'heure, même si la publication
/// tourne chaque minute (leurs courbes sont limitées en débit).
static INDICATEURS_LUS: Mutex<BTreeMap<String, (i64, Value)>> = Mutex::new(BTreeMap::new());
const GARDE_INDICATEURS: i64 = 15 * 60;

async fn indicateurs_gardes(b: &Business, ctx: &crate::collecte::Contexte) -> Res<Value> {
    let maintenant = jour::maintenant().timestamp();
    if let Some((quand, v)) = INDICATEURS_LUS.lock().get(&b.id).cloned() {
        if maintenant - quand < GARDE_INDICATEURS {
            return Ok(v);
        }
    }
    let v = revenuecat::indicateurs(b, ctx).await?;
    INDICATEURS_LUS.lock().insert(b.id.clone(), (maintenant, v.clone()));
    Ok(v)
}

/// Côté propriétaire : publie ce qui a changé depuis la dernière fois, pour chaque business relié à ce projet
/// Supabase et dont la clé est là. Rend le nombre de morceaux envoyés.
pub async fn publier(collecteur: &Collecteur) -> Res<usize> {
    let ctx = collecteur.contexte()?;
    let store = &ctx.store;
    let mut envoyes = 0;
    for b in ctx.businesses.iter().filter(|b| b.config.supabase_url.as_deref().is_some_and(est_le_projet)) {
        // la clé du coffre seulement : jamais un Secret Manager ni gcloud pour publier
        if !ctx.secrets.dans_trousseau(supabase::NOM_CLE, b) {
            continue;
        }
        let cle = ctx.secrets.valeur(supabase::NOM_CLE, b).await?;
        let mut parts = partage::construire(store, &b.id)?;
        match indicateurs_gardes(b, &ctx).await {
            Ok(v) => parts.push(Part { cle: INDICATEURS.into(), empreinte: partage::empreinte(v.to_string().as_bytes()), contenu: v }),
            Err(Erreur::NonConfigure(_)) => {}
            Err(e) => eprintln!("équipe, RevenueCat : {e}"),
        }
        envoyes += envoyer(&ctx.http, store, b, &cle, parts).await?;
    }
    Ok(envoyes)
}

fn est_le_projet(url: &str) -> bool { url.trim_end_matches('/') == URL }

async fn envoyer(http: &Http, store: &Store, b: &Business, cle: &str, parts: Vec<Part>) -> Res<usize> {
    let reglage = format!("{REGLAGE_PUBLIEES}.{}", b.id);
    let connues: BTreeMap<String, String> = store.reglage(&reglage)?
        .and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default();
    let toutes: Vec<&str> = parts.iter().map(|p| p.cle.as_str()).collect();
    let changees: Vec<&Part> = parts.iter().filter(|p| connues.get(&p.cle) != Some(&p.empreinte)).collect();
    if changees.is_empty() && connues.len() == parts.len() {
        return Ok(0);
    }
    let corps = json!({"p_business": b.id, "p_parts": changees, "p_cles": toutes});
    let r = supabase::requete(b, cle, &corps)?;
    let r = Requete { url: format!("{URL}/rest/v1/rpc/cockpit_equipe_publier"), ..r }.delai(60);
    let gardees: BTreeMap<String, String> = decoder(&http.donnees(&r).await?)?;
    if parts.iter().any(|p| !gardees.contains_key(&p.cle)) {
        // le serveur a perdu des morceaux : tout repartira au prochain tour
        store.regler(&reglage, None)?;
        return Err(format_err("instantané incomplet côté serveur, il sera renvoyé en entier"));
    }
    store.regler(&reglage, Some(&serde_json::to_string(&gardees)?))?;
    Ok(changees.len())
}

#[cfg(test)]
mod tests {
    use super::*;
    use base64::Engine;

    #[test]
    fn la_cle_embarquee_est_la_publique() {
        let milieu = CLE_PUBLIQUE.trim().split('.').nth(1).expect("un jeton");
        let clair = base64::engine::general_purpose::URL_SAFE_NO_PAD.decode(milieu).unwrap();
        let v: Value = serde_json::from_slice(&clair).unwrap();
        assert_eq!(v["role"], "anon");
    }

    #[test]
    fn adresses() {
        assert_eq!(email_propre(" A@B.fr ").unwrap(), "a@b.fr");
        assert!(email_propre("pas une adresse").is_err());
    }
}
