using System.Security.Cryptography;
using System.Text.Json;

namespace PSNReborn.Core.Updates;

/// <summary>
/// Applies an already extracted and independently trusted RPCS3 payload.
/// Archive extraction and release metadata verification belong to their callers.
/// </summary>
public sealed class Rpcs3UpdateTransaction
{
    internal const string ManifestName = "distribution-files.json";
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);
    private readonly Action<string>? afterSwap;

    public Rpcs3UpdateTransaction() { }

    internal Rpcs3UpdateTransaction(Action<string> afterSwap) => this.afterSwap = afterSwap;

    /// <returns>Path to the retained original installation.</returns>
    /// <remarks>The caller owns the disposable stage; after a failed update, discard it and extract a fresh stage.</remarks>
    public async Task<string> ApplyAsync(string installedDirectory, string stagedDirectory, CancellationToken cancellationToken = default)
    {
        var root = FullDirectory(installedDirectory);
        var stage = FullDirectory(stagedDirectory);
        var parent = Path.GetDirectoryName(root);
        if (parent is null || !string.Equals(parent, Path.GetDirectoryName(stage), StringComparison.Ordinal) ||
            string.Equals(root, stage, StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("Update stage must be a separate sibling of installed RPCS3.");

        for (DirectoryInfo? directory = new(parent); directory is not null; directory = directory.Parent)
            RejectLink(directory.FullName);
        var lockPath = root + ".update.lock";
        if (Path.Exists(lockPath))
            RejectLink(lockPath);
        using var updateLock = new FileStream(lockPath, FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None);
        ValidateTree(root);
        ValidateTree(stage);
        var ownership = await ReadManifestAsync(root, cancellationToken);
        await ValidateOwnedFilesAsync(root, ownership, cancellationToken);
        var stageManifest = await ReadManifestAsync(stage, cancellationToken);
        foreach (var path in Directory.EnumerateFiles(stage, "*", SearchOption.AllDirectories))
        {
            var relative = RelativePath(stage, path);
            if (!relative.Equals(ManifestName, StringComparison.OrdinalIgnoreCase) && !stageManifest.ContainsKey(relative))
                throw new InvalidDataException($"Unlisted file in staged RPCS3 payload: {relative}");
        }
        await ValidateOwnedFilesAsync(stage, stageManifest, cancellationToken);
        var userFiles = await CopyUserFilesAsync(root, stage, ownership, cancellationToken);
        var backup = root + ".backup-" + Guid.NewGuid().ToString("N");
        cancellationToken.ThrowIfCancellationRequested();
        Directory.Move(root, backup);
        var swapped = false;
        try
        {
            Directory.Move(stage, root);
            swapped = true;
            afterSwap?.Invoke(root);
            ValidateTree(root);
            await ValidateOwnedFilesAsync(root, stageManifest, CancellationToken.None);
            await ValidateOwnedFilesAsync(root, userFiles, CancellationToken.None);
            var installedManifest = await ReadManifestAsync(root, CancellationToken.None);
            if (installedManifest.Count != stageManifest.Count || stageManifest.Any(entry =>
                    !installedManifest.TryGetValue(entry.Key, out var hash) || !string.Equals(hash, entry.Value, StringComparison.OrdinalIgnoreCase)))
                throw new InvalidDataException("RPCS3 ownership manifest changed during update.");
            return backup;
        }
        catch (Exception updateError)
        {
            try
            {
                if (swapped)
                    Directory.Move(root, stage);
                Directory.Move(backup, root);
            }
            catch (Exception rollbackError)
            {
                throw new IOException($"RPCS3 rollback failed. Original installation remains at: {backup}",
                    new AggregateException(updateError, rollbackError));
            }
            throw;
        }
    }

    private static async Task<Dictionary<string, string>> ReadManifestAsync(string directory, CancellationToken cancellationToken)
    {
        var path = SafePath(directory, ManifestName);
        if (!File.Exists(path))
            throw new InvalidDataException("RPCS3 ownership manifest is missing.");
        await using var stream = File.OpenRead(path);
        var manifest = await JsonSerializer.DeserializeAsync<OwnershipManifest>(stream, JsonOptions, cancellationToken)
            ?? throw new InvalidDataException("RPCS3 ownership manifest is empty.");
        if (manifest.SchemaVersion != 1 || manifest.Files is null)
            throw new InvalidDataException("RPCS3 ownership manifest is invalid.");
        var files = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (var entry in manifest.Files)
        {
            ValidateRelativePath(entry.Key);
            if (entry.Value is null || entry.Value.Length != 64 || entry.Value.Any(character => !Uri.IsHexDigit(character)))
                throw new InvalidDataException($"Invalid ownership hash: {entry.Key}");
            var relative = entry.Key.Replace('\\', '/');
            var topLevel = relative.Split('/', 2)[0];
            if (IsReservedName(topLevel) || !files.TryAdd(relative, entry.Value))
                throw new InvalidDataException($"Invalid ownership entry: {entry.Key}");
        }
        if (!files.ContainsKey("rpcs3.exe"))
            throw new InvalidDataException("RPCS3 ownership manifest does not list its executable.");
        return files;
    }

    private static async Task ValidateOwnedFilesAsync(string root, IReadOnlyDictionary<string, string> files, CancellationToken cancellationToken)
    {
        foreach (var entry in files)
        {
            cancellationToken.ThrowIfCancellationRequested();
            var path = SafePath(root, entry.Key);
            if (!File.Exists(path) || !string.Equals(await HashAsync(path, cancellationToken), entry.Value, StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException($"Owned RPCS3 file is missing or modified: {entry.Key}");
        }
    }

    private static async Task<Dictionary<string, string>> CopyUserFilesAsync(string root, string stage,
        IReadOnlyDictionary<string, string> ownership, CancellationToken cancellationToken)
    {
        var copied = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var directory in Directory.EnumerateDirectories(root, "*", SearchOption.AllDirectories))
        {
            cancellationToken.ThrowIfCancellationRequested();
            Directory.CreateDirectory(SafePath(stage, RelativePath(root, directory)));
        }
        foreach (var source in Directory.EnumerateFiles(root, "*", SearchOption.AllDirectories))
        {
            cancellationToken.ThrowIfCancellationRequested();
            var relative = RelativePath(root, source);
            if (ownership.ContainsKey(relative) || string.Equals(relative, ManifestName, StringComparison.OrdinalIgnoreCase))
                continue;
            var destination = SafePath(stage, relative);
            await using var input = File.OpenRead(source);
            var hash = Convert.ToHexString(await SHA256.HashDataAsync(input, cancellationToken));
            input.Position = 0;
            await using var output = new FileStream(destination, FileMode.CreateNew, FileAccess.Write, FileShare.None, 81920, true);
            await input.CopyToAsync(output, cancellationToken);
            copied.Add(relative, hash);
        }
        return copied;
    }

    private static void ValidateTree(string root)
    {
        RejectLink(root);
        var pending = new Stack<string>();
        pending.Push(root);
        while (pending.TryPop(out var directory))
        {
            foreach (var entry in Directory.EnumerateFileSystemEntries(directory))
                if ((RejectLink(entry) & FileAttributes.Directory) != 0)
                    pending.Push(entry);
        }
    }

    private static FileAttributes RejectLink(string path)
    {
        var attributes = File.GetAttributes(path);
        if ((attributes & FileAttributes.ReparsePoint) != 0)
            throw new IOException($"RPCS3 update refuses reparse points: {path}");
        return attributes;
    }

    private static string FullDirectory(string path) => Path.TrimEndingDirectorySeparator(Path.GetFullPath(path));

    private static string RelativePath(string root, string path) => Path.GetRelativePath(root, path).Replace(Path.DirectorySeparatorChar, '/');

    internal static string SafePath(string root, string relative)
    {
        ValidateRelativePath(relative);
        var full = Path.GetFullPath(Path.Combine(root, relative.Replace('\\', '/')));
        var prefix = FullDirectory(root) + Path.DirectorySeparatorChar;
        if (!full.StartsWith(prefix, StringComparison.Ordinal))
            throw new IOException("Path escapes update root.");
        return full;
    }

    private static void ValidateRelativePath(string relative)
    {
        if (string.IsNullOrWhiteSpace(relative) || Path.IsPathRooted(relative) || relative.Contains(':') ||
            relative.Split('/', '\\').Any(part => part is "." or ".." || part.Length == 0 || part.EndsWith('.') || part.EndsWith(' ') ||
                part.Any(character => char.IsControl(character) || "<>\"|?*".Contains(character)) || IsDeviceName(part)))
            throw new InvalidDataException($"Unsafe update path: {relative}");
    }

    private static bool IsDeviceName(string part)
    {
        var name = part.Split('.', 2)[0].TrimEnd(' ').ToUpperInvariant();
        return name is "CON" or "PRN" or "AUX" or "NUL" or "CONIN$" or "CONOUT$" ||
            (name.Length == 4 && (name.StartsWith("COM", StringComparison.Ordinal) || name.StartsWith("LPT", StringComparison.Ordinal)) &&
                "123456789¹²³".Contains(name[3]));
    }

    private static async Task<string> HashAsync(string path, CancellationToken cancellationToken)
    {
        await using var stream = File.OpenRead(path);
        return Convert.ToHexString(await SHA256.HashDataAsync(stream, cancellationToken));
    }

    internal static bool IsReservedName(string name) => UserDataNames.Contains(name);

    private static readonly HashSet<string> UserDataNames = new(StringComparer.OrdinalIgnoreCase)
    {
        ManifestName, "dev_hdd0", "dev_hdd1", "dev_flash", "dev_flash2", "dev_flash3", "savedata", "cache",
        "log", "captures", "screenshots", "savestates", "config.yml", "vfs.yml", "rpcn.yml"
    };

    private sealed record OwnershipManifest(int SchemaVersion, Dictionary<string, string?>? Files);
}
