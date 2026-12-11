using System.Net;
using System.Net.Http.Headers;
using PSNReborn.Core.Downloads;
using Xunit;

namespace PSNReborn.Core.Tests;

public sealed class DownloadTests : IDisposable
{
    private readonly string root = Path.Combine(Path.GetTempPath(), "PSN downloads 测试 " + Guid.NewGuid());

    [Fact]
    public async Task StreamsAndChecksumsBeforeAtomicMove()
    {
        var data = new byte[300_000];
        Random.Shared.NextBytes(data);
        using var http = new HttpClient(new StubHandler(data));
        var client = new DownloadClient(http);
        var destination = Path.Combine(root, "nested", "file.bin");
        var progress = new List<DownloadProgress>();
        var result = await client.DownloadAsync(new Uri("https://example.test/file"), destination,
            Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(data)), new InlineProgress(progress.Add));
        Assert.Equal(data, await File.ReadAllBytesAsync(destination));
        Assert.Equal(destination, result.Destination);
        Assert.Equal((long)data.Length, progress.Last().Received);
        Assert.Empty(Directory.GetFiles(Path.GetDirectoryName(destination)!, "*.download"));
    }

    [Fact]
    public async Task WrongChecksumLeavesNoDestination()
    {
        using var http = new HttpClient(new StubHandler([1, 2, 3]));
        var client = new DownloadClient(http);
        var destination = Path.Combine(root, "file.bin");
        await Assert.ThrowsAsync<InvalidDataException>(() => client.DownloadAsync(
            new Uri("https://example.test/file"), destination, new string('0', 64)));
        Assert.False(File.Exists(destination));
    }

    [Theory]
    [InlineData(206)]
    [InlineData(200)]
    [InlineData(416)]
    public async Task RetriesInterruptedTransferWithValidatedRangeOrFullReplacement(int status)
    {
        using var handler = new ResumeHandler((HttpStatusCode)status);
        using var http = new HttpClient(handler);
        var source = new Uri("https://example.test/resume");
        var client = new DownloadClient(http);
        var destination = Path.Combine(root, "resume.bin");
        var id = Guid.NewGuid();
        var progress = new InlineProgress(_ => { });
        await Assert.ThrowsAsync<InvalidDataException>(() => client.ResumeAsync(source, destination, id, progress, default));
        Assert.False(File.Exists(destination));
        var result = await client.ResumeAsync(source, destination, id, progress, default);
        byte[] expected = status == 206 ? [1, 2, 3, 4] : [5, 6, 7, 8];
        Assert.Equal(expected, await File.ReadAllBytesAsync(result.Destination));
        Assert.Single(Directory.GetFiles(root));
    }

    private sealed class ResumeHandler(HttpStatusCode status) : HttpMessageHandler
    {
        private int requests;
        private readonly EntityTagHeaderValue tag = new("\"first\"");

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            requests++;
            if (requests == 2)
            {
                Assert.Equal("bytes=2-", request.Headers.Range?.ToString());
                Assert.Equal(tag, request.Headers.IfRange?.EntityTag);
                switch (status)
                {
                    case HttpStatusCode.PartialContent:
                        var tail = new ByteArrayContent([3, 4]);
                        tail.Headers.ContentRange = new ContentRangeHeaderValue(2, 3, 4);
                        return Task.FromResult(new HttpResponseMessage(status) { Content = tail, Headers = { ETag = tag } });
                    case HttpStatusCode.RequestedRangeNotSatisfiable:
                        return Task.FromResult(new HttpResponseMessage(status));
                }
            }
            else
            {
                Assert.Null(request.Headers.Range);
            }
            var body = new ByteArrayContent(requests == 1 ? [1, 2] : [5, 6, 7, 8]);
            body.Headers.ContentLength = 4;
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = body, Headers = { ETag = tag } });
        }
    }

    public void Dispose()
    {
        if (Directory.Exists(root))
            Directory.Delete(root, true);
    }

    private sealed class InlineProgress(Action<DownloadProgress> report) : IProgress<DownloadProgress>
    {
        public void Report(DownloadProgress value) => report(value);
    }

    private sealed class StubHandler(byte[] data) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(data) });
    }
}
