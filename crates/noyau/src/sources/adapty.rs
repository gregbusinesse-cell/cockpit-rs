//! Adapty : MRR, abonnés, essais, revenu, achats lus depuis la table `store_events` de Supabase,
//! avec `provider = 'adapty'`. Coexiste avec RevenueCat. En lecture seule.
//! Voir docs/sources/adapty.md (à créer).
use crate::business::Business;
use crate::collecte::{Contexte, Requete, Source};
use crate::erreur::{format_err, Erreur, Res};
use crate::jour::{self, Date};
use crate::metrique::{self, Boutique};
use crate::modeles::{Evenement, TypeFil};
use crate::store::Store;
use async_trait::async_trait;
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::HashMap;

pub struct Adapty;

pub const NOM_CLE: &str = "SUPABASE_KEY";
/// Premier jour où Adapty peut avoir des données (après migration 2026_12_08_store_events_provider).
pub const DEPUIS: &str = "2026-12-08";
/// Jours relus au premier passage réussi, ou quand une métrique manque hier ou il y a N jours.
const HISTORIQUE: i64 = 90;
const RELECTURE: i64 = 7;

#[async_trait]
impl Source for Adapty {
    fn id(&self) -> &'static str { "adapty" }
    fn nom(&self) -> &'static str { "Adapty" }
    fn cadence(&self) -> i64 { 30 * 60 }  // 30 min comme RevenueCat

    async fn collecte(&self, ctx: &Contexte) -> Res<usize> {
        let configures: Vec<&Business> = ctx.businesses.iter()
            .filter(|b| b.config.supabase_url.is_some())
            .collect();
        if configures.is_empty() {
            return Err(Erreur::NonConfigure("aucun business avec une adresse Supabase".into()));
        }
        let mut lignes = 0;
        for b in configures {
            let cle = match ctx.secrets.valeur(NOM_CLE, b).await {
                Ok(c) => c,
                Err(Erreur::NonConfigure(_)) => continue,
                Err(e) => return Err(format_err(format!("{} : {e}", b.nom))),
            };
            lignes += collecte(b, &cle, ctx).await.map_err(|e| format_err(format!("{} : {e}", b.nom)))?;
        }
        Ok(lignes)
    }
}

async fn collecte(b: &Business, cle: &str, ctx: &Contexte) -> Res<usize> {
    let url = b.config.supabase_url.as_deref()
        .ok_or_else(|| Erreur::NonConfigure("pas d'adresse Supabase".into()))?;
    let depuis = jour::decale(&jour::aujourdhui(), -HISTORIQUE);
    let corps = json!({
        "p_provider": "adapty",
        "p_depuis": depuis
    });
    let requete = Requete::new(
        format!("{}/rest/v1/store_events", url.trim_end_matches('/')),
        "GET"
    )
    .jeton(cle)
    .entete("apikey", cle)
    .param("provider", "eq.adapty")
    .param("event_at", &format!("gte.{}", depuis))
    .param("select", "*")
    .param("order_by", "event_at.asc")
    .delai(30);

    let _data = ctx.http.donnees(&requete).await?;
    // TODO: parser la réponse et écrire dans les séries
    Ok(0)
}
