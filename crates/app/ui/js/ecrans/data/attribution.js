// Les cartes « Attribution de la bio » de l'écran Liens (bloc `attribution` de cockpit_stats_v13_liens_attribues.sql).
// Fonction pure, sans page : elle donne toujours les deux cartes, même à zéro (une mesure à 0 doit se lire « 0 »,
// jamais un cadre manquant), avec la raison quand il n'y a encore rien.

const entier = (v) => Math.round(Number(v) || 0).toLocaleString("fr-FR");

/** @param {{avec_lien?: number, sans_lien?: number} | null | undefined} a le bloc `attribution` du serveur (absent avant la v13)
 *  @returns {Array<[string, string, string]>} [titre, valeur, note] pour `cartes(...)` */
export function cartes_attribution(a) {
  if (!a) {
    return [
      ["Ouvertures avec un lien de bio", "0", "pas encore calculé : le serveur n'a pas la mise à jour v13"],
      ["Ouvertures sans lien de bio", "0", "pas encore calculé : le serveur n'a pas la mise à jour v13"],
    ];
  }
  const avec = Number(a.avec_lien) || 0;
  const sans = Number(a.sans_lien) || 0;
  const total = avec + sans;
  const part = total > 0 ? `${Math.round((avec / total) * 100)} % des ouvertures attribuées` : "aucune ouverture attribuée pour l'instant";
  return [
    ["Ouvertures avec un lien de bio", entier(avec), part],
    ["Ouvertures sans lien de bio", entier(sans), "installation directe ou lien inconnu"],
  ];
}
