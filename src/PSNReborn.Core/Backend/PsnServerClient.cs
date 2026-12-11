using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;

namespace PSNReborn.Core.Backend;

public sealed record PsnServerSession(string AccessToken, string RefreshToken, DateTimeOffset ExpiresAt)
{
    public override string ToString() => nameof(PsnServerSession);
}

public sealed class PsnServerClient(HttpClient http, Uri baseUri)
{
    private readonly Uri root = Normalize(baseUri);
    private PsnServerSession? session;

    public bool IsSignedIn => session is not null;
    public Uri ServerAddress => root;
    public PsnServerSession? Session => session;

    public void RestoreSession(PsnServerSession saved)
    {
        if (string.IsNullOrWhiteSpace(saved.AccessToken) || string.IsNullOrWhiteSpace(saved.RefreshToken))
            throw new InvalidDataException("Saved PSNserver session is invalid.");
        session = saved;
    }

    public async Task<bool> IsReadyAsync(CancellationToken cancellationToken = default)
    {
        using var response = await http.GetAsync(new Uri(root, "readyz"), cancellationToken);
        return response.IsSuccessStatusCode;
    }

    public async Task LoginAsync(string email, string password, string clientId,
        CancellationToken cancellationToken = default)
    {
        using var response = await SendJsonAsync(HttpMethod.Post, "v1/auth/login", new { email, password, client_id = clientId }, false, cancellationToken);
        session = await ReadSessionAsync(response, cancellationToken);
    }

    private static async Task<PsnServerSession> ReadSessionAsync(HttpResponseMessage response, CancellationToken cancellationToken)
    {
        response.EnsureSuccessStatusCode();
        var body = await response.Content.ReadFromJsonAsync<JsonElement>(cancellationToken: cancellationToken);
        var access = body.GetProperty("access_token").GetString();
        var refresh = body.GetProperty("refresh_token").GetString();
        var expiresIn = body.GetProperty("expires_in").GetInt64();
        if (string.IsNullOrWhiteSpace(access) || string.IsNullOrWhiteSpace(refresh) || expiresIn <= 0)
            throw new InvalidDataException("PSNserver returned an invalid session.");
        return new PsnServerSession(access, refresh, DateTimeOffset.UtcNow.AddSeconds(expiresIn));
    }

    public async Task LogoutAsync(CancellationToken cancellationToken = default)
    {
        if (session is null)
            return;
        await RefreshIfExpiredAsync(cancellationToken);
        using var response = await SendJsonAsync(HttpMethod.Post, "v1/auth/logout", null, true, cancellationToken);
        if (response.StatusCode != HttpStatusCode.Unauthorized)
            response.EnsureSuccessStatusCode();
        session = null;
    }

    public async Task<JsonElement> GetProfileAsync(CancellationToken cancellationToken = default)
    {
        await RefreshIfExpiredAsync(cancellationToken);
        using var response = await SendJsonAsync(HttpMethod.Get, "v1/profile", null, true, cancellationToken);
        if (response.StatusCode == HttpStatusCode.Unauthorized)
            session = null;
        response.EnsureSuccessStatusCode();
        return await response.Content.ReadFromJsonAsync<JsonElement>(cancellationToken: cancellationToken);
    }

    private async Task RefreshIfExpiredAsync(CancellationToken cancellationToken)
    {
        if (session is not { } current || current.ExpiresAt > DateTimeOffset.UtcNow.AddSeconds(5))
            return;
        using var response = await SendJsonAsync(HttpMethod.Post, "v1/auth/refresh", new { refresh_token = current.RefreshToken }, false, cancellationToken);
        if (response.StatusCode == HttpStatusCode.Unauthorized)
            session = null;
        session = await ReadSessionAsync(response, cancellationToken);
    }

    private async Task<HttpResponseMessage> SendJsonAsync(HttpMethod method, string path, object? body, bool authenticated,
        CancellationToken cancellationToken)
    {
        if (authenticated && session is null)
            throw new InvalidOperationException("Sign in before using PSNserver account features.");
        using var request = new HttpRequestMessage(method, new Uri(root, path));
        request.Headers.Accept.ParseAdd("application/json");
        if (authenticated)
            request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", session!.AccessToken);
        if (body is not null)
            request.Content = new StringContent(JsonSerializer.Serialize(body), Encoding.UTF8, "application/json");
        return await http.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, cancellationToken);
    }

    private static Uri Normalize(Uri uri) => uri.IsAbsoluteUri && (uri.Scheme == Uri.UriSchemeHttps || uri.Scheme == Uri.UriSchemeHttp && uri.IsLoopback) &&
        uri.UserInfo.Length == 0 && uri.Query.Length == 0 && uri.Fragment.Length == 0
        ? new Uri(uri.AbsoluteUri.TrimEnd('/') + "/")
        : throw new ArgumentException("PSNserver requires HTTPS, or HTTP on loopback, without credentials, query, or fragment.", nameof(uri));

}
