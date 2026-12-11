using System.Net;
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
