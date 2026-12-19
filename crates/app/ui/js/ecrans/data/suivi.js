// « Suivi » : tout ce que l'app sait mesurer sur 7 jours, page par page et paywall par paywall, même à zéro (commande
// `suivi`, cockpit_stats_v11_suivi.sql). La liste est écrite ici : une ligne sans événement s'affiche « 0, pas encore
// de données », jamais un bloc vide. Ce que la base voit et que la liste ne connaît pas est ajouté sous son nom brut.

import { h, segmente, rendu } from "../../composants.js";
import { nb, lisible, table, tri, cartes, note, ECRANS_OB } from "./nouveau.js";
import { nomNouveauZest } from "./noms_onboarding.js";
import { brefSuivi } from "../en_bref.js";
import { enBref } from "../../composants.js";

const RIEN = "0, pas encore de données";
const choix = { section: "onboarding" };
export const SECTIONS = [["onboarding", "Nouvel onboarding"], ["paywalls", "Paywalls"], ["relance", "Relance et web"], ["nouveautes", "Nouveautés"], ["pays", "Pays et versions"], ["manque", "À ajouter dans l'app"]];

// les pages du nouvel onboarding, dans l'ordre du parcours (z_<nom>)
const PAGES = [["splash", "Écran d'ouverture"], ["hello", "Bonjour"], ["restrictions", "Choix des restrictions"], ["restriction", "Nom de la restriction"], ["name", "Prénom"], ["nice", "Enchanté"], ["country", "Pays (remplace « Enchanté »)"], ["forWho", "Pour qui"], ["since", "Depuis quand (ou semaines de grossesse)"], ["dietitians", "Diététiciens"], ["noMore", "« Fini les doutes »"], ["noMoreReply", "Réponse à « Fini les doutes »"], ["expert", "L'experte"], ["ready", "Prêt"], ["why", "Pourquoi"], ["looks", "Les apparences"], ["feel", "Le ressenti"], ["specialty", "Spécialité"], ["reviews", "Avis"], ["aisle", "Rayon ou panier"], ["product", "Un produit"], ["days", "Jours de courses"], ["hours", "Heure des courses"], ["shelf", "En rayon"], ["analysis", "Analyse"], ["trap", "Jeu du panier piégé"], ["store", "Magasin"], ["people", "Les proches"], ["recipes", "Recettes"], ["cooking", "Cuisine"], ["everywhere", "Partout"], ["plan", "Votre plan"], ["withZest", "Avec Zest"], ["commit", "Engagement"]];
const GESTES = [["restriction", "Restriction choisie"], ["restriction_one_only", "Restriction : un seul choix permis"], ["option", "Réponse choisie"], ["since", "Ancienneté choisie"], ["weeks", "Semaine de grossesse choisie"], ["no_more", "« Fini les doutes » : choix"], ["no_more_other", "« Fini les doutes » : « Autre »"], ["why", "« Pourquoi » : choix"], ["feel", "Ressenti : choix"], ["trap", "Panier piégé : partie jouée"], ["trap_card", "Panier piégé : carte touchée"], ["store", "Magasin choisi"], ["cooking", "Cuisine : choix"], ["commit", "Engagement validé"], ["country", "Pays choisi"], ["country_not_listed", "« Votre pays n'est pas là ? » touché"], ["country_wanted", "Pays demandé, pas encore ouvert"], ["skip", "Page passée"]];

const SOURCES = [["auto", "Fin d'onboarding"], ["flow_da1", "Parcours paywall, design 1"], ["flow_da2", "Parcours paywall, design 2"], ["first_scan", "Premier scan"], ["scan_close", "Fermeture d'un scan"], ["daily", "Rappel du jour"], ["gate:scans_illimites", "Limite de scans atteinte"], ["gate:scan_menu", "Scan de menu"], ["gate:profils_supplementaires", "Profils supplémentaires"], ["premium_page", "Page Premium"], ["premium_plans", "Offres Premium"], ["premium_all_plans", "Toutes les offres"], ["premium_exit_offer", "Offre de sortie"], ["family", "Famille"], ["manage", "Gestion de l'abonnement"], ["user", "Ouvert par la personne"]];
const PAYWALL = ["paywall_shown", "paywall_plan_selected", "paywall_close_tapped", "paywall_left", "paywall_continued_free", "paywall_restore"];
const ETAPES = [["engage", "Engagement"], ["mascotArrive", "La mascotte arrive"], ["mascotMessage1", "Message de la mascotte"], ["mascotFlight", "La mascotte vole"], ["mascotCharge", "La mascotte prend son élan"], ["mascotJump", "La mascotte saute"], ["paywall", "Paywall"], ["payment", "Paiement"], ["gift", "Cadeau"], ["offer50", "Offre à moitié prix"], ["payment50", "Paiement à moitié prix"], ["trialReminder", "Rappel de fin d'essai"], ["congrats", "Félicitations"], ["ready", "Prêt"], ["benefit1", "Avantage 1"], ["benefit2", "Avantage 2"], ["benefit3", "Avantage 3"], ["accountKnow", "Compte : présentation"], ["accountLaurel", "Compte : récompense"], ["signup", "Inscription"]];

const RELANCE = [["winback_funnel_start", "Relance : parcours démarré"], ["winback_verdict", "Relance : décision prise"], ["winback_not_eligible", "Relance : non éligible"], ["winback_triggered", "Relance déclenchée"], ["winback_page_viewed", "Page de relance vue"], ["winback_cta_tapped", "Bouton de l'offre touché"], ["winback_purchase_started", "Achat lancé"], ["winback_purchased", "Achat réussi"], ["winback_purchase_cancelled", "Achat annulé"], ["winback_purchase_failed", "Achat en échec"], ["winback_dismissed", "Page fermée"], ["winback_gift_opened", "Cadeau ouvert"], ["winback_widget_shown", "Bandeau affiché"], ["winback_widget_tapped", "Bandeau touché"], ["winback_widget_hidden", "Bandeau masqué"], ["winback_notif_scheduled", "Notification programmée"], ["winback_notif_opened", "Notification ouverte"], ["winback_expiring_scheduled", "Rappel d'expiration programmé"], ["winback_expiring_opened", "Rappel d'expiration ouvert"], ["winback_expired", "Offre expirée"], ["winback_db_error", "Erreur serveur"],
  ["trial_gift_viewed", "Cadeau d'essai vu"], ["trial_gift_continue", "Cadeau d'essai accepté"], ["trial_gift_closed", "Cadeau d'essai fermé"], ["offer_consent_shown", "Accord demandé pour l'offre"], ["offer_consent_choice", "Accord : réponse"], ["offer_grant_started", "Offre accordée"], ["offer_grant_message_closed", "Message d'offre fermé"], ["free_nudge_armed", "Petit rappel aux gratuits : prévu"], ["free_nudge_entry", "Petit rappel : ouvert"], ["free_nudge_free_entry", "Petit rappel : suite en gratuit"], ["free_nudge_tapped", "Petit rappel : touché"], ["daily_offer_shown", "Offre du jour affichée"], ["referral_second_offer_blocked", "Parrainage : seconde offre refusée"]];
const ACHATS = [["premium_lock_tapped", "", "Fonction verrouillée touchée"], ["purchase_started", "monthly", "Achat mensuel lancé"], ["purchase_started", "annual", "Achat annuel lancé"], ["purchase_completed", "monthly", "Achat mensuel réussi"], ["purchase_completed", "annual", "Achat annuel réussi"], ["trial_started", "*", "Essai démarré"], ["purchase_cancelled", "paywall", "Achat annulé (paywall)"], ["purchase_cancelled", "winback", "Achat annulé (relance)"], ["purchase_failed", "paywall", "Achat en échec (paywall)"], ["paywall_exit", "*", "Sortie du paywall"], ["paywall_shown_to_subscriber", "*", "Paywall montré à un abonné"]];
const STRIPE = [["INITIAL_PURCHASE (essai)", "Essais démarrés"], ["INITIAL_PURCHASE", "Premiers paiements"], ["RENEWAL", "Renouvellements"], ["CANCELLATION", "Résiliations"], ["EXPIRATION", "Expirations"]];

const QUIZ = [["quiz_opened", "Quiz ouvert"], ["quiz_answered", "Question répondue"], ["quiz_finished", "Quiz fini"], ["quiz_streak_validated", "Série validée"], ["quiz_play_without_points", "Partie sans points"]];
const COURSES = [["courses_onboarding_opened", "Présentation des courses ouverte"], ["courses_onboarding_completed", "Présentation finie"], ["courses_onboarding_closed", "Présentation fermée"], ["courses_v3_opened", "Courses ouvertes"], ["courses_v7_new_list_opened", "Nouvelle liste commencée"], ["courses_v7_new_list_created", "Nouvelle liste créée"], ["courses_v3_item_added", "Article ajouté"], ["courses_v3_item_checked", "Article coché"], ["courses_v3_item_removed", "Article retiré"], ["courses_v5_finished", "Courses terminées"], ["courses_v8_catalog_search", "Recherche dans le catalogue"], ["courses_v2_recipes_added", "Recettes ajoutées"], ["courses_v2_alt_selected", "Alternative choisie"], ["courses_v4_list_deleted", "Liste supprimée"], ["courses_v8_list_reminders_scheduled", "Rappels de liste programmés"], ["shopping_scan_opened", "Scan en courses ouvert"], ["shopping_scan_item_added", "Scan en courses : article ajouté"], ["shopping_scan_item_checked", "Scan en courses : article coché"], ["home_courses_item_checked", "Accueil : article coché"], ["home_courses_open_all", "Accueil : voir la liste"]];
const INCONNU = [["scan_product_not_found", "Produit introuvable au scan"], ["product_not_found_sheet_shown", "Fiche « introuvable » affichée"], ["ai_instant_opened", "Recherche instantanée ouverte"], ["ai_instant_ingredients", "Recherche : étape ingrédients"], ["ai_instant_scene", "Recherche : étape attente"], ["ai_instant_found_in_background", "Produit trouvé en fond"], ["ai_instant_sent_to_crowdsourcing", "Envoyé aux contributions"], ["ai_instant_closed", "Recherche fermée"], ["photo_prompt_shown", "Photo demandée"], ["photo_started", "Prise de photo commencée"], ["ingredients_photo_prompt_shown", "Photo des ingrédients demandée"], ["ingredients_photo_sent", "Photo des ingrédients envoyée"], ["product_photo_prompt_shown", "Photo du produit demandée"], ["product_photo_sent", "Photo du produit envoyée"], ["product_found_from_photo", "Produit identifié par photo"], ["product_photo_ask_shown", "Question sur la photo affichée"], ["product_photo_ask_answer", "Question sur la photo : réponse"], ["product_submission_started", "Contribution commencée"], ["product_submission_submitted", "Contribution envoyée"], ["product_submission_abandoned", "Contribution abandonnée"]];
const RECHERCHE = [["found", "Trouvé"], ["not_found", "Pas trouvé"], ["searching", "Encore en recherche"], ["store_code", "Code interne de magasin"], ["unavailable", "Service indisponible"], ["error", "Erreur"]];

const PAYS = [["FR", "France"], ["US", "États-Unis"], ["DE", "Allemagne"], ["ES", "Espagne"], ["IT", "Italie"], ["MX", "Mexique"], ["GB", "Royaume-Uni"], ["BE", "Belgique"], ["CH", "Suisse"]];
const BOUTIQUES = [["FRA", "France"], ["USA", "États-Unis"], ["DEU", "Allemagne"], ["ESP", "Espagne"], ["ITA", "Italie"], ["MEX", "Mexique"], ["GBR", "Royaume-Uni"], ["BEL", "Belgique"], ["CHE", "Suisse"]];
const LANGUES = [["fr", "Français"], ["en", "Anglais"], ["de", "Allemand"], ["es", "Espagnol"], ["it", "Italien"]];

const MANQUE = [
  ["Paiement web Stripe (US)", "achat lancé et réussi sans mention du web ni de l'endroit ; l'abandon sur la page Stripe n'envoie rien ; le lien « Payer dans l'app » et l'échec du retour d'achat ne sont pas mesurés"],
  ["Paywall de fermeture de scan", "affichage compté, mais ni fermeture ni refus : envoyer paywall_left"],
  ["Offre de sortie", "seul l'affichage est envoyé, ni accepté ni refusé"],
  ["Achats par paywall", "purchase_started et purchase_completed sans la source ni le design du paywall"],
  ["Réponses de l'onboarding", "les pages jours, heure, proches et rayon n'envoient pas la valeur choisie ; la page engagement n'est jamais vue avec le parcours paywall, l'écran d'ouverture est souvent passé"],
  ["« Autre » dans « Fini les doutes »", "le texte tapé par la personne part avec l'événement : n'envoyer que « autre » (vie privée)"],
];

/** Les lignes du serveur, indexées par « événement|clé » ; la clé « * » est le total de l'événement. */
function index(s) {
  const m = new Map((s.lignes ?? []).map(([e, c, n, a]) => [`${e}|${c}`, { n, a }]));
  const cles = (e) => (s.lignes ?? []).filter((l) => l[0] === e && l[1] !== "*").map((l) => l[1]);
  return { de: (e, c = "*") => m.get(`${e}|${c}`), cles };
}

const zero = (texte) => tri(h("small", { class: "nd-peu", title: "Pas encore de données" }, texte), 0);
/** La première colonne chiffrée d'une ligne : le zéro est dit en toutes lettres. */
const principal = (c) => (!c ? zero(RIEN) : c.n === null ? zero("moins de 5") : nb(c.n));
const autre = (c, champ = "n") => (!c ? zero("0") : c[champ] === null ? zero("moins de 5") : nb(c[champ]));

/** Un tableau « fois, appareils » : `lignes` = [libellé, case]. */
const compte = (titre, lignes, aide) => table(titre, ["", "Fois", "Appareils"], lignes.map(([nom, c]) => [nom, principal(c), autre(c, "a")]), aide);

/** La liste connue, puis les clés vues dans la base que la liste ne nomme pas. */
const avecInconnues = (connues, vues) => [...connues, ...vues.filter((v) => v && !connues.some((c) => c[0] === v)).sort().map((v) => [v, v])];

function onboarding(x) {
  const pages = PAGES.map(([id, nom], i) => {
    const c = x.de("onboarding_step_viewed", "z_" + id);
    return [`${i + 1}. ${nom}`, principal(c), autre(c, "a"), autre(x.de("onboarding_step_time", "z_" + id))];
  });
  // les gestes sont rangés par page : on additionne les pages du nouveau parcours
  const geste = (element) => {
    const l = x.cles("onboarding_tap").filter((k) => k.startsWith("z_") && k.split("|")[1]?.split("=")[0] === element).map((k) => x.de("onboarding_tap", k));
    if (!l.length) return null;
    const n = l.reduce((t, c) => t + (c.n ?? 0), 0);
    return { n: n || null };
  };
  const anciennes = x.cles("onboarding_step_viewed").filter((k) => !k.startsWith("z_") && !nomNouveauZest(k))
    .map((k) => [ECRANS_OB[k] ?? lisible(k), x.de("onboarding_step_viewed", k)])
    .sort((a, b) => (b[1].n ?? 0) - (a[1].n ?? 0));
  const nouveauZest = x.cles("onboarding_step_viewed").filter(nomNouveauZest)
    .map((k) => [nomNouveauZest(k), x.de("onboarding_step_viewed", k)])
    .sort((a, b) => (b[1].n ?? 0) - (a[1].n ?? 0));
  return [
    cartesZ([["Onboarding fini", x.de("onboarding_completed"), "toutes versions"], ["Arrivés au paywall", x.de("onboarding_reached_paywall"), "toutes versions"], ["Restrictions enregistrées", x.de("restrictions_set"), "toutes versions"]]),
    table("Nouvel onboarding, page par page", ["Page", "Vues", "Appareils", "Temps mesurés"], pages, "dans l'ordre du parcours ; certaines pages dépendent des réponses"),
    table("Gestes", ["Geste", "Fois"], GESTES.map(([id, nom]) => [nom, principal(geste(id))])),
    table("Jeu du panier piégé : cartes touchées", ["Carte", "Fois"],
      [["piege", "Carte piège"], ["compatible", "Carte compatible"]].map(([id, nom]) => [nom, principal(x.de("onboarding_tap", "z_trap|trap_card=" + id))])),
    compte("Réponses envoyées", [["« Fini les doutes »", x.de("onboarding_answered", "z_no_more")], ["Ressenti", x.de("onboarding_answered", "z_feel")]]),
    compte("Onboarding des versions en magasin", anciennes.length ? anciennes : [["Toutes les pages", null]], "ce que les versions actuelles envoient"),
    compte("Création d'un autre Zest, depuis l'app", nouveauZest.length ? nouveauZest : [["Toutes les pages", null]], "hors onboarding : la personne a déjà un compte"),
  ];
}

/** Des cartes de total : le zéro écrit en toutes lettres. */
const cartesZ = (liste) => cartes(...liste.map(([titre, c, aide]) => [titre, !c ? "0" : c.n === null ? "moins de 5" : nb(c.n), !c ? "pas encore de données" : aide]));

function paywalls(x) {
  const vues = [...new Set(PAYWALL.flatMap((e) => x.cles(e)))];
  const sources = avecInconnues(SOURCES, vues);
  const ligne = ([id, nom]) => [nom, principal(x.de("paywall_shown", id)), autre(x.de("paywall_shown", id), "a"), ...PAYWALL.slice(1).map((e) => autre(x.de(e, id)))];
  return [
    table("Paywall par paywall", ["Paywall", "Vu", "Appareils", "Offre choisie", "Croix touchée", "Quitté", "Suite en gratuit", "Restaurer"], sources.map(ligne)),
    compte("Parcours paywall, étape par étape", avecInconnues(ETAPES, x.cles("paywall_step")).map(([id, nom]) => [nom, x.de("paywall_step", id)])),
    compte("Événements du test A/B (envoi seulement ; résultats dans Segments, Paywalls)", [["Design 1 attribué", x.de("paywall_design_assigned", "da1")], ["Design 2 attribué", x.de("paywall_design_assigned", "da2")], ["Test A/B attribué", x.de("paywall_ab_assigned")], ["Cohorte du test", x.de("paywall_ab_cohort")]]),
    compte("Achats dans l'app", ACHATS.map(([e, cle, nom]) => [nom, x.de(e, cle || "*")])),
  ];
}

function relance(x) {
  return [
    compte("Relance et offres", RELANCE.map(([e, nom]) => [nom, x.de(e)])),
    compte("Paiement web (US)", [["Retour d'un achat web réussi, vu par l'app", x.de("subscription_success", "web_checkout")], ["Lien « Payer dans l'app »", x.de("pay_in_app_tapped")]]),
    table("Abonnements Stripe vus par RevenueCat", ["Événement", "Fois"], STRIPE.map(([id, nom]) => [nom, principal(x.de("stripe", id))]), "production, tous pays"),
  ];
}

function nouveautes(x) {
  return [
    compte("Quiz", QUIZ.map(([e, nom]) => [nom, x.de(e)])),
    compte("Courses", COURSES.map(([e, nom]) => [nom, x.de(e)])),
    compte("Produit inconnu, recherche et photos", INCONNU.map(([e, nom]) => [nom, x.de(e)])),
    compte("Résultat de la recherche d'un produit inconnu", RECHERCHE.map(([id, nom]) => [nom, x.de("ai_lookup_result", id)])),
    compte("Lecture d'une photo", [["Produit lu", x.de("ai_photo_read_result", "found")], ["Rien trouvé", x.de("ai_photo_read_result", "not_found")], ["Erreur", x.de("ai_photo_read_result", "error")]]),
  ];
}

function pays(x) {
  const liste = (e, connues) => avecInconnues(connues, x.cles(e)).map(([id, nom]) => [nom, x.de(e, id)]);
  return [
    note("L'app des versions en magasin envoie « FR » comme pays pour tout le monde ; la prochaine version corrige. Le pays de la boutique n'arrive qu'avec elle."),
    compte("Sessions par pays envoyé par l'app", liste("pays", PAYS)),
    compte("Paywalls vus par pays de la boutique", liste("pays_boutique", BOUTIQUES)),
    compte("Sessions par langue", liste("langue", LANGUES)),
    compte("Bascules de langue", [["Langue changée", x.de("language_changed")]]),
    compte("Sessions par version", x.cles("version").sort().reverse().map((v) => ["Version " + v, x.de("version", v)]).concat(x.cles("version").length ? [] : [["Toutes les versions", null]])),
  ];
}

const manque = () => [table("Ce que l'app n'envoie pas encore", ["Sujet", "Ce qui manque"], MANQUE)];

const RENDUS = { onboarding, paywalls, relance, nouveautes, pays, manque };

/** La page Suivi. `relire` la redessine après un choix. */
export async function suivi(ctx, relire) {
  // ctx.section : celle d'une donnée ouverte par la palette (gardée), ou celle d'un rendu hors page pour son index (sans rien garder)
  if (ctx.section && !ctx.indexation && SECTIONS.some(([id]) => id === ctx.section)) choix.section = ctx.section;
  const section = ctx.indexation ? ctx.section : choix.section;
  const s = await ctx.appeler("suivi", { business: ctx.business });
  const sections = segmente(SECTIONS.map(([id, libelle]) => ({ id, libelle })), section, (v) => { choix.section = v; rendu.calme = true; relire(); });
  const heure = s?.calcule ? new Date(s.calcule).toLocaleString("fr-FR", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }) : null;
  return [
    h("div", { class: "nd-filtres" }, sections),
    enBref(brefSuivi((e) => index(s ?? {}).de(e))),
    note(heure
      ? `Sept derniers jours, appareils de l'équipe retirés. Recalculé toutes les heures sur le serveur ; dernier calcul le ${heure}. Sur l'onboarding, une case de moins de 5 appareils est masquée.`
      : "Les comptes ne sont pas encore calculés sur le serveur : tout s'affiche à zéro."),
    RENDUS[section](index(s ?? {})),
  ].flat(Infinity).filter(Boolean);
}
