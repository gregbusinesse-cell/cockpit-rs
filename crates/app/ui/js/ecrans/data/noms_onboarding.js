// Les noms affichés des pages de l'onboarding. Fonctions pures (node).

export const lisible = (s) => {
  const t = String(s ?? "").replace(/^[gz]_/, "").replace(/_/g, " ").replace(/([a-zé])([A-Z])/g, "$1 $2").toLowerCase();
  return t.charAt(0).toUpperCase() + t.slice(1);
};

export const ECRANS_OB = {
  g_floHello: "Bonjour", g_floClaim: "Promesse", g_whom: "Pour qui", g_name: "Prénom", g_hello: "Salutation",
  g_source: "Comment il a connu Zest", g_restrictions: "Choix des restrictions", g_gWelcome: "Introduction",
  g_pWelcome: "Introduction grossesse", g_question: "Question", g_feel: "Ressenti", g_answer: "Réponse de Zest",
  g_gWorry: "Inquiétude", g_worry: "Inquiétude", g_noMore: "Fini les doutes", g_analyse: "Analyse", g_plan: "Plan proposé",
  g_commit: "Engagement", g_launch: "Lancement", g_weeks: "Semaines de grossesse", g_weeksConfirm: "Semaines confirmées",
  g_pIntro: "Présentation grossesse", g_toxo: "Toxoplasmose", g_doubts: "Doutes", g_cravings: "Envies", g_firstQ: "Première question",
  // 2.2.10 (z_…)
  z_splash: "Ouverture", z_hello: "Bonjour", z_restrictions: "Choix des restrictions", z_restriction: "Restriction choisie",
  z_name: "Prénom", z_nice: "Enchanté", z_country: "Pays", z_forWho: "Pour qui", z_since: "Depuis quand", z_feel: "Ressenti", z_noMore: "Fini les doutes",
  z_noMoreReply: "Réponse fini les doutes", z_dietitians: "Diététiciennes", z_expert: "L'experte", z_ready: "Prêt", z_why: "Pourquoi", z_looks: "Aperçu",
  z_specialty: "Spécialité", z_reviews: "Avis", z_aisle: "Rayon", z_product: "Produit", z_days: "Jours", z_hours: "Heures",
  z_shelf: "Étagère", z_analysis: "Analyse", z_trap: "Piège", z_store: "Magasin", z_people: "Personnes", z_recipes: "Recettes",
  z_cooking: "Cuisine", z_everywhere: "Partout", z_plan: "Plan proposé", z_withZest: "Avec Zest", z_commit: "Engagement",
};

/** Le nom d'une page de la création d'un nouveau Zest (`nz_z_<page>`, avant la 2.2.11 `nz_<page>`) ; null pour une page de l'onboarding. */
export function nomNouveauZest(cle) {
  if (!cle.startsWith("nz_")) return null;
  const page = cle.slice(3);
  return ECRANS_OB[page] ?? ECRANS_OB["g_" + page] ?? NOUVEAU_ZEST[page] ?? lisible(page);
}
const NOUVEAU_ZEST = { nzIntro: "Introduction", nzPersonalize: "Nom et avatar" };

/** Les pages du parcours paywall (`paywall_step`, `PwStep` dans pw_flow.dart de l'app), dans l'ordre. */
export const ETAPES_PAYWALL = [["engage", "Engagement"], ["mascotArrive", "La mascotte arrive"], ["mascotMessage1", "Message de la mascotte"], ["mascotFlight", "La mascotte vole"], ["mascotCharge", "La mascotte prend son élan"], ["mascotJump", "La mascotte saute"], ["paywall", "Paywall"], ["payment", "Paiement"], ["exitQuestion", "Question « Qu'est-ce qui t'a fait hésiter ? »"], ["gift", "Cadeau"], ["offer50", "Offre à moitié prix"], ["payment50", "Paiement à moitié prix"], ["trialReminder", "Rappel de fin d'essai"], ["congrats", "Félicitations"], ["ready", "Prêt"], ["benefit1", "Avantage 1"], ["benefit2", "Avantage 2"], ["benefit3", "Avantage 3"], ["accountKnow", "Compte : présentation"], ["accountLaurel", "Compte : récompense"], ["signup", "Inscription"]];

/** Les gestes de l'onboarding (`onboarding_tap`, champ `element`, `x.tap` dans lib/features/onboarding/zest de l'app). */
export const GESTES = [["restriction", "Restriction choisie"], ["restriction_one_only", "Restriction : un seul choix permis"], ["option", "Réponse choisie"], ["since", "Ancienneté choisie"], ["weeks", "Semaine de grossesse choisie"], ["no_more", "« Fini les doutes » : choix"], ["no_more_other", "« Fini les doutes » : « Autre »"], ["why", "« Pourquoi » : choix"], ["feel", "Ressenti : choix"], ["days", "Jours de courses choisis"], ["hours", "Heure des courses choisie"], ["shelf", "En rayon : choix"], ["trap", "Panier piégé : partie jouée"], ["trap_card", "Panier piégé : carte touchée"], ["store", "Magasin choisi"], ["people", "Les proches : choix"], ["cooking", "Cuisine : choix"], ["commit", "Engagement validé"], ["country", "Pays choisi"], ["country_not_listed", "« Votre pays n'est pas là ? » touché"], ["country_wanted", "Pays demandé, pas encore ouvert"], ["skip", "Page passée"]];

/** Les cartes du panier piégé (`trap_card`) : depuis le 18 déc. 2026 la carte touchée est toujours le piège, l'app envoie son côté. */
export const CARTES_PIEGE = [["gauche", "Carte de gauche"], ["droite", "Carte de droite"], ["piege", "Carte piège (avant le 18 déc.)"], ["compatible", "Carte compatible (avant le 18 déc.)"]];

/** D'où part un achat annulé ou en échec (`placement`, pw_purchase.dart). */
export const ENDROITS_ACHAT = [["paywall_flow", "Paywall d'entrée"], ["paywall_flow_offer50", "Offre à moitié prix du paywall"], ["premium_exit_offer", "Offre de sortie"], ["winback", "Relance"], ["scan_limit", "Limite de scans"], ["paywall_family", "Famille"], ["in_app_settings", "Page Premium"], ["paywall_screen", "Écran d'abonnement simple"], ["paywall", "Ancien paywall"]];
