using System.Text.RegularExpressions;
using PSNReborn.Core.Downloads;

namespace PSNReborn.Core.Firmware;

public sealed partial class FirmwareSource(HttpClient client)
{
    public static readonly Uri SupportPage = new("https://www.playstation.com/en-us/support/hardware/ps3/system-software/");
    private const string VerifiedFirmwarePath = "/update/ps3/image/us/2026_0318_a2b60b6ac1d2e49e230144345616927c/PS3UPDAT.PUP";
    private const string VerifiedSha256 = "158471FD834F8EA8036136B6AAB43CD86C7BA73D79CA30E0AF3C0FE0001CF365";

    public async Task<DownloadResult> DownloadAsync(string destination, IProgress<DownloadProgress> progress,
        CancellationToken cancellationToken = default)
    {
        var source = await ResolveAsync(cancellationToken);
        // Sony currently advertises HTTP. Never trust newly advertised bytes over HTTP
        // until their hash has been independently reviewed and pinned.
        if (source.AbsolutePath != VerifiedFirmwarePath)
            throw new InvalidDataException("Sony lists a firmware revision this launcher cannot verify automatically. Download it directly from Sony support.");
        var result = await new DownloadClient(client).DownloadAsync(source, destination, VerifiedSha256, progress, cancellationToken);
        await FirmwareFiles.ValidatePupAsync(result.Destination);
        return result;
    }

    public async Task<Uri> ResolveAsync(CancellationToken cancellationToken = default)
    {
        using var response = await client.GetAsync(SupportPage, HttpCompletionOption.ResponseContentRead, cancellationToken);
        response.EnsureSuccessStatusCode();
        return ParseDownloadLink(await response.Content.ReadAsStringAsync(cancellationToken));
    }

    public static Uri ParseDownloadLink(string html)
    {
        var candidates = LinkPattern().Matches(html).Select(match => Uri.TryCreate(match.Groups[1].Value, UriKind.Absolute, out var uri) ? uri : null)
            .Where(uri => uri is not null && IsOfficialFirmwareUri(uri)).Cast<Uri>().Distinct().ToArray();
        return candidates.Length == 1
            ? candidates[0]
            : throw new FormatException("Sony support page has no unambiguous official PS3 firmware link.");
    }

    public static bool IsOfficialFirmwareUri(Uri uri) => uri.IsAbsoluteUri && uri.Scheme == Uri.UriSchemeHttp &&
        Regex.IsMatch(uri.Host, @"^dus\d{2}\.ps3\.update\.playstation\.net$", RegexOptions.CultureInvariant) &&
        uri.AbsolutePath.StartsWith("/update/ps3/image/", StringComparison.Ordinal) &&
        uri.AbsolutePath.EndsWith("/PS3UPDAT.PUP", StringComparison.OrdinalIgnoreCase) &&
        string.IsNullOrEmpty(uri.UserInfo) && uri.OriginalString.StartsWith($"http://{uri.Host}/", StringComparison.OrdinalIgnoreCase) &&
        string.IsNullOrEmpty(uri.Query) && string.IsNullOrEmpty(uri.Fragment);

    [GeneratedRegex("""href\s*=\s*["'](https?://[^"'<>\s]+/PS3UPDAT\.PUP)["']""", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex LinkPattern();
}
