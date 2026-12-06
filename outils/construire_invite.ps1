# Construit l'installeur privé « invité Zest » : l'accès en lecture est dans le binaire (docs/sources/equipe.md).
# À ne donner qu'aux personnes prévues : jamais dans git ni dans une release.
#   powershell -ExecutionPolicy Bypass -File outils\construire_invite.ps1
$ErrorActionPreference = "Stop"
$racine = Split-Path $PSScriptRoot -Parent
$fichier = Join-Path $env:USERPROFILE ".cockpit-cles\invite-zest.jeton"
if (-not (Test-Path $fichier)) {
  $octets = New-Object byte[] 32
  [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($octets)
  [IO.File]::WriteAllText($fichier, [Convert]::ToBase64String($octets).TrimEnd("=").Replace("+", "-").Replace("/", "_"))
}
$jeton = [IO.File]::ReadAllText($fichier).Trim()
$sha = [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($jeton))
$empreinte = -join ($sha | ForEach-Object { $_.ToString("x2") })
Write-Host "Empreinte à connaître du serveur :"
Write-Host "  insert into cockpit_stats.jeton_invite (empreinte, libelle) values ('$empreinte', 'installeur invite Zest') on conflict do nothing;"

# un dossier de compilation à part : rien de ce build ne se retrouve dans celui des releases
$cible = Join-Path $env:LOCALAPPDATA "cockpit-invite-build"
$sansSignature = Join-Path $cible "sans-signature.json"
New-Item -ItemType Directory -Force $cible | Out-Null
[IO.File]::WriteAllText($sansSignature, '{"bundle":{"createUpdaterArtifacts":false}}')
$vcvars = "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat"
$env:COCKPIT_JETON_INVITE = $jeton
$env:CARGO_TARGET_DIR = $cible
try {
  cmd /c "`"$vcvars`" >nul && cd /d `"$racine\crates\app`" && cargo tauri build --bundles nsis --config `"$sansSignature`""
  if ($LASTEXITCODE -ne 0) { throw "compilation ratée" }
} finally {
  Remove-Item Env:COCKPIT_JETON_INVITE, Env:CARGO_TARGET_DIR -ErrorAction SilentlyContinue
}
$version = (Get-Content (Join-Path $racine "crates\app\tauri.conf.json") -Raw -Encoding UTF8 | ConvertFrom-Json).version
$copie = Join-Path ([Environment]::GetFolderPath("Desktop")) "Cockpit-Zest-invite-setup.exe"
Copy-Item (Join-Path $cible "release\bundle\nsis\Cockpit_${version}_x64-setup.exe") $copie -Force
Write-Host "Installeur privé : $copie"
