//! L'instantané partagé : une liste blanche de tables et de colonnes (docs/sources/equipe.md). Tout ce qui n'est pas
//! écrit ici ne quitte pas l'ordinateur du propriétaire : ni clés, ni sessions, ni SAV, ni avis, ni notes, ni plan,
//! ni veille, ni identifiants de clients. Les installs partent en comptes, sans client.
use crate::db::{Database, Valeur};
use crate::erreur::{format_err, Res};
use crate::jour;
use crate::p;
use crate::store::Store;
use regex::Regex;
use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};
use std::collections::BTreeMap;
use std::sync::LazyLock;

/// Les seules tables et colonnes publiées, et les seules qu'un invité accepte d'écrire.
pub const BLANCHE: [(&str, &[&str]); 12] = [
    ("business", &["id", "nom", "lettre", "teinte", "config", "ordre"]),
    ("serie", &["business", "metrique", "jour", "heure", "valeur", "maj"]),
    ("fil", &["id", "business", "at", "type", "texte", "lien"]),
    ("compte", &["id", "business", "plateforme", "handle", "actif", "ajoute_le"]),
    ("compte_releve", &["compte", "at", "abonnes", "videos", "likes"]),
    ("video", &["id", "business", "compte", "legende", "titre", "format", "publiee_le", "duree_s", "url", "verdict",
                "plateforme"]),
    ("video_releve", &["video", "at", "vues", "likes", "commentaires", "partages", "enregistrements", "watch_moyen_s",
                       "completion", "abonnes"]),
    ("app", &["id", "nom", "editeur", "icone", "genre", "note", "nb_notes", "version", "business", "suivie"]),
    ("rang", &["app", "pays", "genre", "liste", "at", "position"]),
    ("porte", &["business", "jour", "porte", "vues", "essais", "directs"]),
    ("collecte", &["source", "debut", "fin", "etat", "erreur", "lignes"]),
    ("reglage", &["cle", "valeur"]),
];
/// La table des installs, publiée en comptes : ni client, ni autre réponse que celles-ci. Aucune donnée de santé.
pub const INSTALL: [&str; 13] =
    ["business", "jour", "loin", "paywall", "essai", "direct", "rond", "j1", "j7", "j14", "j30", "valeurs", "etat"];
const DIMENSIONS: [&str; 7] = ["loin", "pays", "zone", "version", "build", "produit", "source"];
/// Les clés de `Config` partagées : des identifiants publics et l'objectif.
const CONFIG: [&str; 6] = ["appStoreId", "pays", "genre", "objectifMensuelEUR", "evenements", "supabaseUrl"];
/// Les lignes du fil partagées : jamais un avis, un message ni un retour, écrits par des utilisateurs.
const FIL: [&str; 5] = ["ESSAI", "ACHAT", "VIDEO", "RANG", "VERSION"];
const PANNE: &str = "Panne, le détail est dans le Cockpit du propriétaire";

/// Un morceau de l'instantané : republié seulement quand son empreinte change.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Part {
    pub cle: String,
    pub empreinte: String,
    pub contenu: Value,
}

#[derive(Debug, Serialize, Deserialize)]
struct Contenu {
    table: String,
    lignes: Vec<Vec<Value>>,
}

/// Une adresse, un jeton, un identifiant d'utilisateur ou un chemin local dans un texte libre.
static SENSIBLE: LazyLock<Regex> = LazyLock::new(|| Regex::new(concat!(
    r"(?i)[a-z0-9._%+-]+@[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}",
    r"|eyJ[A-Za-z0-9_-]{8,}(\.[A-Za-z0-9_-]+)*",
    r"|\b(sk|pk|phx|phc|rk|ghp|sbp|sb_secret|appl|goog|atk)_[A-Za-z0-9_-]{10,}",
    r"|AIza[A-Za-z0-9_-]{20,}",
    r"|\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b",
    r"|\$RCAnonymousID:[A-Za-z0-9]+",
    r"|[A-Z]:\\[^\s)]+",
)).expect("motif valide"));

pub fn nettoie(s: &str) -> String { SENSIBLE.replace_all(s, "[masqué]").into_owned() }

pub fn empreinte(octets: &[u8]) -> String {
    ring::digest::digest(&ring::digest::SHA256, octets).as_ref().iter().map(|o| format!("{o:02x}")).collect()
}

fn lignes(db: &Database, table: &str, sql: &str, params: Vec<Valeur>) -> Res<Vec<Vec<Value>>> {
    let colonnes = colonnes(table).ok_or_else(|| format_err(format!("table non partagée : {table}")))?;
    Ok(db.query(sql, params)?.iter().map(|l| colonnes.iter().map(|c| l.json(c)).collect()).collect())
}

fn colonnes(table: &str) -> Option<&'static [&'static str]> {
    if table == "install" {
        return Some(&INSTALL);
    }
    BLANCHE.iter().find(|(t, _)| *t == table).map(|(_, c)| *c)
}

/// `select` des colonnes de la liste blanche, jamais `*`.
fn choisir(table: &str) -> String { colonnes(table).map(|c| c.join(", ")).unwrap_or_default() }

fn part(parts: &mut Vec<Part>, cle: impl Into<String>, table: &str, lignes: Vec<Vec<Value>>) -> Res<()> {
    if lignes.is_empty() {
        return Ok(());
    }
    let contenu = serde_json::to_value(Contenu { table: table.into(), lignes })?;
    let cle = cle.into();
    parts.push(Part { empreinte: empreinte(&serde_json::to_vec(&contenu)?), cle, contenu });
    Ok(())
}

/// Range les lignes par mois (colonne `colonne`, `yyyy-MM…`), et à part les jours récents : le passé ne bouge plus.
fn par_mois(parts: &mut Vec<Part>, table: &str, colonne: &str, recent: &str, lignes: Vec<Vec<Value>>) -> Res<()> {
    let i = colonnes(table).and_then(|c| c.iter().position(|x| *x == colonne))
        .ok_or_else(|| format_err(format!("colonne {colonne} absente de {table}")))?;
    let mut groupes: BTreeMap<String, Vec<Vec<Value>>> = BTreeMap::new();
    for l in lignes {
        let jour = l[i].as_str().unwrap_or("");
        let groupe = if jour >= recent { "recent".to_string() } else { jour.chars().take(7).collect() };
        groupes.entry(groupe).or_default().push(l);
    }
    for (g, l) in groupes {
        part(parts, format!("{table}:{g}"), table, l)?;
    }
    Ok(())
}

/// L'instantané d'un business, tiré de la base du propriétaire.
pub fn construire(store: &Store, business: &str) -> Res<Vec<Part>> {
    let db = &store.db;
    let auj = jour::aujourdhui();
    let recent = jour::decale(&auj, -8);
    let mut parts = Vec::new();

    let mut b = lignes(db, "business", &format!("select {} from business where id = ?", choisir("business")), p![business])?;
    for l in &mut b {
        let config: Map<String, Value> = serde_json::from_str(l[4].as_str().unwrap_or("{}"))?;
        let gardee: Map<String, Value> = config.into_iter().filter(|(k, _)| CONFIG.contains(&k.as_str())).collect();
        l[4] = Value::String(serde_json::to_string(&gardee)?);
    }
    part(&mut parts, "business", "business", b)?;

    // `maj` change à chaque passage même quand le chiffre ne bouge pas : il part arrondi au jour
    let serie = lignes(db, "serie",
        "select business, metrique, jour, heure, valeur, jour || 'T00:00:00Z' as maj from serie
         where business = ? and jour >= ? order by metrique, jour, heure",
        p![business, jour::decale(&auj, -400)])?;
    par_mois(&mut parts, "serie", "jour", &recent, serie)?;

    let mut fil = lignes(db, "fil",
        &format!("select {} from fil where business = ? and at >= ? and type in ('{}') order by at, id",
                 choisir("fil"), FIL.join("', '")),
        p![business, jour::decale(&auj, -60)])?;
    for l in &mut fil {
        // l'identifiant peut porter celui d'une transaction ou d'un client : remplacé par son empreinte
        l[0] = Value::String(format!("partage:{}", &empreinte(l[0].as_str().unwrap_or("").as_bytes())[..24]));
        l[4] = Value::String(nettoie(l[4].as_str().unwrap_or("")));
        if !matches!(l[3].as_str(), Some("VIDEO" | "RANG")) {
            l[5] = Value::Null;
        }
    }
    part(&mut parts, "fil", "fil", fil)?;

    part(&mut parts, "compte", "compte", lignes(db, "compte",
        &format!("select {} from compte where business = ? order by id", choisir("compte")), p![business])?)?;
    // les comptes gardent un relevé par heure : ils sont peu nombreux et la courbe compte les jours de Paris
    let fins = jour::decale(&auj, -3);
    let comptes = lignes(db, "compte_releve",
        "select r.compte, max(r.at) as at, r.abonnes, r.videos, r.likes from compte_releve r
         join compte c on c.id = r.compte where c.business = ? and r.at >= ?
         group by r.compte, substr(r.at, 1, 13) order by 1, 2",
        p![business, jour::decale(&auj, -120)])?;
    par_mois(&mut parts, "compte_releve", "at", &recent, comptes)?;

    let mut videos = lignes(db, "video",
        &format!("select {} from video where business = ? order by id", choisir("video")), p![business])?;
    for l in &mut videos {
        for i in [3, 4] {
            if let Some(s) = l[i].as_str() {
                l[i] = Value::String(nettoie(s));
            }
        }
    }
    part(&mut parts, "video", "video", videos)?;
    // les vidéos, un relevé par jour (découpé à l'heure de Paris d'hiver), un par heure sur les trois derniers jours
    let releves = lignes(db, "video_releve",
        "select r.video, max(r.at) as at, r.vues, r.likes, r.commentaires, r.partages, r.enregistrements,
                r.watch_moyen_s, r.completion, r.abonnes
         from video_releve r join video v on v.id = r.video where v.business = ? and r.at >= ?
         group by r.video, case when r.at >= ? then substr(r.at, 1, 13) else date(r.at, '+1 hour') end order by 1, 2",
        p![business, jour::decale(&auj, -90), &fins])?;
    par_mois(&mut parts, "video_releve", "at", &recent, releves)?;

    part(&mut parts, "app", "app", lignes(db, "app",
        &format!("select {} from app where business = ? or business is null order by id", choisir("app")),
        p![business])?)?;
    // le dernier passage de chaque jour, et les deux derniers passages en entier
    let rangs = lignes(db, "rang",
        "select app, pays, genre, liste, at, position from rang
         where at >= ? and app in (select id from app where business = ? or business is null)
           and (at in (select max(at) from rang group by date(at, '+1 hour'))
                or at in (select distinct at from rang order by at desc limit 2))
         order by at, app, pays, genre, liste",
        p![jour::decale(&auj, -35), business])?;
    par_mois(&mut parts, "rang", "at", &recent, rangs)?;

    let portes = lignes(db, "porte",
        &format!("select {} from porte where business = ? order by jour, porte", choisir("porte")), p![business])?;
    par_mois(&mut parts, "porte", "jour", &recent, portes)?;

    par_mois_installs(&mut parts, installs(db, business)?)?;

    // le dernier passage de chaque source et son dernier succès, sans le texte des erreurs
    let mut collecte = lignes(db, "collecte",
        "select source, debut, fin, etat, erreur, lignes from collecte c
         where debut = (select max(debut) from collecte x where x.source = c.source)
            or debut = (select max(debut) from collecte x where x.source = c.source and x.etat = 'ok')
         order by source, debut", p![])?;
    for l in &mut collecte {
        l[4] = if l[3].as_str() == Some("erreur") { json!(PANNE) } else { Value::Null };
    }
    part(&mut parts, "collecte", "collecte", collecte)?;

    if let Some(alertes) = store.reglage(crate::alertes::REGLAGE_ETAT)? {
        part(&mut parts, "alertes", "reglage",
             vec![vec![json!(crate::alertes::REGLAGE_ETAT), json!(alertes_sures(&alertes)?)]])?;
    }
    Ok(parts)
}

/// Les alertes sans les messages venus des serveurs (tâches, fonctions), qui peuvent citer une donnée.
fn alertes_sures(brut: &str) -> Res<String> {
    let mut etat: crate::alertes::Etat = serde_json::from_str(brut)?;
    for a in &mut etat.alertes {
        a.message = if a.cle.starts_with("cron.") || a.cle.starts_with("fonction.") {
            "Le détail est dans le Cockpit du propriétaire.".into()
        } else {
            nettoie(&a.message)
        };
        a.titre = nettoie(&a.titre);
    }
    for a in &mut etat.historique {
        a.message = if a.cle.starts_with("cron.") || a.cle.starts_with("fonction.") {
            "Le détail est dans le Cockpit du propriétaire.".into()
        } else {
            nettoie(&a.message)
        };
        a.titre = nettoie(&a.titre);
    }
    etat.reperes = etat.reperes.iter().map(|r| nettoie(r)).collect();
    Ok(serde_json::to_string(&etat)?)
}

/// Les installs en comptes : (profil sans identité, nombre).
fn installs(db: &Database, business: &str) -> Res<Vec<Vec<Value>>> {
    let sql = "
        select i.business, i.jour, i.loin, i.paywall, i.essai, i.direct, i.rond, i.j1, i.j7, i.j14, i.j30, i.valeurs,
               case when i.client is null then null else coalesce(p.etat, '?') end as etat
        from install i left join paiement p on p.business = i.business and p.client = i.client
        where i.business = ?";
    let mut comptes: BTreeMap<String, (Vec<Value>, u64)> = BTreeMap::new();
    for mut l in lignes(db, "install", sql, p![business])? {
        let valeurs: BTreeMap<String, Value> = serde_json::from_str(l[11].as_str().unwrap_or("{}"))?;
        let gardees: BTreeMap<_, _> = valeurs.into_iter().filter(|(k, _)| DIMENSIONS.contains(&k.as_str())).collect();
        l[11] = Value::String(serde_json::to_string(&gardees)?);
        comptes.entry(serde_json::to_string(&l)?).or_insert((l, 0)).1 += 1;
    }
    Ok(comptes.into_values().map(|(mut l, n)| {
        l.push(json!(n));
        l
    }).collect())
}

fn par_mois_installs(parts: &mut Vec<Part>, lignes: Vec<Vec<Value>>) -> Res<()> {
    let recent = jour::decale(&jour::aujourdhui(), -8);
    par_mois(parts, "install", "jour", &recent, lignes)
}

fn valeur(v: &Value) -> Res<Valeur> {
    Ok(match v {
        Value::Null => Valeur::Null,
        Value::Bool(b) => Valeur::from(*b),
        Value::Number(n) => match n.as_i64() {
            Some(i) => Valeur::Int(i),
            None => Valeur::Reel(n.as_f64().unwrap_or(0.0)),
        },
        Value::String(s) => Valeur::Texte(s.clone()),
        _ => return Err(format_err("valeur inattendue dans l'instantané")),
    })
}

/// Remplace toute la base de l'invité par les morceaux reçus. Seules les tables et colonnes de la liste blanche
/// s'écrivent : un morceau ne choisit jamais le SQL.
pub fn appliquer(store: &Store, parts: &[Part]) -> Res<()> {
    store.lot(|| {
        for (table, _) in BLANCHE.iter().filter(|(t, _)| *t != "reglage") {
            store.db.execute(&format!("delete from {table}"), p![])?;
        }
        store.db.execute("delete from install", p![])?;
        store.db.execute("delete from paiement", p![])?;
        store.regler(crate::alertes::REGLAGE_ETAT, None)?;
        let mut convertis = 0u64;
        for part in parts {
            let c: Contenu = serde_json::from_value(part.contenu.clone())?;
            if c.table == "install" {
                for l in &c.lignes {
                    ecrire_installs(store, l, &mut convertis)?;
                }
                continue;
            }
            let (table, cols) = BLANCHE.iter().find(|(t, _)| *t == c.table)
                .ok_or_else(|| format_err(format!("table refusée : {}", c.table)))?;
            let sql = format!("insert or replace into {table} ({}) values ({})",
                              cols.join(", "), vec!["?"; cols.len()].join(", "));
            for l in &c.lignes {
                if l.len() != cols.len() {
                    return Err(format_err(format!("ligne de {table} mal formée")));
                }
                if *table == "reglage" && l[0].as_str() != Some(crate::alertes::REGLAGE_ETAT) {
                    return Err(format_err("réglage refusé"));
                }
                store.db.execute(&sql, l.iter().map(valeur).collect::<Res<Vec<_>>>()?)?;
            }
        }
        Ok(())
    })
}

/// Redonne autant de lignes d'install que le compte dit, avec des clients inventés pour les convertis.
fn ecrire_installs(store: &Store, l: &[Value], convertis: &mut u64) -> Res<()> {
    if l.len() != INSTALL.len() + 1 {
        return Err(format_err("ligne d'install mal formée"));
    }
    let n = l[INSTALL.len()].as_u64().unwrap_or(0).min(1_000_000);
    let etat = l[12].as_str();
    let base = l[..12].iter().map(valeur).collect::<Res<Vec<_>>>()?;
    for _ in 0..n {
        let client = etat.map(|_| {
            *convertis += 1;
            format!("g{convertis}")
        });
        let mut v = base.clone();
        v.push(Valeur::from(&client));
        store.db.execute("insert into install (business, jour, loin, paywall, essai, direct, rond, j1, j7, j14, j30,
            valeurs, client) values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)", v)?;
        if let (Some(c), Some(e)) = (&client, etat.filter(|e| *e != "?")) {
            store.db.execute("insert or replace into paiement (business, client, etat, lu) values (?, ?, ?, ?)",
                             p![l[0].as_str(), c, e, jour::maintenant()])?;
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn proprietaire() -> Store {
        let s = Store::memoire().unwrap();
        let auj = jour::aujourdhui();
        let maintenant = jour::iso(&jour::maintenant());
        let ecrire = |sql: &str, v: Vec<Valeur>| { s.db.execute(sql, v).unwrap(); };
        ecrire("insert into business (id, nom, lettre, teinte, config) values ('z', 'Zest', 'Z', 'lilas', ?)",
               p![r#"{"appStoreId":"1","supabaseUrl":"https://x","ascIssuer":"SECRET_ISSUER","playBucket":"SECRET_SEAU"}"#]);
        ecrire("insert into serie values ('z', 'mrr_eur', ?, -1, 42.5, ?)", p![&auj, &maintenant]);
        for (id, type_, texte) in [("supabase:achat:idclient123", "ACHAT", "Mensuel, 9,99 €, France"),
                                   ("firebase:msg:1", "MSG", "SECRET_MESSAGE"), ("asc:avis:1", "AVIS", "SECRET_AVIS"),
                                   ("tiktok:pub:1", "VIDEO", "Nouvelle vidéo, écris à jean@exemple.fr")] {
            ecrire("insert into fil (id, business, at, type, texte) values (?, 'z', ?, ?, ?)",
                   p![id, &maintenant, type_, texte]);
        }
        for client in [Some("$RCAnonymousID:SECRET_CLIENT"), None, None] {
            ecrire("insert into install values ('z', ?, 3, 1, 1, 0, 1, 0, 0, 0, 0, ?, ?)",
                   p![&auj, client, r#"{"pays":["FR"],"age":["SECRET_AGE"]}"#]);
        }
        ecrire("insert into paiement values ('z', '$RCAnonymousID:SECRET_CLIENT', 'paye', ?)", p![&maintenant]);
        ecrire("insert into collecte values ('asc', ?, ?, 'erreur', 'SECRET_ERREUR', 0)", p![&maintenant, &maintenant]);
        ecrire("insert into reglage values ('sync.email', 'SECRET_EMAIL')", p![]);
        ecrire("insert into avis (id, business, note, texte, auteur, at) values ('a', 'z', 1, 'SECRET_TEXTE', 'SECRET_AUTEUR', ?)",
               p![&maintenant]);
        ecrire("insert into a_traiter (id, business, texte, source, cree_le) values ('m', 'z', 'SECRET_NOTE', 'manuel', ?)",
               p![&maintenant]);
        ecrire("insert into plan (ordre, section, texte) values (0, 's', 'SECRET_PLAN')", p![]);
        s
    }

    #[test]
    fn rien_de_prive_ne_part() {
        let parts = construire(&proprietaire(), "z").unwrap();
        let tout = serde_json::to_string(&parts).unwrap();
        for interdit in ["SECRET", "idclient123", "RCAnonymousID", "jean@exemple.fr"] {
            assert!(!tout.contains(interdit), "{interdit} est parti : {tout}");
        }
        assert!(tout.contains("Mensuel, 9,99"));
    }

    #[test]
    fn l_invite_retrouve_les_memes_chiffres() {
        let proprio = proprietaire();
        let parts = construire(&proprio, "z").unwrap();
        let invite = Store::memoire().unwrap();
        appliquer(&invite, &parts).unwrap();
        appliquer(&invite, &parts).unwrap();
        let un = |s: &Store, sql: &str| s.db.query(sql, p![]).unwrap()[0].entier("n").unwrap();
        for sql in ["select count(*) as n from install", "select count(*) as n from install where essai = 1",
                    "select count(*) as n from install i join paiement p on p.client = i.client where p.etat = 'paye'",
                    "select cast(sum(valeur) * 10 as integer) as n from serie"] {
            assert_eq!(un(&invite, sql), un(&proprio, sql), "{sql}");
        }
        // les mêmes empreintes tant que rien ne bouge : rien n'est republié
        assert_eq!(parts, construire(&proprio, "z").unwrap());
    }

    #[test]
    fn un_morceau_ne_choisit_pas_le_sql() {
        let invite = Store::memoire().unwrap();
        for contenu in [json!({"table": "avis", "lignes": []}),
                        json!({"table": "reglage", "lignes": [["collecte.pause", "0"]]}),
                        json!({"table": "serie", "lignes": [["z"]]})] {
            let p = Part { cle: "x".into(), empreinte: "x".into(), contenu };
            assert!(appliquer(&invite, &[p]).is_err());
        }
    }
}
