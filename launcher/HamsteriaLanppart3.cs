// « Hamsteria Lanppart3.exe » : installateur + lanceur en un seul fichier.
// Contient (ressource « payload.zip ») : lanceur, installeurs, Godot Mod Loader, mod et icône.
// Au lancement : extrait le contenu dans %LOCALAPPDATA%\HamsteriaLanppart3\app\<version>\
// (une seule fois par version), puis ouvre launcher\launcher.ps1 sans fenêtre de console.
// Compilé par launcher\build_exe.ps1.
using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Security.Cryptography;
using System.Windows.Forms;

[assembly: AssemblyTitle("Hamsteria : Lanppart3")]
[assembly: AssemblyDescription("Installateur et lanceur Hamsteria : Lanppart3")]
[assembly: AssemblyProduct("Hamsteria : Lanppart3")]
[assembly: AssemblyVersion("1.2.0.0")]
[assembly: AssemblyFileVersion("1.2.0.0")]

static class Program
{
	const string Title = "Hamsteria : Lanppart3";

	[STAThread]
	static void Main()
	{
		try
		{
			string appDir = ExtractPayload();
			string script = Path.Combine(Path.Combine(appDir, "launcher"), "launcher.ps1");
			string powershell = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
			string arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + script + "\" -ExePath \"" + Application.ExecutablePath + "\"";
			Process.Start(new ProcessStartInfo(powershell, arguments)
			{
				UseShellExecute = false,
				CreateNoWindow = true,
				WorkingDirectory = appDir,
			});
		}
		catch (Exception e)
		{
			MessageBox.Show("Impossible de démarrer :\n" + e.Message, Title, MessageBoxButtons.OK, MessageBoxIcon.Error);
		}
	}

	// Extrait le contenu embarqué dans un dossier propre à sa version (empreinte du contenu).
	static string ExtractPayload()
	{
		byte[] payload;
		using (Stream stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip"))
		{
			if (stream == null) throw new InvalidOperationException("Contenu embarqué introuvable (exe corrompu).");
			payload = new byte[stream.Length];
			int read = 0;
			while (read < payload.Length) read += stream.Read(payload, read, payload.Length - read);
		}

		string version;
		using (SHA1 sha = SHA1.Create())
		{
			version = BitConverter.ToString(sha.ComputeHash(payload)).Replace("-", "").Substring(0, 12).ToLowerInvariant();
		}

		string appsDir = Path.Combine(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "HamsteriaLanppart3"), "app");
		string appDir = Path.Combine(appsDir, version);
		if (!File.Exists(Path.Combine(Path.Combine(appDir, "launcher"), "launcher.ps1")))
		{
			string temp = appDir + ".tmp";
			if (Directory.Exists(temp)) Directory.Delete(temp, true);
			Directory.CreateDirectory(temp);
			using (var memory = new MemoryStream(payload))
			using (var zip = new ZipArchive(memory, ZipArchiveMode.Read))
			{
				zip.ExtractToDirectory(temp);
			}
			if (Directory.Exists(appDir)) Directory.Delete(appDir, true);
			Directory.Move(temp, appDir);
		}

		// Ménage : anciennes versions extraites.
		foreach (string dir in Directory.GetDirectories(appsDir))
		{
			if (string.Equals(dir, appDir, StringComparison.OrdinalIgnoreCase)) continue;
			try { Directory.Delete(dir, true); } catch { /* encore utilisée : on réessaiera plus tard */ }
		}
		return appDir;
	}
}
