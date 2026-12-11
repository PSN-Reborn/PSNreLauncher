using System.Diagnostics;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text.Json;
using Microsoft.Win32;

namespace PsnReborn.Setup;

internal static class Program
{
    private const string RegistryPath = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\PSNReborn";
    private const string ManifestName = "installation.json";
    private static string Self => Environment.ProcessPath ?? throw new IOException("Cannot locate setup executable.");

    [STAThread]
    private static int Main(string[] args)
    {
        try
        {
            if (args.Length >= 2 && args[0] == "--install")
            {
                Install(args[1], args.Contains("--desktop"), args.Contains("--start-menu"));
                return 0;
            }
            if (args.Length == 2 && args[0] == "--remove")
            {
                Remove(args[1]);
                return 0;
            }
            if (args.Length == 2 && args[0] == "--verify-payload")
            {
                ExtractResource("payload.zip", args[1]);
                RequirePayload(args[1]);
                return 0;
            }
            return OpenInterface(args);
        }
        catch (Exception error)
        {
            Console.Error.WriteLine(error.Message);
            if (args.Length == 0 || args[0] == "--uninstall")
                MessageBox(IntPtr.Zero, error.Message, "PSN Reborn Setup", 0x10);
            return 1;
        }
    }

    private static int OpenInterface(string[] args)
    {
        var directory = Path.Combine(Path.GetTempPath(), "PSN-Reborn", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(directory);
        try
        {
            ExtractResource("installer-ui.zip", directory);
            var engine = Path.Combine(directory, "setup-engine.exe");
            File.Copy(Self, engine);
            var start = new ProcessStartInfo(Path.Combine(directory, "psn_reborn_installer.exe"))
            {
                WorkingDirectory = directory,
                UseShellExecute = false,
            };
            start.ArgumentList.Add("--engine");
            start.ArgumentList.Add(engine);
            if (args.Length == 2 && args[0] == "--uninstall")
            {
                start.ArgumentList.Add("--uninstall");
                start.ArgumentList.Add(Path.GetFullPath(args[1]));
            }
            using var ui = Process.Start(start) ?? throw new IOException("Cannot start setup interface.");
            ui.WaitForExit();
            return ui.ExitCode;
        }
        finally
        {
            Directory.Delete(directory, true);
        }
    }

    private static void Install(string destination, bool desktop, bool startMenu)
    {
        var target = Path.GetFullPath(destination);
        if (target == Path.GetPathRoot(target)) throw new IOException("Choose an application folder, not a drive root.");
        if (Directory.Exists(target) && Directory.EnumerateFileSystemEntries(target).Any())
            throw new IOException("Destination must be empty. In-place upgrades are not supported in this build.");
        using (var installed = Registry.CurrentUser.OpenSubKey(RegistryPath))
        {
            if (installed != null) throw new IOException("PSN Reborn is already registered. Uninstall it before installing again; personal data is preserved.");
        }
        var parent = Path.GetDirectoryName(target) ?? throw new IOException("Invalid destination.");
        Directory.CreateDirectory(parent);
        var staging = Path.Combine(parent, ".psn-install-" + Guid.NewGuid().ToString("N"));
        var shortcuts = new List<string>();
        var committed = false;
        try
        {
            ExtractResource("payload.zip", staging);
            RequirePayload(staging);
            File.Copy(Self, Path.Combine(staging, "Uninstall.exe"));
            var files = Directory.EnumerateFiles(staging, "*", SearchOption.AllDirectories)
                .Select(file => new InstalledFile(Path.GetRelativePath(staging, file).Replace('\\', '/'), Hash(file))).ToArray();
            if (desktop) shortcuts.Add(ShortcutPath(Environment.SpecialFolder.DesktopDirectory));
            if (startMenu) shortcuts.Add(ShortcutPath(Environment.SpecialFolder.Programs));
            if (shortcuts.Any(File.Exists)) throw new IOException("An existing PSN Reborn shortcut would be overwritten.");
            File.WriteAllText(Path.Combine(staging, ManifestName), JsonSerializer.Serialize(new Installation(target, files, shortcuts.ToArray())));
            if (Directory.Exists(target)) Directory.Delete(target);
            Directory.Move(staging, target);
            committed = true;
            foreach (var shortcut in shortcuts)
                CreateShortcut(shortcut, Path.Combine(target, "psn_reborn.exe"));
            using var key = Registry.CurrentUser.CreateSubKey(RegistryPath);
            key.SetValue("DisplayName", "PSN Reborn");
            key.SetValue("DisplayVersion", "0.1.0");
            key.SetValue("Publisher", "PSN Reborn");
            key.SetValue("InstallLocation", target);
            key.SetValue("DisplayIcon", Path.Combine(target, "psn_reborn.exe"));
            key.SetValue("UninstallString", $"\"{Path.Combine(target, "Uninstall.exe")}\" --uninstall \"{target}\"");
            key.SetValue("NoModify", 1, RegistryValueKind.DWord);
            key.SetValue("NoRepair", 1, RegistryValueKind.DWord);
            Progress("Installed", files.Length, files.Length);
        }
        catch
        {
            if (committed)
            {
                foreach (var shortcut in shortcuts)
                    if (File.Exists(shortcut)) File.Delete(shortcut);
                Registry.CurrentUser.DeleteSubKeyTree(RegistryPath, false);
                Directory.Delete(target, true);
            }
            throw;
        }
        finally
        {
            if (Directory.Exists(staging)) Directory.Delete(staging, true);
        }
    }

    private static void Remove(string destination)
    {
        var target = Path.GetFullPath(destination);
        var manifest = Path.Combine(target, ManifestName);
        var installation = JsonSerializer.Deserialize<Installation>(File.ReadAllText(manifest))
            ?? throw new IOException("Installation manifest is invalid.");
        if (!string.Equals(target, installation.Root, StringComparison.OrdinalIgnoreCase))
            throw new IOException("Installation manifest does not match destination.");
        using (var registration = Registry.CurrentUser.OpenSubKey(RegistryPath))
        {
            if (!string.Equals(registration?.GetValue("InstallLocation") as string, target, StringComparison.OrdinalIgnoreCase))
                throw new IOException("Installation registration does not match destination.");
        }
        foreach (var shortcut in installation.Shortcuts)
        {
            if (shortcut != ShortcutPath(Environment.SpecialFolder.DesktopDirectory) &&
                shortcut != ShortcutPath(Environment.SpecialFolder.Programs))
                throw new IOException("Unexpected shortcut in installation manifest.");
        }
        // Preflight every manifest path before deleting any file.
        var files = installation.Files.Select(entry => (Entry: entry, Path: SafePath(target, entry.Path))).ToArray();
        foreach (var file in files)
        {
            if (File.Exists(file.Path) && (File.GetAttributes(file.Path) & FileAttributes.ReparsePoint) != 0)
                throw new IOException("Refusing removal of a reparse point.");
            var parent = Path.GetDirectoryName(file.Path);
            while (parent != null && parent.Length >= target.Length)
            {
                if (Directory.Exists(parent) && (File.GetAttributes(parent) & FileAttributes.ReparsePoint) != 0)
                    throw new IOException("Refusing removal through a reparse point.");
                parent = Path.GetDirectoryName(parent);
            }
        }
        var count = 0;
        foreach (var file in files)
        {
            // Running outer bootstrapper is retained until a later cleanup.
            if (file.Entry.Path == "Uninstall.exe") continue;
            if (File.Exists(file.Path) && Hash(file.Path) == file.Entry.Sha256)
                File.Delete(file.Path);
            Progress("Removing application files", ++count, files.Length);
        }
        foreach (var shortcut in installation.Shortcuts)
        {
            if (File.Exists(shortcut)) File.Delete(shortcut);
        }
        Registry.CurrentUser.DeleteSubKeyTree(RegistryPath, false);
        File.Delete(manifest);
        // Never recursively remove destination: firmware, saves, games and modified files stay.
        Progress("Uninstalled; personal and modified files preserved", files.Length, files.Length);
    }

    private static void ExtractResource(string resource, string target)
    {
        using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream(resource)
            ?? throw new IOException($"Embedded payload {resource} is missing.");
        using var archive = new ZipArchive(stream, ZipArchiveMode.Read);
        var paths = archive.Entries.Select(entry => (Entry: entry, Path: SafePath(target, entry.FullName))).ToArray();
        Directory.CreateDirectory(target);
        var count = 0;
        foreach (var item in paths)
        {
            if (((item.Entry.ExternalAttributes >> 16) & 0xF000) == 0xA000)
                throw new IOException("Archive symbolic links are not supported.");
            if (item.Entry.FullName.EndsWith('/')) Directory.CreateDirectory(item.Path);
            else
            {
                Directory.CreateDirectory(Path.GetDirectoryName(item.Path)!);
                item.Entry.ExtractToFile(item.Path, false);
            }
            Progress("Extracting application files", ++count, paths.Length);
        }
    }

    private static string SafePath(string root, string relative)
    {
        relative = relative.Replace('\\', '/');
        if (Path.IsPathRooted(relative) || relative.Contains(':'))
            throw new IOException("Unsafe payload path.");
        var full = Path.GetFullPath(Path.Combine(root, relative));
        var prefix = Path.GetFullPath(root).TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
        if (!full.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) throw new IOException("Payload path escapes destination.");
        return full;
    }

    private static void RequirePayload(string path)
    {
        foreach (var name in new[] { "psn_reborn.exe", "flutter_windows.dll", "data/icudtl.dat", "rpcs3/rpcs3.exe" })
            if (!File.Exists(Path.Combine(path, name))) throw new IOException($"Required payload file missing: {name}");
    }

    private static string Hash(string path)
    {
        using var stream = File.OpenRead(path);
        return Convert.ToHexString(SHA256.HashData(stream));
    }

    private static string ShortcutPath(Environment.SpecialFolder folder) =>
        Path.Combine(Environment.GetFolderPath(folder), "PSN Reborn.lnk");

    private static void CreateShortcut(string path, string executable)
    {
        if (File.Exists(path)) throw new IOException($"Shortcut already exists: {path}");
        var type = Type.GetTypeFromProgID("WScript.Shell") ?? throw new IOException("Windows Shell COM unavailable.");
        dynamic shell = Activator.CreateInstance(type)!;
        try
        {
            dynamic shortcut = shell.CreateShortcut(path);
            try
            {
                shortcut.TargetPath = executable;
                shortcut.WorkingDirectory = Path.GetDirectoryName(executable);
                shortcut.IconLocation = executable;
                shortcut.Save();
            }
            finally { Marshal.FinalReleaseComObject(shortcut); }
        }
        finally { Marshal.FinalReleaseComObject(shell); }
    }

    private static void Progress(string operation, int completed, int total) =>
        Console.WriteLine(JsonSerializer.Serialize(new { operation, completed, total }));

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int MessageBox(IntPtr window, string text, string caption, uint type);

    private sealed record InstalledFile(string Path, string Sha256);
    private sealed record Installation(string Root, InstalledFile[] Files, string[] Shortcuts);
}
