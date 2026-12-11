using System.Net;
using System.Text.Json;
using PSNReborn.Core.Downloads;
using Xunit;

namespace PSNReborn.Core.Tests;

public sealed class DownloadQueueTests : IAsyncDisposable
{
    private readonly string root = Path.Combine(Path.GetTempPath(), "PSN queue 测试 " + Guid.NewGuid());

    [Fact]
    public async Task PersistsAndRestoresCompletion()
    {
        var destination = Path.Combine(root, "data", "result.bin");
        using var http = new HttpClient(new Handler([1, 2, 3]));
        await using (var queue = new DownloadQueue(new DownloadClient(http), Path.Combine(root, "data")))
        {
            await queue.EnqueueAsync(new Uri("https://example.test/a"), destination);
            await WaitForAsync(() => queue.Tasks.Single().State == DownloadState.Completed);
        }
        await using var restored = new DownloadQueue(new DownloadClient(http), Path.Combine(root, "data"));
        await restored.LoadAsync();
        Assert.Equal(DownloadState.Completed, restored.Tasks.Single().State);
        Assert.Equal([1, 2, 3], await File.ReadAllBytesAsync(destination));
    }

    [Fact]
    public async Task MigratesInterruptedFlutterDownloadAndPreservesOriginalHistory()
    {
        Directory.CreateDirectory(root);
        var legacy = Path.Combine(root, "shared_preferences.json");
        var destination = Path.Combine(root, "ゲーム.pkg");
        var history = JsonSerializer.Serialize(new[] { new { uri = "https://example.test/game", destination, state = "downloading" } });
        var preferences = JsonSerializer.Serialize(new Dictionary<string, string> { ["flutter.download_history"] = history });
        await File.WriteAllTextAsync(legacy, preferences);
        using var http = new HttpClient(new Handler([]));
        await using (var queue = new DownloadQueue(new DownloadClient(http), root))
        {
            await queue.LoadAsync(legacy);
            var task = Assert.Single(queue.Tasks);
            Assert.Equal(destination, task.Destination);
            Assert.Equal(DownloadState.Cancelled, task.State);
            Assert.True(task.CanRetry);
            Assert.Null(queue.HistoryError);
        }
        Assert.Equal(preferences, await File.ReadAllTextAsync(legacy));
        await using var restored = new DownloadQueue(new DownloadClient(http), root);
        await restored.LoadAsync();
        Assert.Equal(DownloadState.Cancelled, Assert.Single(restored.Tasks).State);
    }

    [Fact]
    public async Task BrokenHistoryDoesNotOverwriteFile()
    {
        var data = Path.Combine(root, "data");
        Directory.CreateDirectory(data);
        var history = Path.Combine(data, "download-history.json");
        await File.WriteAllTextAsync(history, "{broken");
        await using var queue = new DownloadQueue(new DownloadClient(new HttpClient(new Handler([]))), data);
        await queue.LoadAsync();
        Assert.NotNull(queue.HistoryError);
        Assert.Equal("{broken", await File.ReadAllTextAsync(history));
    }

    private static async Task WaitForAsync(Func<bool> condition)
    {
        for (var attempt = 0; attempt < 100 && !condition(); attempt++) await Task.Delay(10);
        Assert.True(condition());
    }

    public async ValueTask DisposeAsync()
    {
        await Task.CompletedTask;
        if (Directory.Exists(root)) Directory.Delete(root, true);
    }

    private sealed class Handler(byte[] data) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(data) });
    }
}
