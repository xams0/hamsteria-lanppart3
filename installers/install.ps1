# Installe le Godot Mod Loader (7.0.1) + le mod SpeedrunTimer dans Hamsteria Demo.
# Installation légère via override.cfg : aucun fichier du jeu n'est modifié.
# Appelé automatiquement par Hamsteria Lanppart3.exe ; utilisable aussi à la main :
# Usage : powershell -ExecutionPolicy Bypass -File installers\install.ps1 [-GameDir "D:\...\Hamsteria Demo"]
#                                                               [-Server "192.168.1.10:24680"] [-PlayerName "Pseudo"]
#   -Server     : adresse du serveur de course ("none" pour revenir au mode solo). Sans ce paramètre, la config existante est conservée.
#   -PlayerName : nom affiché dans le classement (par défaut : pseudo Steam).
#   Sans -GameDir : dossier du jeu mémorisé par le lanceur (game_dir dans speedrun_race.cfg).
#   -Activate   : active le mod pour le PROCHAIN lancement du jeu seulement (ce que fait le lanceur).
#                 Sans lui, le jeu lancé depuis Steam reste l'original.
param(
	[string]$GameDir,
	[string]$Server,
	[string]$PlayerName,
	[switch]$Activate
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

# Dossier Hamsteria (parent de installers\) : contient ModLoader\ et mods-unpacked\
$root = Split-Path $PSScriptRoot -Parent

$raceCfgPath = Join-Path $env:APPDATA "Godot\app_userdata\HamsteriaDemo\speedrun_race.cfg"
if (-not $GameDir -and (Test-Path $raceCfgPath)) {
	$line = Get-Content $raceCfgPath -Encoding UTF8 | Where-Object { $_ -like "game_dir=*" } | Select-Object -First 1
	# Chemin enregistré avec des « / » (le jeu réécrit ce fichier et interprète « \ » comme un échappement).
	if ($line -match '^game_dir="(.*)"$') { $GameDir = $matches[1].Replace('\\', '\').Replace('/', '\') }
}
if (-not $GameDir) { throw "Dossier de Hamsteria Demo inconnu : passe -GameDir `"...\Hamsteria Demo`" (ou lance Hamsteria Lanppart3.exe)." }
$pckPath = Join-Path $GameDir "HamsteriaDemo.pck"
if (-not (Test-Path $pckPath)) { throw "PCK introuvable : $pckPath" }

# 1. Mod Loader -> <jeu>\addons
Write-Host "Copie du Mod Loader..."
Copy-Item (Join-Path $root "ModLoader\addons") $GameDir -Recurse -Force

# 2. Fichiers de projet (.godot) extraits du PCK -> <jeu>\godot
#    override.cfg désactive le dossier caché ".godot" : le jeu lit alors res://godot/,
#    où l'on ajoute les classes globales du Mod Loader.
Write-Host "Extraction des fichiers de projet depuis le PCK..."
$godotDir = Join-Path $GameDir "godot"
New-Item -ItemType Directory -Force $godotDir | Out-Null
$wanted = @{
	".godot/global_script_class_cache.cfg" = $null
	".godot/extension_list.cfg"            = $null
	".godot/uid_cache.bin"                 = $null
}
$fs = [IO.File]::OpenRead($pckPath)
try {
	$br = New-Object IO.BinaryReader($fs)
	if ([Text.Encoding]::ASCII.GetString($br.ReadBytes(4)) -ne "GDPC") { throw "Format PCK inattendu" }
	$packVersion = $br.ReadUInt32()
	if ($packVersion -ne 3) { throw "Version de PCK non supportée : $packVersion" }
	$br.ReadBytes(12) | Out-Null           # version du moteur
	$flags = $br.ReadUInt32()
	if ($flags -band 1) { throw "Le répertoire du PCK est chiffré" }
	$fileBase = $br.ReadInt64()
	$dirOffset = $br.ReadInt64()
	$fs.Seek($dirOffset, 0) | Out-Null
	$count = $br.ReadUInt32()
	$entries = @{}
	for ($i = 0; $i -lt $count; $i++) {
		$len = $br.ReadUInt32()
		$path = [Text.Encoding]::UTF8.GetString($br.ReadBytes($len)).TrimEnd([char]0)
		$ofs = $br.ReadInt64(); $size = $br.ReadInt64(); $br.ReadBytes(16) | Out-Null; $br.ReadUInt32() | Out-Null
		if ($wanted.ContainsKey($path)) { $entries[$path] = @(($ofs + $fileBase), $size) }
	}
	foreach ($path in @($wanted.Keys)) {
		if (-not $entries.ContainsKey($path)) { throw "Fichier absent du PCK : $path" }
		$fs.Seek($entries[$path][0], 0) | Out-Null
		$wanted[$path] = $br.ReadBytes([int]$entries[$path][1])
	}
} finally { $fs.Close() }

[IO.File]::WriteAllBytes((Join-Path $godotDir "extension_list.cfg"), $wanted[".godot/extension_list.cfg"])
[IO.File]::WriteAllBytes((Join-Path $godotDir "uid_cache.bin"), $wanted[".godot/uid_cache.bin"])

# Fusion des classes globales : Mod Loader + jeu
$gameClasses = [Text.Encoding]::UTF8.GetString($wanted[".godot/global_script_class_cache.cfg"]).Trim()
$mlClasses = [IO.File]::ReadAllText((Join-Path $root "ModLoader\addons\mod_loader\setup\global_script_class_cache_mod_loader.cfg")).Trim()
$gameBody = $gameClasses -replace '(?s)^list=(Array\[Dictionary\]\()?\[', '' -replace '(?s)\]\)?$', ''
$mlBody = $mlClasses -replace '(?s)^list=(Array\[Dictionary\]\()?\[', '' -replace '(?s)\]\)?$', ''
# Godot 4.4+ ignore les entrées sans "is_abstract"/"is_tool" (absentes du cache du Mod Loader 7.0.1)
$mlBody = [regex]::Replace($mlBody, '"language": &"GDScript",\s*"path": "res://([^"]+)"', {
	param($m)
	$scriptFile = Join-Path (Join-Path $root "ModLoader") $m.Groups[1].Value.Replace("/", "\")
	$isTool = (Test-Path $scriptFile) -and ((Get-Content $scriptFile -TotalCount 5) -match '^@tool')
	"`"is_abstract`": false,`n`"is_tool`": $($isTool.ToString().ToLower()),`n" + $m.Value
})
$combined = "list=[" + $mlBody.Trim() + ", " + $gameBody.Trim() + "]`n"
[IO.File]::WriteAllText((Join-Path $godotDir "global_script_class_cache.cfg"), $combined, (New-Object Text.UTF8Encoding($false)))

# 3. override.lanppart.cfg (v1.2) : modèle de override.cfg, inactif sous ce nom.
#    Le mod n'est actif QUE si le jeu est lancé par Hamsteria Lanppart3.exe : le lanceur copie ce
#    modèle en override.cfg juste avant de lancer le jeu, et le mod le supprime dès son démarrage
#    (Godot ne le lit qu'à l'ouverture). Lancé depuis Steam, le jeu reste donc l'original.
Write-Host "Écriture de override.lanppart.cfg..."
$override = @'
[application]

config/use_hidden_project_data_directory=false

[autoload]

ModLoaderStore="*res://addons/mod_loader/mod_loader_store.gd"
ModLoader="*res://addons/mod_loader/mod_loader.gd"
'@
[IO.File]::WriteAllText((Join-Path $GameDir "override.lanppart.cfg"), $override, (New-Object Text.UTF8Encoding($false)))
# override.cfg permanent laissé par la v1.0 (mod actif même lancé depuis Steam) : retiré.
$activeOverride = Join-Path $GameDir "override.cfg"
if ((Test-Path $activeOverride) -and ((Get-Content $activeOverride -Raw) -match "ModLoader")) {
	Remove-Item $activeOverride -Force
}
if ($Activate) {
	Copy-Item (Join-Path $GameDir "override.lanppart.cfg") $activeOverride -Force
	Write-Host "Mod activé pour le prochain lancement du jeu."
}

# 4. Mod zippé -> <jeu>\mods
Write-Host "Empaquetage du mod..."
$modsDir = Join-Path $GameDir "mods"
New-Item -ItemType Directory -Force $modsDir | Out-Null
foreach ($modDir in Get-ChildItem (Join-Path $root "mods-unpacked") -Directory) {
	$zipPath = Join-Path $modsDir ($modDir.Name + ".zip")
	if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
	$zip = [IO.Compression.ZipFile]::Open($zipPath, "Create")
	try {
		foreach ($file in Get-ChildItem $modDir.FullName -Recurse -File) {
			# Chemins avec "/" obligatoires pour le ZIPReader de Godot
			$rel = "mods-unpacked/" + $modDir.Name + "/" + $file.FullName.Substring($modDir.FullName.Length + 1).Replace("\", "/")
			[IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file.FullName, $rel) | Out-Null
		}
	} finally { $zip.Dispose() }
	Write-Host "  -> $zipPath"
}

# 5. Config du mode course (user://speedrun_race.cfg)
if ($PSBoundParameters.ContainsKey("Server") -or $PSBoundParameters.ContainsKey("PlayerName")) {
	$userDir = Join-Path $env:APPDATA "Godot\app_userdata\HamsteriaDemo"
	New-Item -ItemType Directory -Force $userDir | Out-Null
	$cfgPath = Join-Path $userDir "speedrun_race.cfg"
	$current = @{ server = ""; name = ""; id = ""; game_dir = "" }
	if (Test-Path $cfgPath) {
		foreach ($line in Get-Content $cfgPath -Encoding UTF8) {
			if ($line -match '^(server|name|id|game_dir)="(.*)"$') { $current[$matches[1]] = $matches[2] }
		}
	}
	if ($PSBoundParameters.ContainsKey("Server")) { $current.server = if ($Server -eq "none") { "" } else { $Server } }
	if ($PSBoundParameters.ContainsKey("PlayerName")) { $current.name = $PlayerName -replace '"', '' }
	$cfg = "[race]`n`nserver=`"$($current.server)`"`nname=`"$($current.name)`"`n"
	if ($current.id) { $cfg += "id=`"$($current.id)`"`n" }
	if ($current.game_dir) { $cfg += "game_dir=`"$($current.game_dir.Replace('\', '/'))`"`n" }
	[IO.File]::WriteAllText($cfgPath, $cfg, (New-Object Text.UTF8Encoding($false)))
	if ($current.server) { Write-Host "Mode course : serveur $($current.server)" } else { Write-Host "Mode solo (aucun serveur)" }
}

Write-Host "Installation terminée. Lance le jeu avec Hamsteria Lanppart3.exe (depuis Steam, le jeu reste l'original)."
