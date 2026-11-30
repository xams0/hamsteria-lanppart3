# Lanceur Hamsteria : Lanppart3. Menu : « Jeu avec Timer » (le jeu propose lui-même solo / coop)
# ou « Compétition officielle » : adresse du serveur + pseudo, test du serveur (10 essais),
# config du mod écrite, puis lancement du jeu via Steam. Bouton « Désinstaller le mod ».
# Serveur injoignable -> Jeu avec Timer (chrono lancé au bouton Start).
# Ouvert par « Hamsteria Lanppart3.exe », qui passe son propre chemin (-ExePath) pour l'icône du bureau.
param(
	[string]$ExePath = ""
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -Namespace Native -Name Dpi -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();'
[Native.Dpi]::SetProcessDPIAware() | Out-Null
[Windows.Forms.Application]::EnableVisualStyles()

$AppId = 4440600
$DefaultPort = 24680
$MaxAttempts = 10
$Root = Split-Path $PSScriptRoot -Parent
$InstallersDir = Join-Path $Root "installers"
# Config du mod (dans les données utilisateur du jeu) : le lanceur y retient aussi le dossier du jeu (game_dir).
$CfgPath = Join-Path $env:APPDATA "Godot\app_userdata\HamsteriaDemo\speedrun_race.cfg"
# Mémoire du lanceur (IP serveur, pseudo) : créée dans le dossier natif du jeu, à côté de HamsteriaDemo.exe.
$MemoryFileName = "hamsteria_lanppart.cfg"
$IconPath = Join-Path $Root "ico\hamster.ico"
# Copie installée de l'exe (cible de l'icône du bureau) et raccourci.
$InstalledExe = Join-Path $env:LOCALAPPDATA "HamsteriaLanppart3\Hamsteria Lanppart3.exe"
$DesktopShortcut = Join-Path ([Environment]::GetFolderPath("Desktop")) "Hamsteria Lanppart3.lnk"

# ------------------------------------------------------------------ Jeu et installation du mod

function Test-GameDir($dir) {
	return [bool]$dir -and (Test-Path (Join-Path $dir "HamsteriaDemo.exe"))
}

function Find-GameDir {
	$libraries = @()
	$steam = (Get-ItemProperty "HKCU:\Software\Valve\Steam" -ErrorAction SilentlyContinue).SteamPath
	if ($steam) {
		$libraries += $steam
		$vdf = Join-Path $steam "steamapps\libraryfolders.vdf"
		if (Test-Path $vdf) {
			foreach ($m in [regex]::Matches((Get-Content $vdf -Raw), '"path"\s+"([^"]+)"')) {
				$libraries += $m.Groups[1].Value.Replace("\\", "\")
			}
		}
	}
	foreach ($lib in $libraries) {
		$dir = Join-Path $lib "steamapps\common\Hamsteria Demo"
		if (Test-GameDir $dir) { return $dir }
	}
	return $null
}

# v1.2 : le mod n'est actif que pour un lancement depuis ce lanceur. L'installation laisse un modèle
# inactif (override.lanppart.cfg) ; Enable-ModForLaunch le copie en override.cfg juste avant de lancer
# le jeu, et le mod supprime override.cfg dès son démarrage. Lancé depuis Steam : jeu original.
$OverrideTemplate = "override.lanppart.cfg"

function Test-OurOverride($gameDir) {
	$path = Join-Path $gameDir "override.cfg"
	return (Test-Path $path) -and ((Get-Content $path -Raw) -match "ModLoader")
}

function Enable-ModForLaunch($gameDir) {
	Copy-Item (Join-Path $gameDir $OverrideTemplate) (Join-Path $gameDir "override.cfg") -Force
}

# Activation restée en place (jeu jamais démarré, plantage avant le mod...) : retirée à l'ouverture
# du lanceur pour que Steam relance le jeu original. Jamais pendant que le jeu tourne.
function Disable-LeftoverActivation($gameDir) {
	if (-not $gameDir -or (Get-Process HamsteriaDemo -ErrorAction SilentlyContinue)) { return }
	if ((Test-Path (Join-Path $gameDir $OverrideTemplate)) -and (Test-OurOverride $gameDir)) {
		Remove-Item (Join-Path $gameDir "override.cfg") -Force -ErrorAction SilentlyContinue
	}
}

# Installe le mod s'il manque ou si ses sources sont plus récentes que le zip installé.
# Renvoie $true s'il vient d'être installé pour la première fois (il n'y avait pas de mod).
function Ensure-ModInstalled($gameDir) {
	$template = Join-Path $gameDir $OverrideTemplate
	$firstInstall = -not (Test-Path $template) -and -not (Test-OurOverride $gameDir)
	$zip = Join-Path $gameDir "mods\Maxime-SpeedrunTimer.zip"
	$needed = -not (Test-Path $template) -or -not (Test-Path $zip)
	if (-not $needed) {
		$newest = Get-ChildItem (Join-Path $Root "mods-unpacked") -Recurse -File | Sort-Object LastWriteTime | Select-Object -Last 1
		$needed = $newest.LastWriteTime -gt (Get-Item $zip).LastWriteTime
	}
	if ($needed) {
		& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $InstallersDir "install.ps1") -GameDir $gameDir | Out-Null
		if ($LASTEXITCODE -ne 0) { throw "L'installation du mod a échoué (installers\install.ps1)." }
	}
	return $firstInstall
}

# ------------------------------------------------------------------ Icône du bureau

# Garde la copie installée de l'exe à jour quand on lance une version plus récente (ou différente).
function Update-InstalledExe {
	if (-not $ExePath -or -not (Test-Path $InstalledExe) -or ($ExePath -eq $InstalledExe)) { return }
	try {
		if ((Get-FileHash $ExePath).Hash -ne (Get-FileHash $InstalledExe).Hash) {
			Copy-Item $ExePath $InstalledExe -Force
		}
	} catch {
		# Copie installée en cours d'utilisation : sans importance.
	}
}

# Proposée à la fin de la première installation : icône sur le bureau vers une copie installée
# de l'exe (le raccourci marche même si l'exe téléchargé est supprimé ensuite).
function Offer-DesktopShortcut {
	if (-not $ExePath) { return }
	if (Test-Path $DesktopShortcut) {
		# Icône déjà là et valide : rien à proposer. Cassée (cible disparue) : on propose de la remplacer.
		$target = (New-Object -ComObject WScript.Shell).CreateShortcut($DesktopShortcut).TargetPath
		if ($target -and (Test-Path $target)) { return }
	}
	$answer = [Windows.Forms.MessageBox]::Show($form,
		"Le mod est installé !`n`nAjouter une icône « Hamsteria Lanppart3 » sur le bureau ?",
		$AppTitle, "YesNo", "Question")
	if ($answer -ne [Windows.Forms.DialogResult]::Yes) { return }
	try {
		New-Item -ItemType Directory -Force (Split-Path $InstalledExe) | Out-Null
		if ($ExePath -ne $InstalledExe) { Copy-Item $ExePath $InstalledExe -Force }
		$shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($DesktopShortcut)
		$shortcut.TargetPath = $InstalledExe
		$shortcut.WorkingDirectory = Split-Path $InstalledExe
		$shortcut.IconLocation = "$InstalledExe,0"
		$shortcut.Description = $AppTitle
		$shortcut.Save()
	} catch {
		[void][Windows.Forms.MessageBox]::Show($form, "Impossible de créer l'icône du bureau :`n$($_.Exception.Message)", $AppTitle, "OK", "Warning")
	}
}

# ------------------------------------------------------------------ Config du mod (user://speedrun_race.cfg)

function Read-Config {
	$cfg = @{ server = ""; name = ""; id = ""; game_dir = "" }
	if (Test-Path $CfgPath) {
		foreach ($line in Get-Content $CfgPath -Encoding UTF8) {
			if ($line -match '^(server|name|id|game_dir)="(.*)"$') { $cfg[$matches[1]] = $matches[2] }
		}
	}
	# Chemin enregistré avec des « / » (voir Write-Config) ; « \\ » accepté aussi.
	$cfg.game_dir = $cfg.game_dir.Replace('\\', '\').Replace('/', '\')
	return $cfg
}

function Write-Config($cfg) {
	New-Item -ItemType Directory -Force (Split-Path $CfgPath) | Out-Null
	$text = "[race]`n`n"
	foreach ($key in "server", "name", "id", "game_dir") {
		if ($key -in "id", "game_dir" -and -not $cfg[$key]) { continue }
		$value = $cfg[$key]
		# Ce fichier est relu et réécrit par le jeu (ConfigFile de Godot), qui interprète « \ » comme un
		# échappement : le dossier du jeu est donc enregistré avec des « / » (acceptés par Windows).
		if ($key -eq "game_dir") { $value = $value.Replace('\', '/') }
		$text += "$key=`"$value`"`n"
	}
	[IO.File]::WriteAllText($CfgPath, $text, (New-Object Text.UTF8Encoding($false)))
}

# ------------------------------------------------------------------ Mémoire du lanceur (hamsteria_lanppart.cfg, dossier du jeu)

$MemoryKeys = "server", "name"

function Get-MemoryPath {
	if (Test-GameDir $script:gameDir) { return Join-Path $script:gameDir $MemoryFileName }
	return $null
}

function Read-Memory($path) {
	$memory = @{ server = ""; name = ""; game_dir = "" }
	if ($path -and (Test-Path $path)) {
		foreach ($line in Get-Content $path -Encoding UTF8) {
			if ($line -match '^\s*(server|name|game_dir)\s*=\s*"?(.*?)"?\s*$') { $memory[$matches[1]] = $matches[2] }
		}
	}
	return $memory
}

# Écrit la mémoire dans le dossier du jeu (rien tant que le dossier du jeu est inconnu).
function Save-Memory {
	$path = Get-MemoryPath
	if (-not $path) { return }
	$text = "[launcher]`r`n"
	foreach ($key in $MemoryKeys) { $text += "$key=`"$(([string]$memory[$key]).Trim() -replace '"', '')`"`r`n" }
	try {
		[IO.File]::WriteAllText($path, $text, (New-Object Text.UTF8Encoding($false)))
	} catch {
		# Dossier en lecture seule : on n'empêche pas le lancement pour autant.
	}
}

# ------------------------------------------------------------------ Test du serveur

function Split-Address($address) {
	$address = $address.Trim()
	$port = $DefaultPort
	$i = $address.LastIndexOf(":")
	if ($i -gt 0) {
		$port = [int]$address.Substring($i + 1)
		$address = $address.Substring(0, $i)
	}
	return @($address, $port)
}

# Renvoie le ping en ms si le serveur de course répond, sinon $null.
function Test-RaceServer($hostName, $port) {
	$client = New-Object Net.Sockets.TcpClient
	try {
		$async = $client.BeginConnect($hostName, $port, $null, $null)
		if (-not $async.AsyncWaitHandle.WaitOne(700)) { return $null }
		$client.EndConnect($async)
		$stream = $client.GetStream()
		$stream.ReadTimeout = 700
		$watch = [Diagnostics.Stopwatch]::StartNew()
		$bytes = [Text.Encoding]::UTF8.GetBytes("{`"t`":`"ping`",`"c`":0}`n")
		$stream.Write($bytes, 0, $bytes.Length)
		$line = (New-Object IO.StreamReader($stream)).ReadLine()
		if ($line -match '"t"\s*:\s*"pong"') { return $watch.ElapsedMilliseconds }
	} catch {
	} finally {
		$client.Close()
	}
	return $null
}

# ------------------------------------------------------------------ Thème « tout doux » : couleurs et hamsters

$AppTitle = "Hamsteria : Lanppart3"
$AppVersion = "1.2"

function Get-Color($hex, [int]$alpha = 255) {
	return [Drawing.Color]::FromArgb($alpha, [Drawing.ColorTranslator]::FromHtml($hex))
}

$C = @{
	Bg     = Get-Color "#FFF6EC"   # crème
	Panel  = Get-Color "#FFFFFF"   # cartes
	Hover  = Get-Color "#FFEBD6"   # carte survolée
	Line   = Get-Color "#F6E1CF"   # boutons secondaires, pastilles en attente
	Text   = Get-Color "#5A3E2B"   # brun chocolat
	Muted  = Get-Color "#9C7B64"
	Accent = Get-Color "#F4A259"   # caramel
	Warn   = Get-Color "#C46A12"   # texte d'avertissement (lisible sur crème)
	Good   = Get-Color "#4FA96A"
	Mint   = Get-Color "#8CCB9B"
	Bad    = Get-Color "#D64545"
	Border = Get-Color "#EBCFB6"
}

# Pelages : doré, blanc, caramel, gris
$Furs = @(
	@{ fur = "#F2B880"; belly = "#FFF3E0" },
	@{ fur = "#FFFDF9"; belly = "#FFF1E6" },
	@{ fur = "#D9A77A"; belly = "#F8E6D3" },
	@{ fur = "#C4BCB4"; belly = "#F4F0EC" }
)

# Petit hamster tout rond, centré en (cx, cy), de largeur s.
function Draw-Hamster($g, [float]$cx, [float]$cy, [float]$s, $look, [int]$alpha = 255) {
	$fur = New-Object Drawing.SolidBrush (Get-Color $look.fur $alpha)
	$belly = New-Object Drawing.SolidBrush (Get-Color $look.belly $alpha)
	$pink = New-Object Drawing.SolidBrush (Get-Color "#F7A8B8" $alpha)
	$blush = New-Object Drawing.SolidBrush (Get-Color "#FF9EB1" ([int]($alpha * 0.6)))
	$dark = New-Object Drawing.SolidBrush (Get-Color "#3B2A20" $alpha)
	$white = New-Object Drawing.SolidBrush (Get-Color "#FFFFFF" $alpha)
	$outline = New-Object Drawing.Pen((Get-Color "#A0714F" ([int]($alpha * 0.7))), [Math]::Max(1.0, $s * 0.035))
	$mouth = New-Object Drawing.Pen((Get-Color "#6B4A35" $alpha), [Math]::Max(1.0, $s * 0.03))
	$w = $s; $h = $s * 0.86

	# Oreilles
	$er = $s * 0.17
	foreach ($side in -1, 1) {
		$ex = $cx + $side * $s * 0.29; $ey = $cy - $h * 0.40
		$g.FillEllipse($fur, $ex - $er, $ey - $er, 2 * $er, 2 * $er)
		$g.DrawEllipse($outline, $ex - $er, $ey - $er, 2 * $er, 2 * $er)
		$g.FillEllipse($pink, $ex - $er * 0.55, $ey - $er * 0.55, $er * 1.1, $er * 1.1)
	}
	# Corps et ventre
	$g.FillEllipse($fur, $cx - $w / 2, $cy - $h / 2, $w, $h)
	$g.DrawEllipse($outline, $cx - $w / 2, $cy - $h / 2, $w, $h)
	$g.FillEllipse($belly, $cx - $w * 0.30, $cy - $h * 0.05, $w * 0.60, $h * 0.50)
	# Joues roses
	foreach ($side in -1, 1) {
		$g.FillEllipse($blush, $cx + $side * $w * 0.30 - $w * 0.09, $cy - $h * 0.04, $w * 0.18, $h * 0.13)
	}
	# Yeux brillants
	$eye = $s * 0.075
	foreach ($side in -1, 1) {
		$exx = $cx + $side * $s * 0.17; $eyy = $cy - $h * 0.15
		$g.FillEllipse($dark, $exx - $eye / 2, $eyy - $eye / 2, $eye, $eye)
		$g.FillEllipse($white, $exx - $eye * 0.05, $eyy - $eye * 0.4, $eye * 0.4, $eye * 0.4)
	}
	# Nez et bouche en « w »
	$g.FillEllipse($pink, $cx - $s * 0.035, $cy - $h * 0.06, $s * 0.07, $s * 0.05)
	$g.DrawArc($mouth, $cx - $s * 0.07, $cy - $h * 0.03, $s * 0.07, $s * 0.06, 0, 180)
	$g.DrawArc($mouth, $cx, $cy - $h * 0.03, $s * 0.07, $s * 0.06, 0, 180)
	# Petites pattes
	foreach ($side in -1, 1) {
		$g.FillEllipse($pink, $cx + $side * $s * 0.13 - $s * 0.06, $cy + $h * 0.36, $s * 0.12, $s * 0.08)
	}
	foreach ($item in $fur, $belly, $pink, $blush, $dark, $white, $outline, $mouth) { $item.Dispose() }
}

function Draw-Heart($g, [float]$x, [float]$y, [float]$size, $color) {
	$brush = New-Object Drawing.SolidBrush $color
	$r = $size / 4
	$g.FillEllipse($brush, $x, $y, 2 * $r, 2 * $r)
	$g.FillEllipse($brush, $x + 2 * $r, $y, 2 * $r, 2 * $r)
	$points = [Drawing.PointF[]]@(
		(New-Object Drawing.PointF(($x + $r * 0.15), ($y + $r * 1.35))),
		(New-Object Drawing.PointF(($x + $size - $r * 0.15), ($y + $r * 1.35))),
		(New-Object Drawing.PointF(($x + $size / 2), ($y + $size * 0.95)))
	)
	$g.FillPolygon($brush, $points)
	$brush.Dispose()
}

# Motif de fond : hamsters et cœurs très pâles, positions fixes (en proportion de la page).
$random = New-Object Random 3
$Decor = @(for ($i = 0; $i -lt 26; $i++) {
	@{
		x = $random.NextDouble(); y = $random.NextDouble()
		size = 22 + $random.Next(16)
		look = $Furs[$random.Next($Furs.Count)]
		heart = ($random.Next(3) -eq 0)
	}
})

function Paint-Pattern($control, $e) {
	$g = $e.Graphics
	$g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
	$scale = $control.ClientSize.Width / 480.0
	foreach ($d in $Decor) {
		$x = $d.x * $control.ClientSize.Width; $y = $d.y * $control.ClientSize.Height
		if ($d.heart) {
			Draw-Heart $g $x $y ($d.size * 0.5 * $scale) (Get-Color "#F7A8B8" 55)
		} else {
			Draw-Hamster $g $x $y ($d.size * $scale) $d.look 42
		}
	}
}

# Bandeau : dégradé pêche -> rose et une petite famille de hamsters.
function Paint-Header($control, $e) {
	$g = $e.Graphics
	$g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
	$rect = $control.ClientRectangle
	$gradient = New-Object Drawing.Drawing2D.LinearGradientBrush($rect, (Get-Color "#FFE3C4"), (Get-Color "#FFD0DA"), [float]0)
	$g.FillRectangle($gradient, $rect)
	$gradient.Dispose()
	$scale = $rect.Width / 480.0
	Draw-Heart $g (352 * $scale) (12 * $scale) (12 * $scale) (Get-Color "#FF8FA8" 170)
	Draw-Heart $g (452 * $scale) (18 * $scale) (9 * $scale) (Get-Color "#FF8FA8" 140)
	Draw-Hamster $g (385 * $scale) (58 * $scale) (40 * $scale) $Furs[1]
	Draw-Hamster $g (428 * $scale) (52 * $scale) (50 * $scale) $Furs[0]
	Draw-Hamster $g (462 * $scale) (66 * $scale) (30 * $scale) $Furs[2]
}

# Coins arrondis (recalculés à chaque redimensionnement, donc aussi après la mise à l'échelle DPI).
# Rayon et hauteur de référence gardés par contrôle : le rayon suit le facteur d'échelle.
$Rounding = @{}
function Set-Rounded($control, [int]$radius) {
	$Rounding[$control] = @{ radius = $radius; height = $control.Height }
	Apply-Rounded $control
	$control.Add_Resize({ Apply-Rounded $this })
}

function Apply-Rounded($control) {
	$info = $Rounding[$control]
	$r = [int]($info.radius * $control.Height / [Math]::Max(1, $info.height))
	$r = [Math]::Max(2, [Math]::Min($r, [int]($control.Height / 2)))
	$path = New-Object Drawing.Drawing2D.GraphicsPath
	$w = $control.Width; $h = $control.Height; $d = 2 * $r
	$path.AddArc(0, 0, $d, $d, 180, 90)
	$path.AddArc($w - $d - 1, 0, $d, $d, 270, 90)
	$path.AddArc($w - $d - 1, $h - $d - 1, $d, $d, 0, 90)
	$path.AddArc(0, $h - $d - 1, $d, $d, 90, 90)
	$path.CloseFigure()
	$control.Region = New-Object Drawing.Region $path
}


function Enable-DoubleBuffer($control) {
	$property = [Windows.Forms.Control].GetProperty("DoubleBuffered", [Reflection.BindingFlags]"Instance, NonPublic")
	$property.SetValue($control, $true, $null)
}

# ------------------------------------------------------------------ Contrôles

function New-Label($text, $x, $y, $size = 10, $color = $C.Muted, $style = "Regular", $font = "Segoe UI") {
	$label = New-Object Windows.Forms.Label
	$label.Text = $text
	$label.Location = New-Object Drawing.Point($x, $y)
	$label.AutoSize = $true
	$label.ForeColor = $color
	$label.BackColor = [Drawing.Color]::Transparent
	$label.Font = New-Object Drawing.Font($font, $size, [Drawing.FontStyle]$style)
	return $label
}

function New-Input($text, $y) {
	$box = New-Object Windows.Forms.TextBox
	$box.Text = $text
	$box.Location = New-Object Drawing.Point(28, $y)
	$box.Size = New-Object Drawing.Size(424, 32)
	$box.BorderStyle = "FixedSingle"
	$box.BackColor = $C.Panel
	$box.ForeColor = $C.Text
	$box.Font = New-Object Drawing.Font("Segoe UI", 13)
	return $box
}

function New-Button($text, $x, $y, $width, $back, $fore) {
	$button = New-Object Windows.Forms.Button
	$button.Text = $text
	$button.Location = New-Object Drawing.Point($x, $y)
	$button.Size = New-Object Drawing.Size($width, 44)
	$button.FlatStyle = "Flat"
	$button.FlatAppearance.BorderSize = 0
	# Un bouton par défaut (Entrée) dessine sinon un liseré noir en style plat.
	$button.FlatAppearance.BorderColor = $back
	$button.FlatAppearance.MouseOverBackColor = [Windows.Forms.ControlPaint]::Light($back, 0.3)
	$button.BackColor = $back
	$button.ForeColor = $fore
	$button.Font = New-Object Drawing.Font("Segoe UI", 11, [Drawing.FontStyle]::Bold)
	$button.Cursor = [Windows.Forms.Cursors]::Hand
	Set-Rounded $button 16
	return $button
}

function New-Page {
	$page = New-Object Windows.Forms.Panel
	$page.Location = New-Object Drawing.Point(0, 95)
	$page.Size = New-Object Drawing.Size(480, 425)
	$page.BackColor = $C.Bg
	$page.Visible = $false
	Enable-DoubleBuffer $page
	$page.Add_Paint({ Paint-Pattern $this $_ })
	$form.Controls.Add($page)
	return $page
}

function New-StatusLabel($y, $height = 70) {
	$label = New-Label "" 26 $y 10 $C.Muted
	$label.AutoSize = $false
	$label.Size = New-Object Drawing.Size(430, $height)
	return $label
}

# Carte cliquable du menu principal (Tag = mode ouvert au clic), avec un hamster à droite.
$CardInfo = @{}
function New-Card($mode, $title, $description, $y, $stripe, $look) {
	$card = New-Object Windows.Forms.Panel
	$card.Location = New-Object Drawing.Point(28, $y)
	$card.Size = New-Object Drawing.Size(424, 88)
	$card.BackColor = $C.Panel
	$card.Cursor = [Windows.Forms.Cursors]::Hand
	$card.Tag = $mode
	Enable-DoubleBuffer $card
	$CardInfo[$card] = @{ look = $look; stripe = $stripe }
	$card.Add_Paint({
		$info = $CardInfo[$this]
		$g = $_.Graphics
		$g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
		$scale = $this.ClientSize.Height / 88.0
		$brush = New-Object Drawing.SolidBrush $info.stripe
		$g.FillRectangle($brush, 0, 0, [int](7 * $scale), $this.ClientSize.Height)
		$brush.Dispose()
		Draw-Hamster $g ($this.ClientSize.Width - 42 * $scale) (46 * $scale) (52 * $scale) $info.look
	})
	Set-Rounded $card 18

	$titleLabel = New-Label $title 22 12 14 $C.Text "Bold"
	$descLabel = New-Label $description 23 46 9 $C.Muted
	$descLabel.AutoSize = $false
	$descLabel.Size = New-Object Drawing.Size(320, 38)
	foreach ($child in $titleLabel, $descLabel) {
		$child.Tag = $mode
		$child.Cursor = [Windows.Forms.Cursors]::Hand
		$child.Add_Click({ Open-Mode $this.Tag })
		$child.Add_MouseEnter({ $this.Parent.BackColor = $C.Hover })
		$child.Add_MouseLeave({ Reset-CardHover $this.Parent })
		$card.Controls.Add($child)
	}
	$card.Add_Click({ Open-Mode $this.Tag })
	$card.Add_MouseEnter({ $this.BackColor = $C.Hover })
	$card.Add_MouseLeave({ Reset-CardHover $this })
	return $card
}

function Reset-CardHover($card) {
	$inside = $card.ClientRectangle.Contains($card.PointToClient([Windows.Forms.Control]::MousePosition))
	if (-not $inside) { $card.BackColor = $C.Panel }
}

$cfg = Read-Config
# Ancienne mémoire, rangée à côté de l'exe : reprise puis déplacée dans le dossier du jeu.
$legacyMemoryPath = Join-Path $(if ($ExePath) { Split-Path $ExePath } else { $Root }) $MemoryFileName
$legacyMemory = Read-Memory $legacyMemoryPath
# Emplacement du jeu : celui mémorisé à l'installation, sinon recherche dans Steam.
# Introuvable -> demandé au premier lancement (Select-GameDir).
$gameDir = if (Test-GameDir $cfg.game_dir) { $cfg.game_dir }
	elseif (Test-GameDir $legacyMemory.game_dir) { $legacyMemory.game_dir }
	else { Find-GameDir }
$memory = Read-Memory (Get-MemoryPath)
if (Test-Path $legacyMemoryPath) {
	foreach ($key in $MemoryKeys) { if (-not $memory[$key]) { $memory[$key] = $legacyMemory[$key] } }
	if (Get-MemoryPath) {
		Save-Memory
		Remove-Item $legacyMemoryPath -ErrorAction SilentlyContinue
	}
}

$form = New-Object Windows.Forms.Form
$form.Text = $AppTitle
$form.AutoScaleDimensions = New-Object Drawing.SizeF(96, 96)
$form.AutoScaleMode = "Dpi"
$form.ClientSize = New-Object Drawing.Size(480, 520)
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = "FixedSingle"
$form.MaximizeBox = $false
$form.BackColor = $C.Bg
if (Test-Path $IconPath) {
	$form.Icon = New-Object Drawing.Icon($IconPath)
} elseif ($gameDir) {
	$form.Icon = [Drawing.Icon]::ExtractAssociatedIcon((Join-Path $gameDir "HamsteriaDemo.exe"))
}

# Bandeau
$header = New-Object Windows.Forms.Panel
$header.Location = New-Object Drawing.Point(0, 0)
$header.Size = New-Object Drawing.Size(480, 92)
Enable-DoubleBuffer $header
$header.Add_Paint({ Paint-Header $this $_ })
$titleMain = New-Label "Hamsteria" 24 10 22 $C.Text "Bold"
# « : Lanppart3 » collé juste après « Hamsteria », d'après la largeur réelle du texte.
$titleSub = New-Label ": Lanppart3" ($titleMain.Left + $titleMain.PreferredWidth - 4) 19 15 (Get-Color "#D9822B") "Bold"
$header.Controls.Add($titleSub)
$header.Controls.Add($titleMain)
$subtitle = New-Label "" 27 58 10 $C.Muted "Italic"
$header.Controls.Add($subtitle)
$version = New-Label "v$AppVersion" ($titleSub.Left + $titleSub.PreferredWidth + 2) 26 9 $C.Muted
$header.Controls.Add($version)
$form.Controls.Add($header)
$accentBar = New-Object Windows.Forms.Panel
$accentBar.Location = New-Object Drawing.Point(0, 92)
$accentBar.Size = New-Object Drawing.Size(480, 3)
$accentBar.BackColor = Get-Color "#F7B7A3"
$form.Controls.Add($accentBar)

# ------------------------------------------------------------------ Page : menu principal

$menuPage = New-Page
$cards = @(
	(New-Card "timer" "Jeu avec Timer" "Solo, coop locale ou coop en ligne Steam (au choix dans le menu du jeu), avec le chrono." 26 $C.Mint $Furs[0]),
	(New-Card "competition" "Compétition officielle" "Serveur Lanppart : départ synchronisé, classement en direct, règles de course." 128 $C.Accent $Furs[2])
)
foreach ($card in $cards) { $menuPage.Controls.Add($card) }
$menuStatus = New-StatusLabel 232 110
$menuPage.Controls.Add($menuStatus)
$menuUninstall = New-Button "Désinstaller le mod" 28 356 206 (Get-Color "#FBDADA") (Get-Color "#A83A3A")
$menuPage.Controls.Add($menuUninstall)
$menuQuit = New-Button "Quitter" 246 356 206 $C.Line $C.Text
$menuQuit.Add_Click({ $form.Close() })
$menuPage.Controls.Add($menuQuit)

# ------------------------------------------------------------------ Page : Jeu avec Timer (explications + lancement)

$infoPage = New-Page
$infoTitle = New-Label "" 26 18 14 $C.Text "Bold"
$infoBody = New-Label "" 26 56 10 $C.Text
$infoBody.AutoSize = $false
$infoBody.Size = New-Object Drawing.Size(430, 220)
$infoStatus = New-StatusLabel 282
$infoLaunch = New-Button "LANCER" 28 356 290 $C.Accent $C.Text
$infoBack = New-Button "← Retour" 330 356 122 $C.Line $C.Text
foreach ($control in $infoTitle, $infoBody, $infoStatus, $infoLaunch, $infoBack) { $infoPage.Controls.Add($control) }

$InfoTexts = @{
	timer = @{
		title = "Jeu avec Timer"
		body  = "Le jeu s'ouvre normalement : choisis ton mode dans son menu principal.`n`n" +
			"• Solo, ou coop locale à 2 sur le même hamster.`n" +
			"• Coop en ligne : un joueur héberge et invite l'autre via Steam, qui rejoint la partie.`n`n" +
			"• Le chrono démarre à 00:00.000 au lancement de la partie (chez chaque joueur qui a le mod), se met en pause avec le jeu et s'arrête à l'arrivée (OVNI).`n" +
			"• Temps de passage affichés à chaque checkpoint.`n" +
			"• F8 : afficher / masquer le chrono."
	}
}

# ------------------------------------------------------------------ Page : Compétition officielle

$competitionPage = New-Page
$competitionPage.Controls.Add((New-Label "Adresse IP du serveur Lanppart" 26 16 10 $C.Text "Bold"))
$serverBox = New-Input $memory.server 40
$competitionPage.Controls.Add($serverBox)
$competitionPage.Controls.Add((New-Label "ex : 192.168.1.16  ou  192.168.1.16:24680" 26 76 9))
$competitionPage.Controls.Add((New-Label "Pseudo" 26 106 10 $C.Text "Bold"))
$nameBox = New-Input $memory.name 130
$nameBox.MaxLength = 32
$competitionPage.Controls.Add($nameBox)
$rules = New-Label "Règles : départ synchronisé par l'admin · temps limite · téléportation aux checkpoints désactivée · temps envoyés au serveur." 26 170 9 $C.Muted
$rules.AutoSize = $false
$rules.Size = New-Object Drawing.Size(430, 36)
$competitionPage.Controls.Add($rules)

# Essais de connexion : 10 pastilles rondes
$dots = @()
for ($i = 0; $i -lt $MaxAttempts; $i++) {
	$dot = New-Object Windows.Forms.Panel
	$dot.Location = New-Object Drawing.Point((37 + $i * 43), 214)
	$dot.Size = New-Object Drawing.Size(16, 16)
	$dot.BackColor = $C.Line
	Set-Rounded $dot 8
	$competitionPage.Controls.Add($dot)
	$dots += $dot
}
$competitionStatus = New-StatusLabel 238 90
$competitionLaunch = New-Button "LANCER" 28 356 290 $C.Accent $C.Text
$competitionBack = New-Button "← Retour" 330 356 122 $C.Line $C.Text
foreach ($control in $competitionStatus, $competitionLaunch, $competitionBack) { $competitionPage.Controls.Add($control) }

# ------------------------------------------------------------------ Navigation

$ui = @{ mode = ""; status = $menuStatus; busy = $false; uninstalled = $false }

function Set-Status($text, $color = $C.Muted) {
	$ui.status.Text = $text
	$ui.status.ForeColor = $color
	$form.Refresh()
}

function Show-Page($page, $title, $accept, $cancel) {
	foreach ($p in $menuPage, $infoPage, $competitionPage) { $p.Visible = ($p -eq $page) }
	$subtitle.Text = $title
	$form.AcceptButton = $accept
	$form.CancelButton = $cancel
}

function Show-Menu {
	$ui.mode = ""
	$ui.status = $menuStatus
	Show-Page $menuPage "Choisis ton mode de jeu" $null $menuQuit
}

function Open-Mode($mode) {
	if ($ui.busy) { return }
	$ui.mode = $mode
	if ($mode -eq "competition") {
		$ui.status = $competitionStatus
		foreach ($dot in $dots) { $dot.BackColor = $C.Line }
		Set-Status ""
		Show-Page $competitionPage "Compétition officielle - Serveur Lanppart" $competitionLaunch $competitionBack
		if ($serverBox.Text) { $nameBox.Focus() } else { $serverBox.Focus() }
	} else {
		$ui.status = $infoStatus
		$infoTitle.Text = $InfoTexts[$mode].title
		$infoBody.Text = $InfoTexts[$mode].body
		Set-Status ""
		Show-Page $infoPage $InfoTexts[$mode].title $infoLaunch $infoBack
		$infoLaunch.Focus()
	}
}

function Set-Busy($busy) {
	$ui.busy = $busy
	foreach ($control in $infoLaunch, $infoBack, $competitionLaunch, $competitionBack, $serverBox, $nameBox, $menuUninstall) {
		$control.Enabled = -not $busy
	}
}

# ------------------------------------------------------------------ Emplacement du jeu

# Demande le dossier du jeu (seulement si la recherche automatique a échoué).
function Select-GameDir {
	$dialog = New-Object Windows.Forms.FolderBrowserDialog
	$dialog.Description = "Où est installé Hamsteria Demo ? Choisis le dossier qui contient HamsteriaDemo.exe (souvent ...\steamapps\common\Hamsteria Demo)."
	$dialog.ShowNewFolderButton = $false
	while ($dialog.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK) {
		if (Test-GameDir $dialog.SelectedPath) { return $dialog.SelectedPath }
		[void][Windows.Forms.MessageBox]::Show($form,
			"HamsteriaDemo.exe est introuvable dans ce dossier.`nChoisis le dossier « Hamsteria Demo » de ta bibliothèque Steam.",
			$AppTitle, "OK", "Warning")
	}
	return $null
}

# ------------------------------------------------------------------ Lancement

$state = @{ attempt = 0; host = ""; port = 0 }
$timer = New-Object Windows.Forms.Timer
$timer.Interval = 1000

function Test-ModInstalled {
	return (Test-GameDir $script:gameDir) -and (Test-Path (Join-Path $script:gameDir $OverrideTemplate)) -and
		(Test-Path (Join-Path $script:gameDir "mods\Maxime-SpeedrunTimer.zip"))
}

# Installe (ou met à jour) le mod. Demande le dossier du jeu s'il est introuvable.
# Laisse l'interface occupée en cas de succès (l'appelant décide). Renvoie $false en cas d'échec.
function Install-Mod {
	if (-not (Test-GameDir $script:gameDir)) {
		Set-Status "Hamsteria Demo introuvable automatiquement : indique son dossier." $C.Warn
		$script:gameDir = Select-GameDir
		if (-not $script:gameDir) {
			Set-Status "Installation annulée : dossier du jeu non indiqué." $C.Bad
			return $false
		}
	}
	Set-Busy $true
	try {
		Set-Status "Installation du mod dans :`n$($script:gameDir)"
		$firstInstall = Ensure-ModInstalled $script:gameDir
		# Mémorisé : les prochains lancements et le désinstalleur sauront où est le jeu,
		# et la mémoire du lanceur (IP, pseudo) est créée dans le dossier du jeu.
		$cfg.game_dir = $script:gameDir
		Write-Config $cfg
		Save-Memory
		if (Test-Path $legacyMemoryPath) { Remove-Item $legacyMemoryPath -ErrorAction SilentlyContinue }
		Update-ModButton
		if ($firstInstall) { Offer-DesktopShortcut }
	} catch {
		Set-Status $_.Exception.Message $C.Bad
		Set-Busy $false
		return $false
	}
	return $true
}

# Vérifications communes à tous les modes. Renvoie $false si on ne peut pas lancer.
function Prepare-Launch {
	if (Get-Process HamsteriaDemo -ErrorAction SilentlyContinue) {
		Set-Status "Le jeu est déjà lancé : ferme-le d'abord." $C.Bad
		return $false
	}
	return Install-Mod
}

function Start-Game($server) {
	$cfg.server = $server
	if ($ui.mode -eq "competition") { $cfg.name = ($nameBox.Text.Trim() -replace '["\\]', '') }
	Write-Config $cfg
	try {
		Enable-ModForLaunch $script:gameDir
	} catch {
		Set-Status "Impossible d'activer le mod : $($_.Exception.Message)" $C.Bad
		Set-Busy $false
		return
	}
	Start-Process "steam://rungameid/$AppId"
	$closeTimer = New-Object Windows.Forms.Timer
	$closeTimer.Interval = 2500
	$closeTimer.Add_Tick({ $form.Close() })
	$closeTimer.Start()
}

$infoLaunch.Add_Click({
	if (-not (Prepare-Launch)) { return }
	Set-Status "Lancement du jeu ($($InfoTexts[$ui.mode].title))..." $C.Good
	Start-Game ""
})

$timer.Add_Tick({
	$i = $state.attempt
	$dots[$i].BackColor = $C.Accent
	Set-Status "Connexion à $($state.host):$($state.port)...  essai $($i + 1) / $MaxAttempts"
	$ping = Test-RaceServer $state.host $state.port
	if ($null -ne $ping) {
		$timer.Stop()
		foreach ($dot in $dots) { $dot.BackColor = $C.Good }
		Set-Status "Serveur trouvé (ping $ping ms).`nCompétition : lancement du jeu..." $C.Good
		Start-Game "$($state.host):$($state.port)"
		return
	}
	$dots[$i].BackColor = $C.Bad
	$state.attempt++
	if ($state.attempt -ge $MaxAttempts) {
		$timer.Stop()
		Set-Status "Aucune réponse du serveur après $MaxAttempts essais.`nLancement en Jeu avec Timer : le chrono démarrera à 00:00.000 au bouton Start." $C.Warn
		Start-Game ""
	}
})

$competitionLaunch.Add_Click({
	if ($serverBox.Text.Trim() -eq "") {
		Set-Status "Entre l'adresse du serveur Lanppart." $C.Bad
		$serverBox.Focus()
		return
	}
	if ($nameBox.Text.Trim() -eq "") {
		Set-Status "Entre ton pseudo." $C.Bad
		$nameBox.Focus()
		return
	}
	try {
		$address = Split-Address $serverBox.Text
	} catch {
		Set-Status "Adresse invalide." $C.Bad
		return
	}
	Remember-Fields
	if (-not (Prepare-Launch)) { return }
	foreach ($dot in $dots) { $dot.BackColor = $C.Line }
	$state.host = $address[0]
	$state.port = $address[1]
	$state.attempt = 0
	$timer.Start()
})

# ------------------------------------------------------------------ Installation / désinstallation (menu)

# Bouton du menu : « Installer le mod » (vert) tant que le mod n'est pas installé, sinon « Désinstaller le mod ».
function Update-ModButton {
	if (Test-ModInstalled) {
		$menuUninstall.Text = "Désinstaller le mod"
		$back = Get-Color "#FBDADA"; $fore = Get-Color "#A83A3A"
	} else {
		$menuUninstall.Text = "Installer le mod"
		$back = $C.Mint; $fore = $C.Text
	}
	$menuUninstall.BackColor = $back
	$menuUninstall.ForeColor = $fore
	$menuUninstall.FlatAppearance.BorderColor = $back
	$menuUninstall.FlatAppearance.MouseOverBackColor = [Windows.Forms.ControlPaint]::Light($back, 0.3)
}

function Install-FromMenu {
	$ui.status = $menuStatus
	if (Get-Process HamsteriaDemo -ErrorAction SilentlyContinue) {
		Set-Status "Le jeu est lancé : ferme-le avant d'installer le mod." $C.Bad
		return
	}
	if (Install-Mod) {
		Set-Status "Hamsteria : Lanppart3 est installé !`nChoisis ton mode de jeu pour lancer une partie." $C.Good
	}
	Set-Busy $false
}

$menuUninstall.Add_Click({
	if (Test-ModInstalled) { Uninstall-Mod } else { Install-FromMenu }
})

function Uninstall-Mod {
	$ui.status = $menuStatus
	if (Get-Process HamsteriaDemo -ErrorAction SilentlyContinue) {
		Set-Status "Le jeu est lancé : ferme-le avant de désinstaller le mod." $C.Bad
		return
	}
	# Le désinstalleur utilise le dossier où le mod a été installé (mémorisé), sinon celui trouvé dans Steam.
	$dir = $script:gameDir
	if (-not (Test-GameDir $dir)) {
		Set-Status "Dossier du jeu inconnu : le mod n'a pas été installé depuis ce lanceur." $C.Muted
		return
	}
	$answer = [Windows.Forms.MessageBox]::Show($form,
		"Désinstaller complètement Hamsteria : Lanppart3 ?`n`n" +
		"Seront supprimés, et rien d'autre :`n" +
		"• le Mod Loader et le mod dans le dossier du jeu :`n   $dir`n" +
		"• la config et les logs du mod dans %APPDATA% (ta sauvegarde et tes options du jeu sont conservées)`n" +
		"• les fichiers du lanceur dans %LOCALAPPDATA%\HamsteriaLanppart3 et l'icône du bureau`n`n" +
		"Le jeu redevient l'original. Pour réinstaller : relancer Hamsteria Lanppart3.exe.",
		$AppTitle, "YesNo", "Question")
	if ($answer -ne [Windows.Forms.DialogResult]::Yes) { return }

	Set-Busy $true
	Set-Status "Désinstallation..."
	# Le lanceur tourne depuis %LOCALAPPDATA%\HamsteriaLanppart3, que le désinstalleur supprime :
	# on en sort (dossier courant) et on exécute une copie du désinstalleur depuis %TEMP%.
	Set-Location $env:TEMP
	[IO.Directory]::SetCurrentDirectory($env:TEMP)
	$uninstaller = Join-Path $env:TEMP "hamsteria_lanppart3_uninstall.ps1"
	Copy-Item (Join-Path $InstallersDir "uninstall.ps1") $uninstaller -Force
	& powershell -NoProfile -ExecutionPolicy Bypass -File $uninstaller -GameDir $dir | Out-Null
	$ok = $LASTEXITCODE -eq 0
	Remove-Item $uninstaller -ErrorAction SilentlyContinue
	if ($ok) {
		# Plus rien à mémoriser : le lanceur se ferme sans réécrire de fichier.
		$ui.uninstalled = $true
		Set-Status "Hamsteria : Lanppart3 est désinstallé, le jeu est revenu à l'original.`nLe lanceur va se fermer." $C.Good
		$closeTimer = New-Object Windows.Forms.Timer
		$closeTimer.Interval = 3500
		$closeTimer.Add_Tick({ $form.Close() })
		$closeTimer.Start()
	} else {
		Set-Status "La désinstallation a échoué (installers\uninstall.ps1)." $C.Bad
		Set-Busy $false
	}
}

$infoBack.Add_Click({ Show-Menu })
$competitionBack.Add_Click({ Show-Menu })

function Remember-Fields {
	$memory.server = $serverBox.Text.Trim()
	$memory.name = $nameBox.Text.Trim()
	Save-Memory
}

# Mémorise aussi ce qui a été saisi quand on ferme sans lancer.
$form.Add_FormClosing({ if (-not $ui.uninstalled) { Remember-Fields } })
Update-InstalledExe
Disable-LeftoverActivation $gameDir
Show-Menu
Update-ModButton

# Premier lancement (ou après une désinstallation) : proposer l'installation tout de suite.
$form.Add_Shown({
	if (Test-ModInstalled) { return }
	Set-Status "Le mod n'est pas encore installé sur ce PC." $C.Warn
	$where = if (Test-GameDir $script:gameDir) { "`n`nHamsteria Demo trouvé dans :`n$($script:gameDir)" } else { "" }
	$answer = [Windows.Forms.MessageBox]::Show($form,
		"Bienvenue dans Hamsteria : Lanppart3 !`n`nLe mod n'est pas encore installé. L'installer maintenant ?$where",
		$AppTitle, "YesNo", "Question")
	if ($answer -eq [Windows.Forms.DialogResult]::Yes) {
		Install-FromMenu
	} else {
		Set-Status "Le mod n'est pas installé : clique « Installer le mod » (il s'installe aussi au lancement d'une partie)." $C.Muted
	}
})
[void]$form.ShowDialog()
