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

    private sealed class Handler : HttpMessageHandler
    {
        public List<string> Requests { get; } = [];

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            Requests.Add($"{request.Method} {request.RequestUri!.AbsolutePath}");
            Assert.Equal(request.RequestUri.AbsolutePath == "/v1/auth/login" ? null : "access", request.Headers.Authorization?.Parameter);
            var body = request.RequestUri.AbsolutePath switch
            {
                "/v1/auth/login" => "{\"access_token\":\"access\",\"refresh_token\":\"refresh\",\"expires_in\":3600}",
                "/v1/profile" => "{\"online_id\":\"tester\"}",
                _ => "{}"
            };
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(body, Encoding.UTF8, "application/json")
            });
        }
    }
}
