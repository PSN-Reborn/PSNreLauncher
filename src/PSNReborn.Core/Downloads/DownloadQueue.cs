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
    private CancellationTokenSource? activeDownload;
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
        cancellationToken.ThrowIfCancellationRequested();
        DownloadTask queued;
        lock (sync)
        {
            ObjectDisposedException.ThrowIf(disposed, this);
            destination = Path.GetFullPath(destination);
            EnsureDestinationAvailable(destination);
            queued = new DownloadTask(tasks.Count, source, destination, DownloadState.Queued, null);
            tasks.Add(queued);
            worker ??= Task.Run(DrainAsync);
        }
        await PersistAsync();
        return queued;
    }

    public async Task CancelAsync(int id, CancellationToken cancellationToken = default)
    {
        cancellationToken.ThrowIfCancellationRequested();
        lock (sync)
        {
            ObjectDisposedException.ThrowIf(disposed, this);
            var task = tasks[id];
            if (task.State == DownloadState.Downloading)
            {
                activeDownload!.Cancel();
                return;
            }
            if (task.State != DownloadState.Queued)
                return;
            tasks[id] = task with { State = DownloadState.Cancelled, Error = "Cancelled by user." };
        }
        await PersistAsync();
    }

    public async Task RetryAsync(int id, CancellationToken cancellationToken = default)
    {
        cancellationToken.ThrowIfCancellationRequested();
        lock (sync)
        {
            ObjectDisposedException.ThrowIf(disposed, this);
            var task = tasks[id];
            if (task.State is not (DownloadState.Failed or DownloadState.Cancelled))
                throw new InvalidOperationException("Only failed or cancelled downloads can be retried.");
            EnsureDestinationAvailable(task.Destination);
            tasks[id] = task with { State = DownloadState.Queued, Error = null, Received = 0, Total = null };
            worker ??= Task.Run(DrainAsync);
        }
        await PersistAsync();
    }

    private void EnsureDestinationAvailable(string destination)
    {
        var comparison = OperatingSystem.IsWindows() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal;
        if (tasks.Any(task => string.Equals(task.Destination, destination, comparison) &&
                task.State is DownloadState.Queued or DownloadState.Downloading))
            throw new InvalidOperationException("A download already targets this file.");
    }

    private async Task DrainAsync()
    {
        while (true)
        {
            DownloadTask task;
            CancellationTokenSource cancellation;
            lock (sync)
            {
                var index = tasks.FindIndex(task => task.State == DownloadState.Queued);
                if (disposed || index < 0)
                {
                    worker = null;
                    return;
                }
                task = tasks[index] with { State = DownloadState.Downloading };
                tasks[index] = task;
                activeDownload = cancellation = new CancellationTokenSource();
            }
            var progress = new InlineProgress(value =>
            {
                lock (sync)
                    tasks[task.Id] = tasks[task.Id] with { Received = value.Received, Total = value.Total };
            });
            try
            {
                var result = await client.DownloadAsync(task.Source, task.Destination, progress: progress, cancellationToken: cancellation.Token);
                task = task with { State = DownloadState.Completed, Received = result.Bytes, Total = result.Bytes };
            }
            catch (OperationCanceledException) when (cancellation.IsCancellationRequested)
            {
                task = task with { State = DownloadState.Cancelled, Error = "Download cancelled." };
            }
            catch (Exception error)
            {
                task = task with { State = DownloadState.Failed, Error = error.Message };
            }
            lock (sync)
            {
                tasks[task.Id] = task;
                activeDownload = null;
                cancellation.Dispose();
            }
            await PersistAsync();
        }
    }

    private sealed class InlineProgress(Action<DownloadProgress> report) : IProgress<DownloadProgress>
    {
        public void Report(DownloadProgress value) => report(value);
    }

    private async Task PersistAsync()
    {
        if (HistoryError is not null) return;
        await historyGate.WaitAsync();
        var temporary = historyPath + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(historyPath)!);
            await using (var stream = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None, 4096, true))
                await JsonSerializer.SerializeAsync(stream, Tasks);
            File.Move(temporary, historyPath, overwrite: true);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        { HistoryError = $"Could not save download history: {error.Message}"; }
        finally
        {
            try
            {
                File.Delete(temporary);
            }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException)
            {
                HistoryError ??= $"Could not clean up download history: {error.Message}";
            }
            finally
            {
                historyGate.Release();
            }
        }
    }

    public async ValueTask DisposeAsync()
    {
        Task? pending;
        lock (sync)
        {
            if (disposed)
                return;
            disposed = true;
            activeDownload?.Cancel();
            pending = worker;
        }
        if (pending is not null)
            await pending;
        await PersistAsync();
    }
}
