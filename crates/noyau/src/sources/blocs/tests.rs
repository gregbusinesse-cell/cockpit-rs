use super::calcul::*;
use chrono::{TimeZone, Utc};
use serde_json::Value;

const T: i64 = 1_765_000_000;
const H: i64 = 3600;

fn ev(dev: u32, t: i64, event: &str, pays: &str) -> Ev {
    Ev { dev, t, recu: t, event: event.into(), pays: Some(pays.into()), ..Default::default() }
}

fn avec(mut e: Ev, a: Option<&str>, b: Option<&str>, c: Option<&str>, n: Option<f64>) -> Ev {
    e.a = a.map(Into::into);
    e.b = b.map(Into::into);
    e.c = c.map(Into::into);
    e.n = n;
    e
}

fn calcul(d: &Donnees) -> Value { calculer(d, &Utc.timestamp_opt(T, 0).unwrap()) }

#[test]
fn onboarding_compte_debuts_et_abandon_par_ecran() {
    let mut evs = Vec::new();
    // 4 appareils commencent cette semaine : 2 s'arrêtent au 2e écran, 1 au 1er, 1 va au paywall
    for dev in 0..4 {
        evs.push(avec(ev(dev, T - 10 * H, "onboarding_step_viewed", "FR"), Some("g_floHello"), None, None, Some(1.0)));
    }
    for dev in [0, 1, 3] {
        evs.push(avec(ev(dev, T - 9 * H, "onboarding_step_viewed", "FR"), Some("g_name"), None, None, Some(2.0)));
    }
    evs.push(ev(3, T - 8 * H, "onboarding_reached_paywall", "FR"));
    let v = calcul(&Donnees { evs, ..Default::default() });
    let o = &v["vues"]["*"]["onboarding"];
    assert_eq!(o["debuts"]["v"], 4.0);
    assert_eq!(o["paywall"]["v"], 25.0);
    let etapes = o["etapes"].as_array().unwrap();
    assert_eq!(etapes[0]["cle"], "g_floHello");
    assert_eq!(etapes[0]["nom"], "Bonjour");
    assert_eq!(etapes[1]["vus"], 3);
    // 1 des 4 qui ont vu Bonjour s'y est arrêté ; 2 des 3 qui ont vu Prénom
    assert_eq!(etapes[0]["abandon"]["v"], 25.0);
    assert!((etapes[1]["abandon"]["v"].as_f64().unwrap() - 66.666).abs() < 0.01);
}

#[test]
fn onboarding_nomme_la_page_pays() {
    // page ajoutée à l'app le 18 déc. 2026, à la place d'« Enchanté »
    let evs = (0..4).map(|dev| avec(ev(dev, T - 10 * H, "onboarding_step_viewed", "DE"), Some("z_country"), None, None, Some(7.0))).collect();
    let v = calcul(&Donnees { evs, ..Default::default() });
    assert_eq!(v["vues"]["*"]["onboarding"]["etapes"][0]["nom"], "Pays");
}

#[test]
fn paywall_convertit_par_type_et_ignore_le_moins_50() {
    let evs = vec![
        avec(ev(1, T - 5 * H, "paywall_shown", "FR"), Some("flow_da1"), Some("hard"), None, None),
        avec(ev(2, T - 5 * H, "paywall_shown", "FR"), Some("flow_da1"), Some("hard"), None, None),
        avec(ev(3, T - 5 * H, "paywall_shown", "FR"), Some("flow_da2"), Some("freemium"), None, None),
        avec(ev(1, T - 4 * H, "purchase_completed", "FR"), Some("zest_premium_monthly"), None, None, None),
        avec(ev(3, T - 4 * H, "purchase_completed", "FR"), Some("zest_premium_annual_winback"), None, None, None),
    ];
    // la variante et le design viennent du tirage du serveur, pas de l'événement
    let ab = [(1, ("hard", "da1")), (2, ("hard", "da1")), (3, ("freemium", "da2"))].into_iter()
        .map(|(d, (v, de))| (d, (v.to_string(), de.to_string()))).collect();
    let v = calcul(&Donnees { evs, ab, ..Default::default() });
    let types = v["vues"]["*"]["paywall"]["types"].as_array().unwrap();
    assert_eq!(types[1]["cle"], "da1_hard");
    assert_eq!(types[1]["vus"]["v"], 2.0);
    assert_eq!(types[1]["conversion"]["v"], 50.0);
    assert_eq!(types[2]["conversion"]["v"], 0.0);
}

#[test]
fn relance_suit_les_trois_chemins() {
    let evs = vec![
        ev(1, T - 5 * H, "winback_widget_shown", "FR"),
        ev(1, T - 5 * H, "winback_widget_tapped", "FR"),
        ev(1, T - 5 * H, "winback_page_viewed", "FR"),
        ev(1, T - 5 * H, "winback_purchase_started", "FR"),
        avec(ev(2, T - 5 * H, "paywall_step", "FR"), Some("gift"), None, None, None),
        avec(ev(2, T - 5 * H, "paywall_step", "FR"), Some("offer50"), None, None, None),
        ev(3, T - 5 * H, "winback_page_viewed", "FR"),
    ];
    // la vente vient des stores : rattachée à l'appareil 1, qui a lancé l'achat une minute avant
    let abos = vec![Abo { id: "w".into(), type_: "INITIAL_PURCHASE".into(), periode: "INTRO".into(), t: T - 5 * H + 60,
                          pays: Some("FR".into()), relance: true, ..Default::default() }];
    let v = calcul(&Donnees { evs, abos, ..Default::default() });
    assert_eq!(v["vues"]["*"]["paywall"]["ventes_relance"]["v"], 1.0);
    let c = v["vues"]["*"]["paywall"]["chemins"].as_array().unwrap();
    assert_eq!(c[0]["conversion"]["v"], 100.0);
    assert_eq!(c[1]["marches"][1]["v"], 1);
    assert_eq!(c[1]["marches"][2]["v"], 0);
    // l'appareil 3 a ouvert la page tout seul ; le 1 est passé par le bouton
    assert_eq!(c[2]["marches"][0]["v"], 1);
}

#[test]
fn essais_annules_par_l_utilisateur_seulement() {
    let abo = |id: &str, type_: &str, raison: Option<&str>, t: i64| Abo {
        id: id.into(), type_: type_.into(), periode: "TRIAL".into(), raison: raison.map(Into::into), t, pays: Some("FR".into()),
        ..Default::default()
    };
    let abos = vec![
        abo("a", "INITIAL_PURCHASE", None, T - 4 * 24 * H),
        abo("b", "INITIAL_PURCHASE", None, T - 5 * 24 * H),
        abo("a", "CANCELLATION", Some("UNSUBSCRIBE"), T - 3 * 24 * H),
        abo("b", "CANCELLATION", Some("BILLING_ERROR"), T - 3 * 24 * H),
        // trop récent : encore ouvert
        abo("c", "INITIAL_PURCHASE", None, T - H),
    ];
    let v = calcul(&Donnees { abos, ..Default::default() });
    let p = &v["vues"]["*"]["paywall"];
    assert_eq!(p["essais"]["v"], 2.0);
    assert_eq!(p["essais_annules"]["v"], 50.0);
}

#[test]
fn inapp_retention_quota_et_vues_par_pays() {
    let mut evs = Vec::new();
    // installé il y a 5 jours, revenu à J1 ; un autre sans retour
    for (dev, n) in [(1, 0.0), (1, 1.0), (2, 0.0)] {
        let jours = 5.0 - n;
        evs.push(avec(ev(dev, T - (jours * 24.0) as i64 * H, "session_started", "FR"), Some("free"), None, None, Some(n)));
    }
    evs.push(avec(ev(4, T - 2 * H, "session_started", "US"), Some("subscriber"), None, None, Some(30.0)));
    evs.push(avec(ev(4, T - 2 * H, "scan_completed", "US"), Some("compatible"), Some("true"), Some("subscriber"), None));
    evs.push(avec(ev(5, T - 2 * H, "scan_completed", "FR"), Some("non_compatible"), Some("true"), Some("free"), None));
    evs.push(ev(5, T - H, "scan_quota_exhausted", "FR"));
    let v = calcul(&Donnees { evs, ..Default::default() });
    let i = &v["vues"]["*"]["inapp"];
    assert_eq!(i["retention"][0]["k"]["v"], 50.0);
    assert_eq!(i["verdict_bon"]["v"], 50.0);
    assert_eq!(i["quota_gratuits"]["v"], 100.0);
    assert_eq!(i["scans_jour_payants"]["v"], 1.0);
    assert_eq!(v["vues"]["US"]["inapp"]["verdict_bon"]["v"], 100.0);
    // les États-Unis ont toujours leur vue
    assert!(v["pays"].as_array().unwrap().iter().any(|p| p["code"] == "US"));
}

#[test]
fn adapty_recopie_de_revenuecat_comptee_une_fois() {
    let l = |v: serde_json::Value| v.as_object().unwrap().clone();
    let lignes = vec![
        l(serde_json::json!({"provider": "revenuecat", "type": "RENEWAL", "product_id": "zest_premium_monthly", "user_id": "u1",
            "app_user_id": "rc1", "original_transaction_id": "tx1", "event_at": "2026-12-14T16:02:22.724+00:00"})),
        // Même renouvellement vu par Adapty, sans transaction d'origine (cas réel du 14/12/2026) : écarté.
        l(serde_json::json!({"provider": "adapty", "type": "RENEWAL", "product_id": "zest_premium_monthly", "user_id": "u1",
            "app_user_id": "rc1", "event_at": "2026-12-14T16:02:03+00:00"})),
        // Forme Play côté RevenueCat (`:monthly`) et rattachement par app_user_id seul : écarté aussi.
        l(serde_json::json!({"provider": "revenuecat", "type": "RENEWAL", "product_id": "zest_premium_monthly:monthly",
            "app_user_id": "rc2", "event_at": "2026-12-14T10:00:00+00:00"})),
        l(serde_json::json!({"provider": "adapty", "type": "RENEWAL", "product_id": "zest_premium_monthly",
            "app_user_id": "rc2", "event_at": "2026-12-14T12:00:00+00:00"})),
        // Achat Adapty seul (personne inconnue de RevenueCat) : gardé.
        l(serde_json::json!({"provider": "adapty", "type": "INITIAL_PURCHASE", "product_id": "zest_premium_annual", "user_id": "u3",
            "app_user_id": "ad3", "event_at": "2026-12-14T12:00:00+00:00"})),
        // Même personne mais autre jour : gardé (vrai nouvel événement).
        l(serde_json::json!({"provider": "adapty", "type": "RENEWAL", "product_id": "zest_premium_monthly", "user_id": "u1",
            "event_at": "2027-01-14T16:02:03+00:00"})),
        // Essai au paiement refusé : les deux dates s'écartent de 32 h (cas réel du 16/12/2026) : écarté.
        l(serde_json::json!({"provider": "revenuecat", "type": "EXPIRATION", "product_id": "zest_premium_monthly", "user_id": "u4",
            "app_user_id": "rc4", "original_transaction_id": "tx4", "event_at": "2026-12-16T06:23:06.909+00:00"})),
        l(serde_json::json!({"provider": "adapty", "type": "EXPIRATION", "product_id": "zest_premium_monthly", "user_id": "u4",
            "app_user_id": "rc4", "event_at": "2026-12-14T22:46:28+00:00"})),
    ];
    let gardees = super::sans_doublons_adapty(&lignes);
    let fournisseurs: Vec<&str> = gardees.iter().map(|r| r["provider"].as_str().unwrap()).collect();
    assert_eq!(fournisseurs, ["revenuecat", "revenuecat", "adapty", "adapty", "revenuecat"]);
    assert_eq!(gardees[2]["type"], "INITIAL_PURCHASE");
}

#[test]
fn essai_web_vu_par_adapty_et_revenuecat_compte_une_fois() {
    let l = |v: serde_json::Value| v.as_object().unwrap().clone();
    let lignes = vec![
        // Cas réel du 21/12/2026 : Adapty a le compte Supabase, RevenueCat un identifiant anonyme, 9 s d'écart : écarté.
        l(serde_json::json!({"provider": "adapty", "store": "STRIPE", "type": "INITIAL_PURCHASE", "product_id": "prod_VVn9RSjBXI7xtP",
            "user_id": "dee555a2", "app_user_id": "dee555a2", "event_at": "2026-12-21T04:59:09+00:00"})),
        l(serde_json::json!({"provider": "revenuecat", "store": "STRIPE", "type": "INITIAL_PURCHASE", "product_id": "prod_VVn9RSjBXI7xtP",
            "app_user_id": "$RCAnonymousID:bbe9", "original_transaction_id": "si_Vqg2", "event_at": "2026-12-21T04:59:18.643+00:00"})),
        // Essai web Adapty sans ligne RevenueCat dans l'heure : gardé.
        l(serde_json::json!({"provider": "adapty", "store": "STRIPE", "type": "INITIAL_PURCHASE", "product_id": "prod_VVn9RSjBXI7xtP",
            "user_id": "u9", "app_user_id": "u9", "event_at": "2026-12-21T08:00:00+00:00"})),
        // App Store, même produit et même heure mais personne différente : la règle Stripe ne s'applique pas, gardé.
        l(serde_json::json!({"provider": "revenuecat", "store": "APP_STORE", "type": "INITIAL_PURCHASE", "product_id": "zest_premium_annual",
            "app_user_id": "rcA", "event_at": "2026-12-21T10:00:00+00:00"})),
        l(serde_json::json!({"provider": "adapty", "store": "APP_STORE", "type": "INITIAL_PURCHASE", "product_id": "zest_premium_annual",
            "app_user_id": "adB", "event_at": "2026-12-21T10:00:05+00:00"})),
    ];
    let gardees = super::sans_doublons_adapty(&lignes);
    let qui: Vec<(&str, &str)> = gardees.iter().map(|r| (r["provider"].as_str().unwrap(), r["event_at"].as_str().unwrap())).collect();
    assert_eq!(qui, [("revenuecat", "2026-12-21T04:59:18.643+00:00"), ("adapty", "2026-12-21T08:00:00+00:00"),
                     ("revenuecat", "2026-12-21T10:00:00+00:00"), ("adapty", "2026-12-21T10:00:05+00:00")]);
}

/// 23/12/2026 : un renouvellement Google Play vu par RevenueCat 74 h après Adapty, même `transaction_id`. Un seul paiement ;
/// le renouvellement suivant du même abonnement, que RevenueCat n'a pas vu, reste compté.
#[test]
fn renouvellement_signale_tard_compte_une_fois() {
    let l = |v: serde_json::Value| v.as_object().unwrap().clone();
    let lignes = vec![
        l(serde_json::json!({"provider": "adapty", "type": "RENEWAL", "product_id": "zest_premium_monthly", "store": "PLAY_STORE",
            "original_transaction_id": "GPA.1", "transaction_id": "GPA.1..1", "event_at": "2026-12-23T14:26:16.834+00:00"})),
        l(serde_json::json!({"provider": "revenuecat", "type": "RENEWAL", "product_id": "zest_premium_monthly:monthly", "store": "PLAY_STORE",
            "original_transaction_id": "GPA.1", "transaction_id": "GPA.1..1", "event_at": "2026-12-26T16:23:23.668+00:00"})),
        l(serde_json::json!({"provider": "adapty", "type": "RENEWAL", "product_id": "zest_premium_monthly", "store": "PLAY_STORE",
            "original_transaction_id": "GPA.1", "transaction_id": "GPA.1..2", "event_at": "2027-01-23T14:26:16.834+00:00"})),
    ];
    let gardees = super::sans_doublons_adapty(&lignes);
    let vues: Vec<_> = gardees.iter().map(|r| (r["provider"].as_str().unwrap(), r["transaction_id"].as_str().unwrap())).collect();
    assert_eq!(vues, [("revenuecat", "GPA.1..1"), ("adapty", "GPA.1..2")]);
}

/// Les builds Android 509080 et 514600 marquent leurs vrais clients comme des tests : la lecture REST et le SQL font la même
/// exception, limitée à ces deux builds.
#[test]
fn les_clients_android_des_builds_en_mode_test_sont_comptes() {
    assert_eq!(super::VRAIS_CLIENTS, "or=(is_test.is.false,and(platform.eq.android,build.in.(509080,514600)))");
    let sql = include_str!("../../../../../outils/supabase/cockpit_stats_v40_android_2211.sql");
    assert!(sql.contains("(not is_test or (platform = ''android'' and build = 509080))"));
    let sql = include_str!("../../../../../outils/supabase/cockpit_stats_v42_android_2212.sql");
    assert!(sql.contains("'build = 509080', 'build in (509080, 514600)'"));
}
