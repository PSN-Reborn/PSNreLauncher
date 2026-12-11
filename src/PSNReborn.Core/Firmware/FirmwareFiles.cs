using System.Text.RegularExpressions;

namespace PSNReborn.Core.Firmware;

public sealed record FirmwareState(bool FilesPresent, string? Version);

public static partial class FirmwareFiles
{
    public static async Task ValidatePupAsync(string path, CancellationToken cancellationToken = default)
    {
        await using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read,
            4096, FileOptions.Asynchronous | FileOptions.SequentialScan);
        if (stream.Length < 48)
            throw new InvalidDataException("Truncated PS3 firmware header.");
        var header = new byte[8];
        await stream.ReadExactlyAsync(header, cancellationToken);
        if (!header.AsSpan().SequenceEqual("SCEUF\0\0\0"u8))
            throw new InvalidDataException("Not a PS3 firmware PUP package.");
    }

    public static async Task<FirmwareState> InspectAsync(string emulatorDirectory, CancellationToken cancellationToken = default)
    {
        var versionPath = Path.Combine(emulatorDirectory, "dev_flash", "vsh", "etc", "version.txt");
        var modulePath = Path.Combine(emulatorDirectory, "dev_flash", "sys", "external", "liblv2.sprx");
        if (!File.Exists(versionPath) || !File.Exists(modulePath))
            return new FirmwareState(false, null);
        if (new FileInfo(versionPath).Length > 64 * 1024)
            throw new InvalidDataException("Firmware version metadata is unexpectedly large.");
        var text = await File.ReadAllTextAsync(versionPath, cancellationToken);
        var match = VersionPattern().Match(text);
        return new FirmwareState(match.Success && new FileInfo(modulePath).Length > 0,
            match.Success ? match.Groups[1].Value : null);
    }

    [GeneratedRegex(@"(?:^|\n)release:(\d{2}\.\d{4}):", RegexOptions.CultureInvariant)]
    private static partial Regex VersionPattern();
}
