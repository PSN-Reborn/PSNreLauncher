using System.Net;
using PSNReborn.Core.Downloads;

namespace PSNReborn.Core.Updates;

public static class GitHubAssetDownload
{
    public static async Task<DownloadResult> DownloadAsync(HttpClient http, ReleaseAsset asset, string destination,
        CancellationToken cancellationToken = default)
    {
        if (!IsHttpsHost(asset.Source, "github.com"))
            throw new InvalidDataException("Release assets must originate from GitHub Releases.");
        using var client = new HttpClient(new ReleaseAssetHandler(http));
        return await new DownloadClient(client).DownloadAsync(asset.Source, destination, asset.Sha256,
            cancellationToken: cancellationToken);
    }

    private static bool IsHttpsHost(Uri uri, string host) => uri.IsAbsoluteUri && uri.Scheme == Uri.UriSchemeHttps &&
        uri.IsDefaultPort && uri.Host == host && uri.UserInfo.Length == 0 && uri.Fragment.Length == 0;

    private sealed class ReleaseAssetHandler(HttpClient http) : HttpMessageHandler
    {
        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            using var original = new HttpRequestMessage(HttpMethod.Get, request.RequestUri!);
            original.Headers.AcceptEncoding.ParseAdd("identity");
            var response = await http.SendAsync(original, HttpCompletionOption.ResponseHeadersRead, cancellationToken);
            if (response.StatusCode is not (HttpStatusCode.Found or HttpStatusCode.TemporaryRedirect))
                return response;

            var location = response.Headers.Location;
            response.Dispose();
            if (location is null || !IsHttpsHost(location, "release-assets.githubusercontent.com"))
                throw new InvalidDataException("Unexpected GitHub release asset redirect.");
            using var redirected = new HttpRequestMessage(HttpMethod.Get, location);
            redirected.Headers.AcceptEncoding.ParseAdd("identity");
            return await http.SendAsync(redirected, HttpCompletionOption.ResponseHeadersRead, cancellationToken);
        }
    }
}
