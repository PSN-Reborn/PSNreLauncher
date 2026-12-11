using System.Diagnostics;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text.Json;
using Microsoft.Win32;

namespace PsnReborn.Setup;

internal static partial class Program
{
#if AVALONIA_INSTALLER
    private const string LauncherName = "PSNReborn.Desktop.exe";
    private const string LauncherVersion = "2.0.0";
#else
    private const string LauncherName = "psn_reborn.exe";
    private const string LauncherVersion = "0.1.0";
#endif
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
            if (args.Length == 2 && args[0] == "--upgrade")
            {
                Upgrade(args[1]);
                return 0;
            }
            if (args.Length == 3 && args[0] == "--upgrade-after-exit")
            {
                var processId = int.Parse(args[2]);
                Process? launcher;
                try { launcher = Process.GetProcessById(processId); }
                catch (ArgumentException) { launcher = null; } // Already exited.
                using (launcher)
                {
                    if (launcher != null && !launcher.WaitForExit(120000))
                        throw new IOException("Launcher did not close. Update was not applied.");
                }
                Upgrade(args[1]);
                Process.Start(new ProcessStartInfo(Path.Combine(args[1], LauncherName))
                {
                    WorkingDirectory = args[1], UseShellExecute = false,
                });
                return 0;
            }
            if (args.Length == 2 && args[0] == "--verify-payload")
            {
                ExtractResource("payload.zip", args[1]);
                RequirePayload(args[1]);
                return 0;
            }
#if AVALONIA_INSTALLER
            return OpenAvaloniaInterface(args);
#else
            return OpenInterface(args);
#endif
        }
        catch (Exception error)
        {
            Console.Error.WriteLine(error);
            if (args.Length == 0 || args[0] == "--uninstall" || args[0] == "--upgrade-after-exit")
                MessageBox(IntPtr.Zero, error.Message, "PSN Reborn Setup", 0x10);
            return 1;
        }
    }

#if !AVALONIA_INSTALLER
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
#endif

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
                WindowsShortcut.Create(shortcut, Path.Combine(target, LauncherName));
            using var key = Registry.CurrentUser.CreateSubKey(RegistryPath);
            key.SetValue("DisplayName", "PSN Reborn");
            key.SetValue("DisplayVersion", LauncherVersion);
            key.SetValue("Publisher", "PSN Reborn");
            key.SetValue("InstallLocation", target);
            key.SetValue("DisplayIcon", Path.Combine(target, LauncherName));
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

    private static void Upgrade(string destination)
    {
        var target = Path.GetFullPath(destination);
        using var registration = Registry.CurrentUser.OpenSubKey(RegistryPath, writable: true);
        if (!string.Equals(registration?.GetValue("InstallLocation") as string, target, StringComparison.OrdinalIgnoreCase))
            throw new IOException("Upgrade requires a registered installation at this location.");
        var manifest = Path.Combine(target, ManifestName);
        var previous = JsonSerializer.Deserialize<Installation>(File.ReadAllText(manifest))
            ?? throw new IOException("Installation manifest is invalid.");
        if (!string.Equals(previous.Root, target, StringComparison.OrdinalIgnoreCase))
            throw new IOException("Installation manifest does not match destination.");
        var staging = Path.Combine(Path.GetDirectoryName(target)!, ".psn-upgrade-" + Guid.NewGuid().ToString("N"));
        var backup = staging + "-backup";
        var moved = new List<string>();
        var added = new List<string>();
        var shortcutsChanged = new List<(string Path, string Backup)>();
        var previousVersion = registration!.GetValue("DisplayVersion") as string ?? "";
        var previousIcon = registration.GetValue("DisplayIcon") as string ?? "";
        var registrationChanged = false;
        var restoreComplete = true;
        try
        {
            ExtractResource("payload.zip", staging);
            RequirePayload(staging);
            File.Copy(Self, Path.Combine(staging, "Uninstall.exe"));
            var next = Directory.EnumerateFiles(staging, "*", SearchOption.AllDirectories)
                .Select(file => new InstalledFile(Path.GetRelativePath(staging, file).Replace('\\', '/'), Hash(file))).ToArray();
            var owned = previous.Files.ToDictionary(file => file.Path, StringComparer.OrdinalIgnoreCase);
            var affected = previous.Files.Select(file => file.Path).Concat(next.Select(file => file.Path))
                .Append(ManifestName).Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
            // Validate every destination and conflict before touching the installation.
            foreach (var relative in affected)
            {
                var path = SafePath(target, relative);
                for (var current = path; current != null && current.Length >= target.Length; current = Path.GetDirectoryName(current))
                    if (Path.Exists(current) && (File.GetAttributes(current) & FileAttributes.ReparsePoint) != 0)
                        throw new IOException("Upgrade refuses reparse points.");
                if (Directory.Exists(path)) throw new IOException($"Directory conflicts with update file: {relative}");
                if (!File.Exists(path) || relative == ManifestName) continue;
                if (!owned.TryGetValue(relative, out var entry) || Hash(path) != entry.Sha256)
                    throw new IOException($"Upgrade would overwrite a modified or personal file: {relative}");
            }
            File.WriteAllText(Path.Combine(staging, ManifestName),
                JsonSerializer.Serialize(new Installation(target, next, previous.Shortcuts)));
#if AVALONIA_INSTALLER
            var legacyLauncher = Path.Combine(target, "psn_reborn.exe");
            var nextLauncher = Path.Combine(target, LauncherName);
            var legacyShortcuts = new List<string>();
            foreach (var shortcut in previous.Shortcuts)
            {
                if (shortcut != ShortcutPath(Environment.SpecialFolder.DesktopDirectory) &&
                    shortcut != ShortcutPath(Environment.SpecialFolder.Programs))
                    throw new IOException("Unexpected shortcut in installation manifest.");
                if (File.Exists(legacyLauncher) && WindowsShortcut.PointsTo(shortcut, legacyLauncher))
                    legacyShortcuts.Add(shortcut);
            }
#endif
            Directory.CreateDirectory(backup);
            foreach (var relative in affected)
            {
                var path = SafePath(target, relative);
                if (!File.Exists(path)) continue;
                var saved = SafePath(backup, relative);
                Directory.CreateDirectory(Path.GetDirectoryName(saved)!);
                File.Move(path, saved);
                moved.Add(relative);
            }
            foreach (var relative in next.Select(file => file.Path).Append(ManifestName))
            {
                var path = SafePath(target, relative);
                Directory.CreateDirectory(Path.GetDirectoryName(path)!);
                File.Move(SafePath(staging, relative), path);
                added.Add(relative);
                Progress("Applying update", added.Count, next.Length + 1);
            }
#if AVALONIA_INSTALLER
            foreach (var shortcut in legacyShortcuts)
            {
                var saved = Path.Combine(backup, Guid.NewGuid().ToString("N") + ".lnk");
                File.Copy(shortcut, saved);
                var replacement = shortcut + "." + Guid.NewGuid().ToString("N") + ".lnk";
                try
                {
                    WindowsShortcut.Create(replacement, nextLauncher);
                    File.Move(replacement, shortcut, overwrite: true);
                    shortcutsChanged.Add((shortcut, saved));
                }
                finally { File.Delete(replacement); }
            }
#endif
            registrationChanged = true;
            registration.SetValue("DisplayVersion", LauncherVersion);
            registration.SetValue("DisplayIcon", Path.Combine(target, LauncherName));
        }
        catch
        {
            restoreComplete = false;
            if (registrationChanged)
            {
                registration.SetValue("DisplayVersion", previousVersion);
                registration.SetValue("DisplayIcon", previousIcon);
            }
            foreach (var (path, saved) in shortcutsChanged.AsEnumerable().Reverse())
                File.Copy(saved, path, overwrite: true);
            foreach (var relative in added.AsEnumerable().Reverse()) File.Delete(SafePath(target, relative));
            foreach (var relative in moved.AsEnumerable().Reverse())
                File.Move(SafePath(backup, relative), SafePath(target, relative));
            restoreComplete = true;
            throw;
        }
        finally
        {
            if (Directory.Exists(staging)) Directory.Delete(staging, true);
            // Retain backup if restoration itself fails, allowing manual recovery.
            if (restoreComplete && Directory.Exists(backup)) Directory.Delete(backup, true);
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
#if AVALONIA_INSTALLER
        string[] required = [LauncherName, "PSNReborn.Desktop.dll", "rpcs3/rpcs3.exe", "rpcs3/distribution-files.json"];
#else
        string[] required = [LauncherName, "flutter_windows.dll", "data/icudtl.dat", "rpcs3/rpcs3.exe"];
#endif
        foreach (var name in required)
            if (!File.Exists(Path.Combine(path, name))) throw new IOException($"Required payload file missing: {name}");
    }

    private static string Hash(string path)
    {
        using var stream = File.OpenRead(path);
        return Convert.ToHexString(SHA256.HashData(stream));
    }

    private static string ShortcutPath(Environment.SpecialFolder folder) =>
        Path.Combine(Environment.GetFolderPath(folder), "PSN Reborn.lnk");

    private static void Progress(string operation, int completed, int total) =>
        Console.WriteLine(JsonSerializer.Serialize(new { operation, completed, total }));

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int MessageBox(IntPtr window, string text, string caption, uint type);

    private sealed record InstalledFile(string Path, string Sha256);
    private sealed record Installation(string Root, InstalledFile[] Files, string[] Shortcuts);
}
