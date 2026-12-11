using System.Security.Cryptography;
using System.Text.Json;
using SharpCompress.Archives;
using SharpCompress.Common;

namespace PSNReborn.Core.Updates;

public sealed class Rpcs3ReleaseInstaller
{
    public const string ReleaseMetadataName = "distribution-release.json";
    private const long MaxExtractedBytes = 1024L * 1024 * 1024;

    public async Task<string> ApplyAsync(ReleaseAsset asset, string archivePath, string installedDirectory,
        CancellationToken cancellationToken = default)
    {
        var root = Path.TrimEndingDirectorySeparator(Path.GetFullPath(installedDirectory));
        var stage = root + ".stage-" + Guid.NewGuid().ToString("N");
        Directory.CreateDirectory(stage);
        try
        {
            await ExtractAsync(asset, archivePath, stage, cancellationToken);
            return await new Rpcs3UpdateTransaction().ApplyAsync(root, stage, cancellationToken);
        }
        finally
        {
            if (Directory.Exists(stage))
                Directory.Delete(stage, recursive: true);
        }
    }

    private static async Task ExtractAsync(ReleaseAsset asset, string archivePath, string stage, CancellationToken cancellationToken)
    {
        // Official RPCS3 7z archives can declare a 64 MiB-plus LZMA2 history.
        // Archive is already SHA-256 verified before decompression; retained
        // output remains capped below.
        DictionarySizeLimits.Lzma2 = 256L * 1024 * 1024;
        await using var input = File.OpenRead(archivePath);
        var digest = Convert.ToHexString(await SHA256.HashDataAsync(input, cancellationToken));
        if (!digest.Equals(asset.Sha256, StringComparison.OrdinalIgnoreCase))
            throw new InvalidDataException("RPCS3 archive checksum mismatch.");
        input.Position = 0;
        using var archive = ArchiveFactory.OpenArchive(input);
        if (archive.Type != (asset.Name.EndsWith(".7z", StringComparison.Ordinal) ? ArchiveType.SevenZip : ArchiveType.Zip))
            throw new InvalidDataException("RPCS3 archive format does not match its release asset.");

        var files = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        var paths = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var remaining = MaxExtractedBytes;
        if (archive.Type == ArchiveType.SevenZip)
        {
            using var reader = archive.ExtractAllEntries();
            while (reader.MoveToNextEntry())
                await ExtractEntryAsync(reader.Entry, reader.OpenEntryStream);
        }
        else
        {
            foreach (var entry in archive.Entries)
                await ExtractEntryAsync(entry, entry.OpenEntryStream);
        }

        var metadataPath = Path.Combine(stage, ReleaseMetadataName);
        var metadata = JsonSerializer.SerializeToUtf8Bytes(new { tag = asset.Tag, sha256 = asset.Sha256, name = asset.Name });
        await File.WriteAllBytesAsync(metadataPath, metadata, cancellationToken);
        files.Add(ReleaseMetadataName, Convert.ToHexString(SHA256.HashData(metadata)));
        await using var manifest = File.Create(Path.Combine(stage, Rpcs3UpdateTransaction.ManifestName));
        await JsonSerializer.SerializeAsync(manifest, new { schemaVersion = 1, files }, cancellationToken: cancellationToken);

        async Task ExtractEntryAsync(IEntry entry, Func<Stream> openContents)
        {
            cancellationToken.ThrowIfCancellationRequested();
            var relative = (entry.Key ?? "").Replace('\\', '/');
            if (entry.IsDirectory)
                relative = relative.TrimEnd('/');
            var destination = Rpcs3UpdateTransaction.SafePath(stage, relative);
            var prefix = relative.Split('/', 2)[0];
            if (paths.Count >= 4096 || !paths.Add(relative) || entry.IsEncrypted || entry.LinkTarget is not null ||
                (entry.Attrib.GetValueOrDefault() & (int)FileAttributes.ReparsePoint) != 0 ||
                Rpcs3UpdateTransaction.IsReservedName(prefix) || prefix.Equals(ReleaseMetadataName, StringComparison.OrdinalIgnoreCase) ||
                relative.EndsWith(".pup", StringComparison.OrdinalIgnoreCase) || entry.Size < 0 || entry.Size > remaining)
                throw new InvalidDataException($"Unexpected RPCS3 archive entry: {relative}");
            if (entry.IsDirectory)
            {
                Directory.CreateDirectory(destination);
                return;
            }

            Directory.CreateDirectory(Path.GetDirectoryName(destination)!);
            using var contents = openContents();
            await using var output = new FileStream(destination, FileMode.CreateNew, FileAccess.Write, FileShare.None, 81920, true);
            files.Add(relative, await CopyAndHashAsync(contents, output, entry.Size, cancellationToken));
            remaining -= entry.Size;
        }

    }

    private static async Task<string> CopyAndHashAsync(Stream input, Stream output, long remaining, CancellationToken cancellationToken)
    {
        using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        var buffer = new byte[81920];
        int count;
        while ((count = await input.ReadAsync(buffer, cancellationToken)) != 0)
        {
            if (count > remaining)
                throw new InvalidDataException("RPCS3 archive file exceeds its declared size.");
            await output.WriteAsync(buffer.AsMemory(0, count), cancellationToken);
            hash.AppendData(buffer, 0, count);
            remaining -= count;
        }
        if (remaining != 0)
            throw new InvalidDataException("RPCS3 archive file is incomplete.");
        return Convert.ToHexString(hash.GetHashAndReset());
    }
}
