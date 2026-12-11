using System.Net;
using System.Text;
using PSNReborn.Core.Backend;
using Xunit;

namespace PSNReborn.Core.Tests;

public sealed class PsnServerClientTests
{
    [Fact]
    public async Task UsesDocumentedLoginBearerProfileAndLogoutEndpoints()
    {
        var handler = new Handler();
        using var http = new HttpClient(handler);
        var client = new PsnServerClient(http, new Uri("https://localhost:8080"));
        await client.LoginAsync("user@example.test", "password", "desktop");
        Assert.True(client.IsSignedIn);
        var profile = await client.GetProfileAsync();
        Assert.Equal("tester", profile.GetProperty("online_id").GetString());
        await client.LogoutAsync();
        Assert.False(client.IsSignedIn);
        Assert.Equal(["POST /v1/auth/login", "GET /v1/profile", "POST /v1/auth/logout"], handler.Requests);
    }

    [Fact]
    public async Task RestoredExpiredSessionRotatesBeforeProfileRequest()
    {
        var handler = new Handler();
        using var http = new HttpClient(handler);
        var client = new PsnServerClient(http, new Uri("https://localhost:8080"));
        client.RestoreSession(new PsnServerSession("expired", "saved-refresh", DateTimeOffset.UnixEpoch));

        await client.GetProfileAsync();

        Assert.Equal("refresh", client.Session?.RefreshToken);
        Assert.Equal(["POST /v1/auth/refresh", "GET /v1/profile"], handler.Requests);
    }

    private sealed class Handler : HttpMessageHandler
    {
        public List<string> Requests { get; } = [];

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            var path = request.RequestUri!.AbsolutePath;
            Requests.Add($"{request.Method} {path}");
            Assert.Equal(path is "/v1/auth/login" or "/v1/auth/refresh" ? null : "access", request.Headers.Authorization?.Parameter);
            if (path == "/v1/auth/refresh")
                Assert.Equal("{\"refresh_token\":\"saved-refresh\"}", await request.Content!.ReadAsStringAsync(cancellationToken));
            var body = path switch
            {
                "/v1/auth/login" or "/v1/auth/refresh" => "{\"access_token\":\"access\",\"refresh_token\":\"refresh\",\"expires_in\":3600}",
                "/v1/profile" => "{\"online_id\":\"tester\"}",
                _ => "{}"
            };
            return new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(body, Encoding.UTF8, "application/json")
            };
        }
    }
}
