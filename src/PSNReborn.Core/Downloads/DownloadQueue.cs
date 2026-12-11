using System.Text.Json;

namespace PSNReborn.Core.Downloads;

public enum DownloadState { Queued, Downloading, Completed, Cancelled, Failed }
public sealed record DownloadTask(int Id, Uri Source, string Destination, DownloadState State, string? Error,
    long Received = 0, long? Total = null);

public sealed class DownloadQueue : IAsyncDisposable
{
    private readonly DownloadClient client;
    private readonly string historyPath;
    private readonly List<DownloadTask> tasks = [];
    private readonly SemaphoreSlim historyGate = new(1, 1);
    private readonly object sync = new();
    private CancellationTokenSource cancellation = new();
    private Task? worker;
    private bool disposed;

    public DownloadQueue(DownloadClient client, string dataDirectory) =>
        (this.client, historyPath) = (client, Path.Combine(Path.GetFullPath(dataDirectory), "download-history.json"));

    public IReadOnlyList<DownloadTask> Tasks { get { lock (sync) return tasks.ToArray(); } }
    public string? HistoryError { get; private set; }

    public async Task LoadAsync(CancellationToken cancellationToken = default)
    {
        if (!File.Exists(historyPath)) return;
        try
        {
            await using var stream = File.OpenRead(historyPath);
            var restored = await JsonSerializer.DeserializeAsync<List<DownloadTask>>(stream, cancellationToken: cancellationToken) ?? [];
            lock (sync) tasks.AddRange(restored.Select(task => task.State is DownloadState.Queued or DownloadState.Downloading
                ? task with { State = DownloadState.Cancelled, Error = "Interrupted by launcher shutdown. Retry to restart download." } : task));
        }
        catch (Exception error) when (error is IOException or JsonException)
        { HistoryError = $"Could not restore download history: {error.Message}"; }
    }

    public async Task<DownloadTask> EnqueueAsync(Uri source, string destination, CancellationToken cancellationToken = default)
    {
        lock (sync)
        {
            if (disposed) throw new ObjectDisposedException(nameof(DownloadQueue));
            destination = Path.GetFullPath(destination);
            if (tasks.Any(task => task.Destination == destination && task.State is DownloadState.Queued or DownloadState.Downloading))
                throw new InvalidOperationException("A download already targets this file.");
            tasks.Add(new DownloadTask(tasks.Count, source, destination, DownloadState.Queued, null));
        }
        await PersistAsync(cancellationToken);
        lock (sync) worker ??= DrainAsync(cancellation.Token);
        return Tasks[^1];
    }

    public async Task CancelAsync(int id, CancellationToken cancellationToken = default)
    {
        lock (sync)
        {
            var task = tasks[id];
            if (task.State == DownloadState.Downloading) { cancellation.Cancel(); return; }
            if (task.State == DownloadState.Queued) tasks[id] = task with { State = DownloadState.Cancelled, Error = "Cancelled by user." };
        }
        await PersistAsync(cancellationToken);
    }

    public async Task RetryAsync(int id, CancellationToken cancellationToken = default)
    {
        lock (sync)
        {
            var task = tasks[id];
            if (task.State is not (DownloadState.Failed or DownloadState.Cancelled))
                throw new InvalidOperationException("Only failed or cancelled downloads can be retried.");
            tasks[id] = task with { State = DownloadState.Queued, Error = null, Received = 0, Total = null };
        }
        await PersistAsync(cancellationToken);
        lock (sync) worker ??= DrainAsync(cancellation.Token);
    }

    private async Task DrainAsync(CancellationToken stop)
    {
        try
        {
            while (!stop.IsCancellationRequested)
            {
                int index;
                lock (sync) index = tasks.FindIndex(task => task.State == DownloadState.Queued);
                if (index < 0) return;
                DownloadTask task;
                lock (sync) { task = tasks[index]; tasks[index] = task with { State = DownloadState.Downloading }; }
                try
                {
                    var progress = new Progress<DownloadProgress>(value => { lock (sync) tasks[index] = tasks[index] with { Received = value.Received, Total = value.Total }; });
                    var result = await client.DownloadAsync(task.Source, task.Destination, progress: progress, cancellationToken: stop);
                    lock (sync) tasks[index] = tasks[index] with { State = DownloadState.Completed, Received = result.Bytes, Total = result.Bytes };
                }
                catch (OperationCanceledException error) { lock (sync) tasks[index] = tasks[index] with { State = DownloadState.Cancelled, Error = error.Message }; }
                catch (Exception error) { lock (sync) tasks[index] = tasks[index] with { State = DownloadState.Failed, Error = error.Message }; }
                await PersistAsync();
            }
        }
        finally { lock (sync) worker = null; }
    }

    private async Task PersistAsync(CancellationToken cancellationToken = default)
    {
        if (HistoryError is not null) return;
        await historyGate.WaitAsync(cancellationToken);
        var temporary = historyPath + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(historyPath)!);
            await using (var stream = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None, 4096, true))
                await JsonSerializer.SerializeAsync(stream, Tasks, cancellationToken: cancellationToken);
            File.Move(temporary, historyPath, overwrite: true);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        { HistoryError = $"Could not save download history: {error.Message}"; }
        finally { if (File.Exists(temporary)) File.Delete(temporary); historyGate.Release(); }
    }

    public async ValueTask DisposeAsync()
    {
        lock (sync) { disposed = true; cancellation.Cancel(); }
        if (worker is not null) await worker;
        await PersistAsync();
        cancellation.Dispose(); historyGate.Dispose();
    }
}
