# Construit « Hamsteria Lanppart3.exe » : un seul fichier qui contient le lanceur, les installeurs,
# le Godot Mod Loader, le mod et l'icône (le serveur reste à part, dans server\).
# À relancer après toute modification du mod, du lanceur, des installeurs ou de l'icône.
# Usage : powershell -ExecutionPolicy Bypass -File launcher\build_exe.ps1
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$root = Split-Path $PSScriptRoot -Parent

$csc = Join-Path $env:WINDIR "Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if (-not (Test-Path $csc)) { $csc = Join-Path $env:WINDIR "Microsoft.NET\Framework\v4.0.30319\csc.exe" }
if (-not (Test-Path $csc)) { throw "Compilateur C# (.NET Framework 4) introuvable." }

# 1. Contenu embarqué (chemins en « / » dans le zip)
$payload = Join-Path $env:TEMP "hamsteria_payload.zip"
if (Test-Path $payload) { Remove-Item $payload }
$files = @(Get-Item (Join-Path $root "launcher\launcher.ps1"))
$files += Get-Item (Join-Path $root "ico\hamster.ico")
foreach ($dir in "installers", "ModLoader", "mods-unpacked") {
	$files += Get-ChildItem (Join-Path $root $dir) -Recurse -File
}
$zip = [IO.Compression.ZipFile]::Open($payload, "Create")
try {
	foreach ($file in $files) {
		$entry = $file.FullName.Substring($root.Length + 1).Replace("\", "/")
		[IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file.FullName, $entry, "Optimal") | Out-Null
	}
} finally { $zip.Dispose() }
Write-Host "Contenu embarqué : $($files.Count) fichiers, $([int]((Get-Item $payload).Length / 1KB)) Ko"

# 2. Compilation
$output = Join-Path $root "Hamsteria Lanppart3.exe"
$arguments = @(
	"/nologo", "/codepage:65001", "/target:winexe", "/optimize+", "/out:$output",
	"/reference:System.Windows.Forms.dll", "/reference:System.IO.Compression.dll", "/reference:System.IO.Compression.FileSystem.dll",
	"/resource:$payload,payload.zip",
	"/win32icon:$(Join-Path $root 'ico\hamster.ico')",
	(Join-Path $PSScriptRoot "HamsteriaLanppart3.cs")
)
& $csc @arguments
if ($LASTEXITCODE -ne 0) { throw "La compilation a échoué." }
Remove-Item $payload
Write-Host "Créé : $output ($([int]((Get-Item $output).Length / 1KB)) Ko)"
