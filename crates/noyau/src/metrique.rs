//! Les noms des métriques de `serie` (docs/donnees.md) et les deux boutiques.
use crate::erreur::Res;
use crate::store::Store;

pub const ACTIFS: &str = "actifs";
pub const ACTIFS_J7: &str = "actifs_j7";
pub const ACTIFS_HEURE: &str = "actifs_h";
pub const INSTALLS: &str = "installs";
pub const INSTALLS_J7: &str = "installs_j7";
pub const ESSAIS: &str = "essais";
pub const ESSAIS_J7: &str = "essais_j7";
pub const RONDS: &str = "ronds";
pub const RONDS_J7: &str = "ronds_j7";
// RevenueCat
pub const ACHATS: &str = "achats";
/// Les totaux des stores par jour de Paris (outils/supabase/cockpit_stats_v7.sql), en euros, avant commissions et TVA :
/// net = brut moins remboursements. Aussi écrits par pays du store (`dans_pays`).
pub const VENTES_NET: &str = "ventes_net_eur";
pub const VENTES_BRUT: &str = "ventes_brut_eur";
pub const VENTES_REMBOURSE: &str = "ventes_rembourse_eur";
pub const VENTES_NB: &str = "ventes_nb";
pub const VENTES_ESSAIS: &str = "ventes_essais";
/// Les pays du store suivis à part ; « autres » réunit le reste.
pub const PAYS_STORE: [&str; 5] = ["FR", "US", "CH", "BE", "autres"];

/// La série d'un pays du store.
pub fn dans_pays(serie: &str, pays: &str) -> String { format!("{serie}@{pays}") }
pub const MRR_BRUT: &str = "mrr_brut";
pub const MRR_NET: &str = "mrr_net";
pub const ABONNES: &str = "abonnes";
pub const ESSAIS_ACTIFS: &str = "essais_actifs";
pub const REVENU_28J: &str = "revenu_28j";
pub const REVENU: &str = "revenu";
pub const NOUVEAUX_CLIENTS: &str = "nouveaux_clients";
/// Les mêmes montants convertis en euros par RevenueCat lui-même (`currency=EUR`).
pub const MRR_EUR: &str = "mrr_eur";
pub const REVENU_EUR: &str = "revenu_eur";
pub const REVENU_28J_EUR: &str = "revenu_28j_eur";
// Adapty (coexiste avec RevenueCat)
pub const REVENU_ADAPTY: &str = "revenu_adapty";
pub const REVENU_NET_ADAPTY: &str = "revenu_net_adapty";
pub const ABONNES_ADAPTY: &str = "abonnes_adapty";
pub const ESSAIS_ACTIFS_ADAPTY: &str = "essais_actifs_adapty";
pub const ACHATS_ADAPTY: &str = "achats_adapty";
// App Store Connect et Play Console
pub const TELECHARGEMENTS: &str = "telechargements";
// Firebase
pub const COUT_IA: &str = "cout_ia";
pub const COUT_TEXTE: &str = "cout_texte";
pub const COUT_VOIX: &str = "cout_voix";
pub const TOKENS_IA: &str = "tokens_ia";
pub const ECHECS_IA: &str = "echecs_ia";
pub const MESSAGES_OUVERTS: &str = "messages_ouverts";
pub const RETOURS_NOUVEAUX: &str = "retours_nouveaux";
// TikTok
pub const VUES_TIKTOK: &str = "vues_tiktok";
pub const VUES_TIKTOK_J7: &str = "vues_tiktok_j7";
// Classements
pub const NOTE: &str = "note";
pub const NB_NOTES: &str = "nb_notes";

pub fn requetes_ia(fournisseur: &str) -> String { format!("req_ia.{fournisseur}") }
pub fn q429_ia(fournisseur: &str) -> String { format!("q429_ia.{fournisseur}") }
pub fn erreurs_ia(fournisseur: &str) -> String { format!("err_ia.{fournisseur}") }
pub fn latence_ia(fournisseur: &str) -> String { format!("ms_ia.{fournisseur}") }

/// Ce qui reste d'un revenu brut après TVA et commission des stores.
pub const PART_NETTE: f64 = 0.72;
/// Taux approché, pour les seuls coûts d'IA et de voix facturés en dollars. Les revenus ne passent jamais par lui :
/// RevenueCat les donne en euros.
pub const EUR_PAR_USD: f64 = 0.92;

/// Les métriques relevées par boutique s'écrivent `base.app_store` et `base.play_store`, la base est le total.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, serde::Serialize, serde::Deserialize)]
pub enum Boutique {
    #[serde(rename = "app_store")] AppStore,
    #[serde(rename = "play_store")] PlayStore,
}

impl Boutique {
    pub const TOUTES: [Boutique; 2] = [Boutique::AppStore, Boutique::PlayStore];

    pub fn brut(self) -> &'static str { match self { Boutique::AppStore => "app_store", Boutique::PlayStore => "play_store" } }
    pub fn depuis(s: &str) -> Option<Boutique> { Self::TOUTES.into_iter().find(|b| b.brut() == s) }
    pub fn nom(self) -> &'static str { match self { Boutique::AppStore => "App Store", Boutique::PlayStore => "Play Store" } }
    pub fn metrique(self, base: &str) -> String { format!("{base}.{}", self.brut()) }

    /// Écrit les téléchargements d'un store, puis leur total.
    pub fn telechargements(self, store: &Store, business: &str, jour: &str, n: f64) -> Res<()> {
        store.serie(business, &self.metrique(TELECHARGEMENTS), jour, -1, n)?;
        let parts: Vec<String> = Self::TOUTES.iter().map(|b| b.metrique(TELECHARGEMENTS)).collect();
        store.somme(business, TELECHARGEMENTS, &parts, jour)
    }

    pub const SEPAREES: [&'static str; 26] = [
        ACTIFS, ACTIFS_J7, ACTIFS_HEURE, INSTALLS, INSTALLS_J7, ESSAIS, ESSAIS_J7, RONDS, RONDS_J7,
        ACHATS, MRR_BRUT, MRR_NET, ABONNES, ESSAIS_ACTIFS, REVENU_28J, REVENU, NOUVEAUX_CLIENTS, TELECHARGEMENTS,
        MRR_EUR, REVENU_EUR, REVENU_28J_EUR, VENTES_NET, VENTES_BRUT, VENTES_REMBOURSE, VENTES_NB, VENTES_ESSAIS,
    ];

    pub fn separee(m: &str) -> bool { Self::SEPAREES.contains(&m) }
}
