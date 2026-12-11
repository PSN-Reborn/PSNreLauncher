using System.Text.Json;

namespace PSNReborn.Core.Updates;

public sealed record ReleaseAsset(string Tag, string Name, Uri Source, string Sha256);

public sealed class ReleaseCatalog(HttpClient http)
{
    private const string LauncherRepository = "PSN-Reborn/PSNreLauncher";
    private const string Rpcs3Repository = "RPCS3/rpcs3-binaries-win";

    public Task<ReleaseAsset?> CheckLauncherAsync(Version installed, CancellationToken cancellationToken = default) =>
        CheckAsync(LauncherRepository, tag => TryReleaseVersion(tag, out var version) && version.CompareTo(Normalize(installed)) > 0,
            name => name == "PSN-Reborn-Setup-x64.exe", cancellationToken);

    public Task<ReleaseAsset?> CheckRpcs3Async(string installedTag, CancellationToken cancellationToken = default) =>
        CheckAsync(Rpcs3Repository, tag => tag != installedTag,
            name => name.StartsWith("rpcs3-", StringComparison.Ordinal) && name.Contains("_win64_", StringComparison.Ordinal) &&
                (name.EndsWith(".7z", StringComparison.Ordinal) || name.EndsWith(".zip", StringComparison.Ordinal)), cancellationToken);

    private async Task<ReleaseAsset?> CheckAsync(string repository, Func<string, bool> needsUpdate, Func<string, bool> matchesAsset,
        CancellationToken cancellationToken)
    {
        using var request = new HttpRequestMessage(HttpMethod.Get, $"https://api.github.com/repos/{repository}/releases/latest");
        request.Headers.UserAgent.ParseAdd("PSNReborn/2.0");
        request.Headers.Accept.ParseAdd("application/vnd.github+json");
        using var response = await http.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, cancellationToken);
        response.EnsureSuccessStatusCode();
        await using var stream = await response.Content.ReadAsStreamAsync(cancellationToken);
        using var document = await JsonDocument.ParseAsync(stream, cancellationToken: cancellationToken);
        var release = document.RootElement;
        var tag = release.GetProperty("tag_name").GetString();
        if (!IsSafeSegment(tag))
            throw new InvalidDataException("Release tag is missing or invalid.");
        if (!needsUpdate(tag!))
            return null;

        foreach (var asset in release.GetProperty("assets").EnumerateArray())
        {
            var name = asset.GetProperty("name").GetString();
            if (!IsSafeSegment(name) || !matchesAsset(name!))
                continue;
            var expectedUrl = $"https://github.com/{repository}/releases/download/{tag}/{name}";
            if (asset.GetProperty("browser_download_url").GetString() != expectedUrl ||
                !asset.TryGetProperty("digest", out var digestValue) || digestValue.GetString() is not { Length: 71 } digest ||
                !digest.StartsWith("sha256:", StringComparison.Ordinal) || digest[7..].Any(character => !Uri.IsHexDigit(character)))
                throw new InvalidDataException("Release asset URL or SHA-256 digest is invalid.");
            return new ReleaseAsset(tag!, name!, new Uri(expectedUrl), digest[7..]);
        }
        throw new InvalidDataException("Release does not contain its expected Windows x64 asset.");
    }

    private static bool IsSafeSegment(string? value) => value is { Length: > 0 and <= 180 } && value is not ("." or "..") &&
        value.All(character => char.IsAsciiLetterOrDigit(character) || character is '.' or '-' or '_');

    private static bool TryReleaseVersion(string tag, out Version version)
    {
        if (!Version.TryParse(tag.StartsWith('v') ? tag[1..] : tag, out var parsed))
        {
            version = new Version();
            return false;
        }
        version = Normalize(parsed);
        return true;
    }

    private static Version Normalize(Version version) =>
        new(version.Major, version.Minor, Math.Max(version.Build, 0), Math.Max(version.Revision, 0));
}
