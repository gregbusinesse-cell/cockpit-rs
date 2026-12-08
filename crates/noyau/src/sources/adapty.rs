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
        "{}?provider=eq.adapty&event_at=gte.{}&order_by=event_at.asc&select=*",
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
                if evt.period_type.as_deref() != Some("TRIAL") {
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
