//! L'équipe (docs/sources/equipe.md). Le propriétaire publie un instantané après ses collectes (`publier`, avec sa
//! clé service_role) ; un invité le lit (`synchroniser`) avec la clé publique, plus soit le jeton de son installeur
//! privé, soit une session ouverte par un code reçu par e-mail. Un invité n'a ni clé ni collecte, et sa base est à
//! part de celle du propriétaire.
pub mod complet;
pub mod partage;

use crate::business::{Business, Graine};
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
/// L'accès intégré : l'entrée du gestionnaire d'identifiants, et le jeton que seul l'installeur privé embarque
/// (outils/construire_invite.ps1). Le garder dans le gestionnaire le fait survivre aux mises à jour publiques.
const COMPTE_JETON: &str = "equipe.jeton";
const JETON_EMBARQUE: Option<&str> = option_env!("COCKPIT_JETON_INVITE");
/// Réglages de la base de l'invité.
pub const REGLAGE_PUBLIE: &str = "equipe.publie";
pub const REGLAGE_LU: &str = "equipe.lu";
pub const REGLAGE_ERREUR: &str = "equipe.erreur";
/// Le niveau d'accès donné par le serveur : `lecture` (défaut) ou `complet` (tous les écrans, docs/sources/equipe.md).
pub const REGLAGE_NIVEAU: &str = "equipe.niveau";
const REGLAGE_PARTS: &str = "equipe.parts";
/// Côté propriétaire : les empreintes déjà publiées, par business.
const REGLAGE_PUBLIEES: &str = "equipe.publiees";
pub const REFUS: &str = "Cette adresse ou cet installeur n'a pas (ou n'a plus) accès à l'équipe.";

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

/// La clé qui publie est dans le coffre pour un business de la graine : ce PC est celui du propriétaire, un jeton
/// d'invité n'y est ni rangé ni suivi.
fn pc_du_proprietaire() -> Res<bool> {
    let graine: Graine = match std::fs::read(crate::chemins::graine()) {
        Ok(d) => serde_json::from_slice(&d)?,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Graine::default(),
        Err(e) => return Err(e.into()),
    };
    for b in graine.businesses {
        if trousseau::lire(&format!("{}.{}", b.id, supabase::NOM_CLE))?.is_some() {
            return Ok(true);
        }
    }
    Ok(false)
}

/// Le jeton de l'accès intégré, s'il y en a un et que ce PC n'est pas celui du propriétaire.
pub fn jeton() -> Res<Option<String>> {
    if pc_du_proprietaire()? {
        return Ok(None);
    }
    trousseau::lire(COMPTE_JETON)
}

/// Au lancement : l'installeur privé range son jeton (un installeur plus récent remplace l'ancien). Rend vrai si
/// l'app s'ouvre en invité, par ce jeton ou par une session e-mail.
pub fn ouvrir_l_acces() -> Res<bool> {
    if let Some(embarque) = JETON_EMBARQUE.map(str::trim).filter(|j| !j.is_empty()) {
        if !pc_du_proprietaire()? && trousseau::lire(COMPTE_JETON)?.as_deref() != Some(embarque) {
            trousseau::ecrire(COMPTE_JETON, embarque)?;
        }
    }
    Ok(jeton()?.is_some() || session()?.is_some())
}

fn garder(s: &Session) -> Res<()> { trousseau::ecrire(COMPTE_SESSION, &serde_json::to_string(s)?) }

/// Oublie la session et vide la base de l'invité.
pub fn quitter(store: &Store) -> Res<()> {
    partage::appliquer(store, &[])?;
    for r in [REGLAGE_PARTS, REGLAGE_PUBLIE, REGLAGE_LU, REGLAGE_ERREUR, crate::sources::argent::REGLAGE] {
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
    lire_avec(http, &Porte::Compte(j.access_token.clone()), &json!({"quoi": "manifeste"})).await?;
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

/// Par où un invité lit : le jeton de son installeur, ou l'accès de sa session e-mail.
enum Porte {
    Jeton(String),
    Compte(String),
}

async fn porte(http: &Http) -> Res<Porte> {
    match jeton()? {
        Some(j) => Ok(Porte::Jeton(j)),
        None => Ok(Porte::Compte(acces(http).await?)),
    }
}

fn lecture(porte: &Porte, corps: &Value) -> Requete {
    match porte {
        Porte::Jeton(j) => {
            let mut corps = corps.clone();
            corps["p_jeton"] = json!(j);
            requete("/rest/v1/rpc/cockpit_equipe_lire_jeton", &corps).jeton(CLE_PUBLIQUE.trim())
        }
        Porte::Compte(acces) => requete("/rest/v1/rpc/cockpit_equipe_lire", corps).jeton(acces),
    }
}

async fn lire_avec(http: &Http, porte: &Porte, corps: &Value) -> Res<Value> {
    let r = lecture(porte, corps);
    let data = http.donnees(&r).await.map_err(|e| match e {
        Erreur::Http(401 | 403, _) => Erreur::Commande(REFUS.into()),
        e => e,
    })?;
    decoder(&data)
}

#[derive(Deserialize)]
struct Manifeste {
    #[serde(default)]
    niveau: Option<String>,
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
                complet::appliquer(store, &[], false)?;
                for reglage in [REGLAGE_PARTS, REGLAGE_PUBLIE, REGLAGE_INDICATEURS, REGLAGE_NIVEAU] {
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
    let porte = porte(http).await?;
    let m: Manifeste = serde_json::from_value(lire_avec(http, &porte, &json!({"quoi": "manifeste"})).await?)?;
    // un membre `complet` (par e-mail seulement) reçoit aussi les morceaux `complet:` et les chiffres en direct
    let est_complet = matches!(porte, Porte::Compte(_)) && m.niveau.as_deref() == Some("complet");
    let niveau_change = store.reglage(REGLAGE_NIVEAU)?.as_deref() != m.niveau.as_deref();
    let mut gardes: BTreeMap<String, Part> = store.reglage(REGLAGE_PARTS)?
        .and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default();
    let nom = |b: &str, c: &str| format!("{b}/{c}");
    let voulus: BTreeMap<String, &str> =
        m.parts.iter().map(|e| (nom(&e.business, &e.cle), e.empreinte.as_str())).collect();
    let avant = gardes.len();
    gardes.retain(|k, _| voulus.contains_key(k));
    let manquants: Vec<&String> = voulus.iter()
        .filter(|(k, e)| gardes.get(*k).is_none_or(|p| p.empreinte != **e)).map(|(k, _)| k).collect();
    let change = !manquants.is_empty() || gardes.len() != avant || niveau_change;
    if !manquants.is_empty() {
        let recus: Vec<Recue> = serde_json::from_value(
            lire_avec(http, &porte, &json!({"quoi": "parts", "p_cles": manquants})).await?)?;
        for r in recus {
            gardes.insert(nom(&r.business, &r.cle), Part { cle: r.cle, empreinte: r.empreinte, contenu: r.contenu });
        }
    }
    // les chiffres du jour lus en direct ne passent que par la porte du jeton ; ils s'écrivent après les morceaux, qui
    // remplacent les séries, et ne dépendent pas de l'ordinateur du propriétaire
    let auj = jour::aujourdhui();
    let direct: Option<supabase::Direct> = match &porte {
        Porte::Compte(_) if !est_complet => None,
        _ => {
            let corps = json!({"quoi": "live", "p_depuis": jour::decale(&auj, -40)});
            Some(serde_json::from_value(lire_avec(http, &porte, &corps).await?)?)
        }
    };
    let argent: Option<Value> = match &porte {
        Porte::Compte(_) if !est_complet => None,
        _ => Some(lire_avec(http, &porte, &json!({"quoi": "argent"})).await?),
    };
    store.lot(|| {
        if change {
            let (indicateurs, tables): (Vec<Part>, Vec<Part>) =
                gardes.values().cloned().partition(|p| p.cle == INDICATEURS);
            let (completes, tables): (Vec<Part>, Vec<Part>) = tables.into_iter().partition(|p| complet::est_complet(&p.cle));
            // le business d'abord : les autres tables s'y rapportent ; la part complète vient après le fil de base
            partage::appliquer(store, &tables)?;
            complet::appliquer(store, &completes, est_complet)?;
            store.regler(REGLAGE_INDICATEURS, indicateurs.first().map(|p| p.contenu.to_string()).as_deref())?;
            store.regler(REGLAGE_PARTS, Some(&serde_json::to_string(&gardes)?))?;
        }
        if let Some(direct) = &direct {
            for b in store.businesses()?.iter().filter(|b| b.config.supabase_url.as_deref().is_some_and(est_le_projet)) {
                supabase::ecrire_direct(store, &b.id, direct, &auj)?;
            }
        }
        if let Some(a) = argent.as_ref().filter(|a| a.is_object()) {
            store.regler(crate::sources::argent::REGLAGE, Some(&a.to_string()))?;
        }
        store.regler(REGLAGE_PUBLIE, m.publie.as_deref())?;
        store.regler(REGLAGE_NIVEAU, m.niveau.as_deref())?;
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
    let porte = porte(http).await?;
    let auj = jour::aujourdhui();
    lire_avec(http, &porte, &json!({"quoi": "tableau", "p_pays": pays, "p_plateforme": plateforme,
                                   "p_depuis": jour::decale(&auj, 1 - jours.clamp(1, 365)), "p_jusqua": auj})).await
}

/// « Suivi » pour un invité.
pub async fn suivi(http: &Http) -> Res<Value> {
    let porte = porte(http).await?;
    lire_avec(http, &porte, &json!({"quoi": "suivi"})).await
}

/// « Liens » pour un invité : une porte à part (cockpit_equipe_liens), membre ou jeton.
pub async fn liens(http: &Http) -> Res<Value> {
    let (corps, cle) = match porte(http).await? {
        Porte::Jeton(j) => (json!({"p_jeton": j}), CLE_PUBLIQUE.trim().to_string()),
        Porte::Compte(acces) => (json!({}), acces),
    };
    let r = requete("/rest/v1/rpc/cockpit_equipe_liens", &corps).jeton(&cle);
    let data = http.donnees(&r).await.map_err(|e| match e {
        Erreur::Http(401 | 403, _) => Erreur::Commande(REFUS.into()),
        e => e,
    })?;
    decoder(&data)
}

/// « Segments » pour un invité.
pub async fn segments(http: &Http) -> Res<Value> {
    let porte = porte(http).await?;
    lire_avec(http, &porte, &json!({"quoi": "segments"})).await
}

pub async fn direct(http: &Http) -> Res<Value> {
    let porte = porte(http).await?;
    lire_avec(http, &porte, &json!({"quoi": "direct"})).await
}

/// Les indicateurs RevenueCat se calculent sur des mois : relus au plus tous les quarts d'heure, même si la publication
/// tourne chaque minute (leurs courbes sont limitées en débit).
static INDICATEURS_LUS: Mutex<BTreeMap<String, (i64, Value)>> = Mutex::new(BTreeMap::new());
const GARDE_INDICATEURS: i64 = 15 * 60;

async fn indicateurs_gardes(b: &Business, ctx: &crate::collecte::source::Contexte) -> Res<Value> {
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
        // Vision et In-app ne se lisent qu'avec la clé : gardés pour les membres `complet`, au plus toutes les 30 min
        if let Err(e) = garder_vision_inapp(b, &cle, &ctx).await {
            eprintln!("équipe, Vision et In-app : {e}");
        }
        parts.extend(complet::construire(store, &b.id)?);
        match indicateurs_gardes(b, &ctx).await {
            Ok(v) => parts.push(Part { cle: INDICATEURS.into(), empreinte: partage::empreinte(v.to_string().as_bytes()), contenu: v }),
            Err(Erreur::NonConfigure(_)) => {}
            Err(e) => eprintln!("équipe, RevenueCat : {e}"),
        }
        envoyes += envoyer(&ctx.http, store, b, &cle, parts).await?;
    }
    Ok(envoyes)
}

/// Vision (table `cockpit_vision`), In-app (`cockpit_stats_inapp`) et Onboarding (`cockpit_stats_onboarding`) tels que le
/// propriétaire les voit, rangés en réglages pour la part complète. Une fois toutes les 30 minutes au plus.
async fn garder_vision_inapp(b: &Business, cle: &str, ctx: &crate::collecte::source::Contexte) -> Res<()> {
    let store = &ctx.store;
    let quand = format!("{}quand.{}", complet::REGLAGE_VISION, b.id);
    let maintenant = jour::maintenant();
    if let Some(d) = store.reglage(&quand)?.and_then(|s| chrono::DateTime::parse_from_rfc3339(&s).ok()) {
        if maintenant.signed_duration_since(d) < chrono::Duration::minutes(30) {
            return Ok(());
        }
    }
    store.regler(&quand, Some(&maintenant.to_rfc3339()))?;
    let url = b.config.supabase_url.as_deref().unwrap_or_default().trim_end_matches('/');
    let r = Requete::get(format!("{url}/rest/v1/cockpit_vision?select=date,contenu,maj&order=date.desc&limit=30"))
        .jeton(cle).entete("apikey", cle).delai(30);
    let vision = match ctx.http.json::<Vec<Value>>(&r).await {
        Ok(l) if l.is_empty() => json!({"etat": "vide"}),
        Ok(l) => json!({"etat": "ok", "rapports": l}),
        Err(Erreur::Http(code, m)) if code == 404 || m.contains("PGRST205") || m.contains("42P01") => json!({"etat": "absent"}),
        Err(e) => return Err(e),
    };
    store.regler(&format!("{}{}", complet::REGLAGE_VISION, b.id), Some(&vision.to_string()))?;
    let inapp = supabase::inapp(b, ctx).await?;
    store.regler(&format!("{}{}", complet::REGLAGE_INAPP, b.id), Some(&inapp.to_string()))?;
    // l'onglet Onboarding : son absence (SQL v32 pas encore posé) ne bloque pas Vision ni In-app
    match supabase::onboarding(b, ctx).await {
        Ok(v) => store.regler(&format!("{}{}", complet::REGLAGE_ONBOARDING, b.id), Some(&v.to_string())),
        Err(e) => { eprintln!("équipe, Onboarding : {e}"); Ok(()) }
    }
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
    fn chaque_porte_a_sa_fonction() {
        let corps = json!({"quoi": "manifeste"});
        let par_jeton = lecture(&Porte::Jeton("essai".into()), &corps);
        assert!(par_jeton.url.ends_with("/rpc/cockpit_equipe_lire_jeton"));
        let par_compte = lecture(&Porte::Compte("essai".into()), &corps);
        assert!(par_compte.url.ends_with("/rpc/cockpit_equipe_lire"));
    }

    #[test]
    fn adresses() {
        assert_eq!(email_propre(" A@B.fr ").unwrap(), "a@b.fr");
        assert!(email_propre("pas une adresse").is_err());
    }
}
