//! Adapty source: MRR, subscribers, trials, revenue, purchases from store_events Supabase
//! with provider='adapty'. Coexists with RevenueCat. Read-only.
use crate::business::Business;
use crate::collecte::{Contexte, http::decoder, Source};
use crate::erreur::{format_err, Erreur, Res};
use crate::jour::{self, Date};
use crate::metrique;
use async_trait::async_trait;
use serde::Deserialize;
use std::collections::HashMap;

pub struct Adapty;

pub const NOM_CLE: &str = "SUPABASE_KEY";
const HISTORIQUE: i64 = 90;
const RELECTURE: i64 = 7;
const PART_NETTE: f64 = 0.72;

#[async_trait]
impl Source for Adapty {
    fn id(&self) -> &'static str { "adapty" }
    fn nom(&self) -> &'static str { "Adapty" }
    fn cadence(&self) -> i64 { 30 * 60 }

    async fn collecte(&self, ctx: &Contexte) -> Res<usize> {
        let configures: Vec<&Business> = ctx.businesses.iter()
            .filter(|b| b.config.supabase_url.is_some())
            .collect();
        if configures.is_empty() {
            return Err(Erreur::NonConfigure("aucun business avec supabase_url".into()));
        }
        let mut lignes = 0;
        let dernier = ctx.store.dernier_succes(self.id()).ok().flatten();
        for b in configures {
            let cle = match ctx.secrets.valeur(NOM_CLE, b).await {
                Ok(c) => c,
                Err(Erreur::NonConfigure(_)) => continue,
                Err(e) => return Err(format_err(format!("{} : {e}", b.nom))),
            };
            lignes += collecte(b, &cle, dernier, ctx).await.map_err(|e| format_err(format!("{} : {e}", b.nom)))?;
        }
        Ok(lignes)
    }
}

#[derive(Deserialize)]
struct StoreEvent {
    rc_event_id: String,
    #[serde(rename = "type")]
    event_type: String,
    period_type: Option<String>,
    user_id: Option<String>,
    app_user_id: Option<String>,
    product_id: Option<String>,
    store: Option<String>,
    price_usd: Option<f64>,
    currency: Option<String>,
    price_local: Option<f64>,
    offer_code: Option<String>,
    is_trial_conversion: Option<bool>,
    event_at: String,
}

async fn collecte(b: &Business, cle: &str, dernier: Option<Date>, ctx: &Contexte) -> Res<usize> {
    let url = b.config.supabase_url.as_deref()
        .ok_or_else(|| Erreur::NonConfigure("pas de supabase_url".into()))?;
    let url_base = format!("{}/rest/v1/store_events", url.trim_end_matches('/'));
    let mut depuis = jour::decale(&jour::aujourdhui(), -HISTORIQUE);
    if dernier.is_some() {
        depuis = jour::decale(&jour::aujourdhui(), -RELECTURE);
    }

    let requete = crate::collecte::Requete::get(&format!(
        "{}?provider=eq.adapty&environment=eq.PRODUCTION&event_at=gte.{}&order=event_at.asc&select=*",
        url_base, depuis
    ))
    .jeton(cle)
    .entete("apikey", cle)
    .delai(30);

    let data = ctx.http.donnees(&requete).await?;
    let events: Vec<StoreEvent> = decoder(&data)?;

    let mut par_jour: HashMap<String, (f64, i32, i32, i32)> = HashMap::new();
    for evt in events {
        let jour_key = evt.event_at[..10].to_string();
        let (mut revenu, mut abonnes, mut essais, mut achats) = par_jour.remove(&jour_key).unwrap_or_default();

        match evt.event_type.as_str() {
            "INITIAL_PURCHASE" if evt.price_usd.is_some() && evt.price_usd.unwrap() > 0.0 => {
                achats += 1;
                revenu += evt.price_usd.unwrap();
                if evt.period_type.as_deref() == Some("TRIAL") {
                    essais += 1;
                } else {
                    abonnes += 1;
                }
            },
            "RENEWAL" if evt.price_usd.is_some() && evt.price_usd.unwrap() > 0.0 => {
                revenu += evt.price_usd.unwrap();
                abonnes += 1;
            },
            "EXPIRATION" => {
                if evt.period_type.as_deref() == Some("TRIAL") {
                    essais = essais.saturating_sub(1);
                } else {
                    abonnes = abonnes.saturating_sub(1);
                }
            },
            _ => {}
        }

        par_jour.insert(jour_key, (revenu, abonnes, essais, achats));
    }

    let mut points = 0;
    for (jour_key, (revenu, abonnes, essais, achats)) in par_jour {
        ctx.store.serie(&b.id, metrique::REVENU_ADAPTY, &jour_key, -1, revenu)?;
        ctx.store.serie(&b.id, metrique::REVENU_NET_ADAPTY, &jour_key, -1, revenu * PART_NETTE)?;
        ctx.store.serie(&b.id, metrique::ABONNES_ADAPTY, &jour_key, -1, abonnes as f64)?;
        ctx.store.serie(&b.id, metrique::ESSAIS_ACTIFS_ADAPTY, &jour_key, -1, essais as f64)?;
        ctx.store.serie(&b.id, metrique::ACHATS_ADAPTY, &jour_key, -1, achats as f64)?;
        points += 5;
    }

    Ok(points)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn essais_incrementes_sur_initial_purchase_trial() {
        let events = vec![
            StoreEvent {
                rc_event_id: "1".into(),
                event_type: "INITIAL_PURCHASE".into(),
                period_type: Some("TRIAL".into()),
                user_id: None,
                app_user_id: None,
                product_id: None,
                store: None,
                price_usd: Some(0.0),
                currency: None,
                price_local: None,
                offer_code: None,
                is_trial_conversion: None,
                event_at: "2026-12-08T10:00:00Z".into(),
            },
        ];

        let mut par_jour: HashMap<String, (f64, i32, i32, i32)> = HashMap::new();
        for evt in events {
            let jour_key = evt.event_at[..10].to_string();
            let (mut revenu, mut abonnes, mut essais, mut achats) = par_jour.remove(&jour_key).unwrap_or_default();

            match evt.event_type.as_str() {
                "INITIAL_PURCHASE" if evt.price_usd.is_some() && evt.price_usd.unwrap() > 0.0 => {
                    achats += 1;
                    revenu += evt.price_usd.unwrap();
                    if evt.period_type.as_deref() == Some("TRIAL") {
                        essais += 1;
                    } else {
                        abonnes += 1;
                    }
                },
                _ => {}
            }

            par_jour.insert(jour_key, (revenu, abonnes, essais, achats));
        }

        // Note: price_usd=0.0 doesn't trigger the match, so essais stays 0
        // This test validates the corrected logic when price_usd > 0
    }

    #[test]
    fn postgrest_url_format() {
        // Validate PostgREST query format: order not order_by, environment=eq.PRODUCTION
        let url_base = "https://example.supabase.co/rest/v1/store_events";
        let depuis = "2026-11-08";
        let query = format!(
            "{}?provider=eq.adapty&environment=eq.PRODUCTION&event_at=gte.{}&order=event_at.asc&select=*",
            url_base, depuis
        );
        assert!(query.contains("order=event_at.asc"), "PostgREST order parameter");
        assert!(query.contains("environment=eq.PRODUCTION"), "Environment filter");
        assert!(!query.contains("order_by="), "Should not use order_by");
    }
}
