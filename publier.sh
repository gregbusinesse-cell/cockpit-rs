#!/usr/bin/env bash
# Publie une nouvelle version de Cockpit depuis un Mac (Adam). Le pendant Windows est publier.ps1 (même fonctionnement).
#   ./publier.sh        (ou : bash publier.sh)
# Monte la version (0.2.22 -> 0.2.23), commit, pose le tag vX.Y.Z et pousse. GitHub fabrique alors l'installeur Windows
# et les DMG Mac (.github/workflows/publier.yml, environ 20 minutes) et crée la release avec latest.json.
# Tous les Cockpit (PC de Grégoire, de Noam, Mac d'Adam) la prennent au bouton « Actualiser », au démarrage ou dans les 30 min.
# Rien ne se compile ici, aucune clé n'est nécessaire ici (elle est dans les secrets GitHub).
# Tout ce qui est modifié dans le dépôt part avec la version (git add -A) : relire git status avant (dépôt public).
set -euo pipefail
cd "$(dirname "$0")"
conf=crates/app/tauri.conf.json

remote="$(git remote -v | awk '/gregbusinesse-cell\/cockpit-rs/ {print $1; exit}')"
[ -n "$remote" ] || { echo "Aucune remote vers gregbusinesse-cell/cockpit-rs"; exit 1; }
branche="$(git rev-parse --abbrev-ref HEAD)"
[ "$branche" = zest ] || { echo "Publier se fait depuis la branche zest (ici : $branche). Fais : git checkout zest"; exit 1; }

# reprendre ce que les autres ont publié (PC de Grégoire, autre session) avant de monter la version
git fetch "$remote" zest --tags --quiet
git merge-base --is-ancestor "$remote/zest" HEAD || git merge --no-edit "$remote/zest"

# nouvelle version = la plus haute connue (tags publiés, fichier) + 1
actuelle="$(sed -n 's/^[[:space:]]*"version": "\([0-9.]*\)".*/\1/p' "$conf" | head -1)"
nouvelle="$({ echo "$actuelle"; git tag -l 'v*' | sed 's/^v//'; } | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' \
  | awk -F. '{ if ($1>a || ($1==a && $2>b) || ($1==a && $2==b && $3>c)) { a=$1; b=$2; c=$3 } } END { print a "." b "." c+1 }')"
sed "s/\"version\": \"$actuelle\"/\"version\": \"$nouvelle\"/" "$conf" > "$conf.tmp" && mv "$conf.tmp" "$conf"
echo "Version $nouvelle"

git add -A
git commit -m "Cockpit $nouvelle" --quiet
git tag "v$nouvelle"
if ! git push --atomic "$remote" zest "refs/tags/v$nouvelle"; then
  # quelqu'un a publié pendant ce temps : on défait la version, le travail reste dans le dépôt
  git tag -d "v$nouvelle" > /dev/null
  git reset --soft HEAD~1
  sed "s/\"version\": \"$nouvelle\"/\"version\": \"$actuelle\"/" "$conf" > "$conf.tmp" && mv "$conf.tmp" "$conf"
  echo "Quelqu'un vient de publier en même temps : relance ./publier.sh"
  exit 1
fi
echo "Envoyé. GitHub fabrique Windows et Mac (environ 20 min) : https://github.com/gregbusinesse-cell/cockpit-rs/actions"
echo "Ensuite « Actualiser » sur chaque Cockpit."
