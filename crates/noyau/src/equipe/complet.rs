//! La part « complet » de l'instantané (docs/sources/equipe.md § Accès complet) : ce que seul un membre de niveau
//! `complet` reçoit en plus (Adam, 10 déc. 2026). SAV, avis, À traiter, plan, veille, analyses de vidéos, le fil entier
//! et les écrans calculés par le propriétaire (Tableau de bord, Vision, In-app). Jamais une clé, un jeton, un cookie ni
//! une session : seules les tables et les réglages nommés ici partent.
//!
//! Les clés de ces morceaux commencent par [`PREFIXE`] : le serveur ne les rend qu'à un membre `complet`
//! (`outils/supabase/cockpit_equipe_complet.sql`), ni à un membre `lecture` ni à l'installeur à jeton.
use super::partage::{empreinte, Part};
use crate::db::Valeur;
use crate::erreur::{format_err, Res};
use crate::p;
use crate::store::Store;
use serde::{Deserialize, Serialize};
use serde_json::Value;

pub const PREFIXE: &str = "complet:";

/// Les tables recopiées en entier pour un membre `complet`.
pub const TABLES: [&str; 16] = [
    "a_traiter", "plan", "avis", "sav_compte", "sav_fil", "sav_message", "sav_retour", "video_analyse",
    "veille_analyse", "veille_compte", "veille_cout", "veille_demande", "veille_mot", "veille_releve", "veille_retenue",
    "veille_video",
];
/// Les réglages partagés : des résultats déjà calculés par le propriétaire, aucun secret.
pub const REGLAGES: [&str; 4] = ["data.blocs.", REGLAGE_VISION, REGLAGE_INAPP, REGLAGE_ONBOARDING];
/// Vision et In-app lus par le propriétaire avec sa clé, gardés pour l'invité.
pub const REGLAGE_VISION: &str = "equipe.vision.";
pub const REGLAGE_INAPP: &str = "equipe.inapp.";
/// L'onglet Onboarding (l'espace d'Adam), lu par le propriétaire avec sa clé, gardé pour l'invité.
pub const REGLAGE_ONBOARDING: &str = "equipe.onboarding.";
/// Les types du fil que l'instantané de base ne contient pas (messages, avis, retours…).
const FIL_DE_BASE: [&str; 5] = ["ESSAI", "ACHAT", "VIDEO", "RANG", "VERSION"];
const LIGNES_PAR_PART: usize = 5000;

#[derive(Debug, Serialize, Deserialize)]
struct Contenu {
    table: String,
    colonnes: Vec<String>,
    lignes: Vec<Vec<Value>>,
}

pub fn est_complet(cle: &str) -> bool { cle.starts_with(PREFIXE) }

fn colonnes_de(store: &Store, table: &str) -> Res<Vec<String>> {
    Ok(store.db.query(&format!("pragma table_info({table})"), p![])?.iter().filter_map(|l| l.texte("name")).collect())
}

fn ajouter(parts: &mut Vec<Part>, cle: &str, table: &str, colonnes: Vec<String>, lignes: Vec<Vec<Value>>) -> Res<()> {
    for (i, morceau) in lignes.chunks(LIGNES_PAR_PART).enumerate() {
        let contenu = serde_json::to_value(Contenu { table: table.into(), colonnes: colonnes.clone(), lignes: morceau.to_vec() })?;
        let cle = if i == 0 { format!("{PREFIXE}{cle}") } else { format!("{PREFIXE}{cle}:{i}") };
        parts.push(Part { empreinte: empreinte(&serde_json::to_vec(&contenu)?), cle, contenu });
    }
    Ok(())
}

/// Côté propriétaire : les morceaux `complet:` d'un business.
pub fn construire(store: &Store, business: &str) -> Res<Vec<Part>> {
    let mut parts = Vec::new();
    for table in TABLES {
        let colonnes = colonnes_de(store, table)?;
        if colonnes.is_empty() {
            continue;
        }
        let (filtre, params) = if colonnes.iter().any(|c| c == "business") {
            ("where business = ? or business is null", p![business])
        } else {
            ("", p![])
        };
        let lignes: Vec<Vec<Value>> = store.db.query(&format!("select * from {table} {filtre} order by rowid"), params)?
            .iter().map(|l| colonnes.iter().map(|c| l.json(c)).collect()).collect();
        ajouter(&mut parts, table, table, colonnes, lignes)?;
    }
    let fil = ["id", "business", "at", "type", "texte", "lien"].map(String::from).to_vec();
    let lignes: Vec<Vec<Value>> = store.db.query(
        &format!("select id, business, at, type, texte, lien from fil where business = ? and type not in ('{}') order by at, id",
                 FIL_DE_BASE.join("', '")), p![business])?
        .iter().map(|l| fil.iter().map(|c| l.json(c)).collect()).collect();
    ajouter(&mut parts, "fil", "fil", fil, lignes)?;
    let mut reglages = Vec::new();
    for prefixe in REGLAGES {
        let cle = format!("{prefixe}{business}");
        if let Some(v) = store.reglage(&cle)? {
            reglages.push(vec![Value::String(cle), Value::String(v)]);
        }
    }
    ajouter(&mut parts, "reglages", "reglage", vec!["cle".into(), "valeur".into()], reglages)?;
    Ok(parts)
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
        _ => return Err(format_err("valeur inattendue dans la part complète")),
    })
}

/// Côté invité, après les morceaux de base : vide les tables complètes, puis écrit les morceaux reçus. Rien ne
/// s'écrit si l'invité n'est pas `complet`. Les noms de tables et de colonnes viennent de cette liste et de la base
/// de l'invité, jamais du morceau.
pub fn appliquer(store: &Store, parts: &[Part], complet: bool) -> Res<()> {
    for table in TABLES {
        if !colonnes_de(store, table)?.is_empty() {
            store.db.execute(&format!("delete from {table}"), p![])?;
        }
    }
    for prefixe in REGLAGES {
        store.db.execute("delete from reglage where substr(cle, 1, length(?)) = ?", p![prefixe, prefixe])?;
    }
    if !complet {
        return Ok(());
    }
    for part in parts.iter().filter(|p| est_complet(&p.cle)) {
        let c: Contenu = serde_json::from_value(part.contenu.clone())?;
        let table = TABLES.iter().chain(["fil", "reglage"].iter()).find(|t| **t == c.table)
            .ok_or_else(|| format_err(format!("table refusée : {}", c.table)))?;
        let connues = colonnes_de(store, table)?;
        let gardees: Vec<usize> = (0..c.colonnes.len()).filter(|i| connues.contains(&c.colonnes[*i])).collect();
        if gardees.is_empty() {
            continue;
        }
        let noms: Vec<&str> = gardees.iter().map(|i| c.colonnes[*i].as_str()).collect();
        let sql = format!("insert or replace into {table} ({}) values ({})", noms.join(", "), vec!["?"; noms.len()].join(", "));
        for l in &c.lignes {
            if l.len() != c.colonnes.len() {
                return Err(format_err(format!("ligne de {table} mal formée")));
            }
            if *table == "reglage" && !REGLAGES.iter().any(|r| l[0].as_str().is_some_and(|k| k.starts_with(r))) {
                return Err(format_err("réglage refusé"));
            }
            store.db.execute(&sql, gardees.iter().map(|i| valeur(&l[*i])).collect::<Res<Vec<_>>>()?)?;
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::equipe::partage;
    use crate::jour;

    fn proprietaire() -> Store {
        let s = Store::memoire().unwrap();
        let m = jour::iso(&jour::maintenant());
        let ecrire = |sql: &str, v: Vec<Valeur>| { s.db.execute(sql, v).unwrap(); };
        ecrire("insert into business (id, nom, lettre, teinte, config) values ('z', 'Zest', 'Z', 'lilas', '{}')", p![]);
        ecrire("insert into avis (id, business, note, texte, auteur, at) values ('a', 'z', 1, 'TEXTE_AVIS', 'AUTEUR', ?)", p![&m]);
        ecrire("insert into a_traiter (id, business, texte, source, cree_le) values ('t', 'z', 'NOTE', 'manuel', ?)", p![&m]);
        ecrire("insert into plan (ordre, section, texte) values (0, 's', 'PLAN')", p![]);
        ecrire("insert into fil (id, business, at, type, texte) values ('firebase:msg:1', 'z', ?, 'MSG', 'MESSAGE')", p![&m]);
        ecrire("insert into fil (id, business, at, type, texte) values ('supabase:achat:1', 'z', ?, 'ACHAT', 'Mensuel')", p![&m]);
        ecrire("insert into reglage values ('data.blocs.z', '{\"ok\":1}')", p![]);
        ecrire("insert into reglage values ('sync.email', 'SECRET_EMAIL')", p![]);
        ecrire("insert into reglage values ('cle.supabase', 'SECRET_CLE')", p![]);
        s
    }

    fn compte(s: &Store, sql: &str) -> i64 { s.db.query(sql, p![]).unwrap()[0].entier("n").unwrap() }

    #[test]
    fn toutes_les_cles_sont_prefixees_et_aucun_secret_ne_part() {
        let parts = construire(&proprietaire(), "z").unwrap();
        assert!(parts.iter().all(|p| est_complet(&p.cle)));
        let tout = serde_json::to_string(&parts).unwrap();
        assert!(!tout.contains("SECRET"), "{tout}");
        for attendu in ["TEXTE_AVIS", "NOTE", "PLAN", "MESSAGE", "data.blocs.z"] {
            assert!(tout.contains(attendu), "{attendu} manque");
        }
        // l'achat est déjà dans le fil de base : pas en double
        assert!(!tout.contains("supabase:achat:1"));
    }

    #[test]
    fn un_invite_complet_retrouve_tout() {
        let proprio = proprietaire();
        let base = partage::construire(&proprio, "z").unwrap();
        let mut parts = base.clone();
        parts.extend(construire(&proprio, "z").unwrap());
        let invite = Store::memoire().unwrap();
        for _ in 0..2 {
            partage::appliquer(&invite, &base).unwrap();
            appliquer(&invite, &parts, true).unwrap();
        }
        assert_eq!(compte(&invite, "select count(*) as n from avis"), 1);
        assert_eq!(compte(&invite, "select count(*) as n from a_traiter"), 1);
        assert_eq!(compte(&invite, "select count(*) as n from plan"), 1);
        assert_eq!(compte(&invite, "select count(*) as n from fil"), 2);
        assert_eq!(invite.reglage("data.blocs.z").unwrap().as_deref(), Some("{\"ok\":1}"));
    }

    #[test]
    fn un_invite_lecture_ne_garde_rien_de_complet() {
        let proprio = proprietaire();
        let base = partage::construire(&proprio, "z").unwrap();
        let mut parts = base.clone();
        parts.extend(construire(&proprio, "z").unwrap());
        let invite = Store::memoire().unwrap();
        partage::appliquer(&invite, &base).unwrap();
        appliquer(&invite, &parts, true).unwrap();
        // le niveau redescend : tout ce qui était complet disparaît
        appliquer(&invite, &parts, false).unwrap();
        for t in ["avis", "a_traiter", "plan"] {
            assert_eq!(compte(&invite, &format!("select count(*) as n from {t}")), 0, "{t}");
        }
        assert_eq!(compte(&invite, "select count(*) as n from fil where type = 'MSG'"), 1, "le fil de base n'est pas vidé ici");
        assert!(invite.reglage("data.blocs.z").unwrap().is_none());
    }

    #[test]
    fn un_morceau_ne_choisit_ni_table_ni_reglage() {
        let invite = Store::memoire().unwrap();
        let mauvais = |table: &str, colonnes: &[&str], ligne: Vec<Value>| Part {
            cle: format!("{PREFIXE}x"), empreinte: "e".into(),
            contenu: serde_json::to_value(Contenu { table: table.into(), colonnes: colonnes.iter().map(|c| c.to_string()).collect(), lignes: vec![ligne] }).unwrap(),
        };
        assert!(appliquer(&invite, &[mauvais("serie", &["business"], vec![Value::from("z")])], true).is_err());
        assert!(appliquer(&invite, &[mauvais("reglage", &["cle", "valeur"], vec![Value::from("cle.supabase"), Value::from("x")])], true).is_err());
        // une colonne inconnue de l'invité est ignorée, jamais écrite dans le SQL
        appliquer(&invite, &[mauvais("plan", &["ordre", "section", "texte", "x; drop table plan"], vec![
            Value::from(0), Value::from("s"), Value::from("t"), Value::from("y")])], true).unwrap();
        assert_eq!(compte(&invite, "select count(*) as n from plan"), 1);
    }
}
