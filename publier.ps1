﻿# Publie une nouvelle version de Cockpit depuis un PC Windows. Le pendant Mac est publier.sh (même fonctionnement).
#   powershell -ExecutionPolicy Bypass -File publier.ps1
# Monte la version (0.2.22 -> 0.2.23), commit, pose le tag vX.Y.Z et pousse. GitHub fabrique alors l'installeur Windows
# et les DMG Mac (.github/workflows/publier.yml, environ 20 minutes) et crée la release avec latest.json.
# Tous les Cockpit (PC de Grégoire, de Noam, Mac d'Adam) la prennent au bouton « Actualiser », au démarrage ou dans les 30 min.
# Rien ne se compile ici, aucune clé n'est lue ici (elle est dans les secrets GitHub).
# Comme avant : tout ce qui est modifié dans le dépôt part avec la version (git add -A) : relire git status avant (dépôt public).
$ErrorActionPreference = "Stop"
$racine = $PSScriptRoot
$conf = Join-Path $racine "crates\app\tauri.conf.json"
Set-Location $racine

function git-ok { git @args; if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') a échoué" } }

# la remote du dépôt public (« greg » sur ce PC, « origin » sur un clone neuf)
$ligne = git remote -v | Select-String 'gregbusinesse-cell/cockpit-rs' | Select-Object -First 1
if (-not $ligne) { throw "Aucune remote vers gregbusinesse-cell/cockpit-rs" }
$remote = $ligne.ToString().Split()[0]
$branche = git rev-parse --abbrev-ref HEAD
if ($branche -ne "zest") { throw "Publier se fait depuis la branche zest (ici : $branche)" }

# reprendre ce que les autres ont publié (Mac d'Adam, autre session) avant de monter la version
git-ok fetch $remote zest --tags --quiet
git merge-base --is-ancestor "$remote/zest" HEAD
if ($LASTEXITCODE -ne 0) { git-ok merge --no-edit "$remote/zest" }

# nouvelle version = la plus haute connue (tags publiés, fichier) + 1
$json = Get-Content $conf -Raw -Encoding UTF8 | ConvertFrom-Json
$versions = @([version]$json.version) + @(git tag -l "v*" | ForEach-Object { try { [version]$_.Substring(1) } catch {} })
$haute = $versions | Sort-Object | Select-Object -Last 1
$nouvelle = "{0}.{1}.{2}" -f $haute.Major, $haute.Minor, ($haute.Build + 1)
$texte = (Get-Content $conf -Raw -Encoding UTF8) -replace ('"version": "' + [regex]::Escape($json.version) + '"'), ('"version": "' + $nouvelle + '"')
[IO.File]::WriteAllText($conf, $texte, (New-Object System.Text.UTF8Encoding $false))
Write-Host "Version $nouvelle"

git-ok add -A
git-ok commit -m "Cockpit $nouvelle" --quiet
git-ok tag "v$nouvelle"
git push --atomic $remote zest "refs/tags/v$nouvelle"
if ($LASTEXITCODE -ne 0) {
  # quelqu'un a publié pendant ce temps : on défait la version, le travail reste dans le dépôt
  git tag -d "v$nouvelle" | Out-Null
  git reset --soft HEAD~1
  $texte = (Get-Content $conf -Raw -Encoding UTF8) -replace ('"version": "' + [regex]::Escape($nouvelle) + '"'), ('"version": "' + $json.version + '"')
  [IO.File]::WriteAllText($conf, $texte, (New-Object System.Text.UTF8Encoding $false))
  throw "Quelqu'un vient de publier en même temps : relance publier.ps1."
}
Write-Host "Envoyé. GitHub fabrique Windows et Mac (environ 20 min) : https://github.com/gregbusinesse-cell/cockpit-rs/actions"
Write-Host "Ensuite « Actualiser » sur chaque Cockpit. Lien d'installation PC : https://github.com/gregbusinesse-cell/cockpit-rs/releases/latest/download/Cockpit-setup.exe"
