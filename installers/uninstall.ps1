# Désinstalle complètement Hamsteria : Lanppart3 (le jeu redevient l'original).
# Appelé par le bouton « Désinstaller le mod » de Hamsteria Lanppart3.exe ; utilisable aussi à la main.
# Sans -GameDir : utilise le dossier du jeu mémorisé à l'installation (game_dir dans speedrun_race.cfg).
#
# PRUDENCE : on ne supprime QUE des éléments nommés explicitement, créés par notre mod ou par le
# Godot Mod Loader. Sauvegarde du jeu, options, logs du jeu, caches et fichiers Steam ne sont pas touchés.
# Les dossiers partagés (addons, godot, mods, logs) ne sont retirés que s'ils sont vides.
param(
	[string]$GameDir
)
$ErrorActionPreference = "Stop"

$userData = Join-Path $env:APPDATA "Godot\app_userdata\HamsteriaDemo"
$raceCfgPath = Join-Path $userData "speedrun_race.cfg"
$localDir = Join-Path $env:LOCALAPPDATA "HamsteriaLanppart3"
$desktopShortcut = Join-Path ([Environment]::GetFolderPath("Desktop")) "Hamsteria Lanppart3.lnk"

if (Get-Process HamsteriaDemo -ErrorAction SilentlyContinue) { throw "Hamsteria Demo est lancé : ferme le jeu avant de désinstaller." }

if (-not $GameDir -and (Test-Path $raceCfgPath)) {
	$line = Get-Content $raceCfgPath -Encoding UTF8 | Where-Object { $_ -like "game_dir=*" } | Select-Object -First 1
	# Chemin enregistré avec des « / » (le jeu réécrit ce fichier et interprète « \ » comme un échappement).
	if ($line -match '^game_dir="(.*)"$') { $GameDir = $matches[1].Replace('\\', '\').Replace('/', '\') }
}
if (-not $GameDir -or -not (Test-Path (Join-Path $GameDir "HamsteriaDemo.exe"))) {
	throw "Dossier de Hamsteria Demo inconnu : passe -GameDir `"...\Hamsteria Demo`"."
}

# Ne pas garder un dossier à supprimer comme dossier courant.
Set-Location $env:TEMP
[IO.Directory]::SetCurrentDirectory($env:TEMP)

function Remove-Known($path) {
	if (Test-Path -LiteralPath $path) {
		Remove-Item -LiteralPath $path -Recurse -Force
		Write-Host "Supprimé : $path"
	}
}

function Remove-IfEmpty($dir) {
	if ((Test-Path -LiteralPath $dir) -and -not (Get-ChildItem -LiteralPath $dir -Force | Select-Object -First 1)) {
		Remove-Item -LiteralPath $dir -Force
		Write-Host "Supprimé (vide) : $dir"
	}
}

# 1. Dossier du jeu
$override = Join-Path $GameDir "override.cfg"
if (Test-Path -LiteralPath $override) {
	if ((Get-Content -LiteralPath $override -Raw) -match "ModLoader") { Remove-Known $override }
	else { Write-Warning "override.cfg ne vient pas de notre mod : conservé ($override)" }
}
Remove-Known (Join-Path $GameDir "override.lanppart.cfg")
Remove-Known (Join-Path $GameDir "addons\mod_loader")
Remove-Known (Join-Path $GameDir "addons\JSON_Schema_Validator")
Remove-IfEmpty (Join-Path $GameDir "addons")
foreach ($file in "global_script_class_cache.cfg", "extension_list.cfg", "uid_cache.bin") {
	Remove-Known (Join-Path $GameDir "godot\$file")
}
Remove-IfEmpty (Join-Path $GameDir "godot")
Remove-Known (Join-Path $GameDir "mods\Maxime-SpeedrunTimer.zip")
Remove-IfEmpty (Join-Path $GameDir "mods")
Remove-Known (Join-Path $GameDir "mod-hooks.zip")
Remove-Known (Join-Path $GameDir "hamsteria_lanppart.cfg")

# 2. Données utilisateur du jeu (%APPDATA%) : uniquement les fichiers du mod et du Mod Loader
Remove-Known (Join-Path $userData "speedrun_race.cfg")
Remove-Known (Join-Path $userData "mod_loader_cache.json")
Remove-Known (Join-Path $userData "mod_user_profiles.json")
Remove-Known (Join-Path $userData "mod_configs")
$logs = Join-Path $userData "logs"
if (Test-Path -LiteralPath $logs) {
	Get-ChildItem -LiteralPath $logs -File -Filter "modloader*.log" | ForEach-Object { Remove-Known $_.FullName }
}

# 3. Icône du bureau (seulement si elle pointe vers notre dossier) et dossier du lanceur (%LOCALAPPDATA%)
if (Test-Path -LiteralPath $desktopShortcut) {
	$target = (New-Object -ComObject WScript.Shell).CreateShortcut($desktopShortcut).TargetPath
	if ($target -like "$localDir\*") { Remove-Known $desktopShortcut }
	else { Write-Warning "Icône du bureau conservée : elle ne pointe pas vers $localDir" }
}
try {
	Remove-Known $localDir
} catch {
	# Un fichier encore ouvert (lanceur en cours) : le reste sera nettoyé au prochain lancement.
	Write-Warning "Dossier $localDir pas entièrement supprimé : $($_.Exception.Message)"
}

Write-Host "Désinstallation terminée."
