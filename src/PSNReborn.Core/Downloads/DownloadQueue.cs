using System.Text.Json;
using PSNReborn.Core.Settings;

namespace PSNReborn.Core.Downloads;

public enum DownloadState { Queued, Downloading, Completed, Cancelled, Failed }
public sealed record DownloadTask(int Id, Uri Source, string Destination, DownloadState State, string? Error,
    long Received = 0, long? Total = null, double BytesPerSecond = 0, Guid TransferId = default)
{
    public bool CanCancel => State is DownloadState.Queued or DownloadState.Downloading;
    public bool CanRetry => Source.Scheme == Uri.UriSchemeHttps && Source.UserInfo.Length == 0 &&
        Path.IsPathFullyQualified(Destination) && (State is DownloadState.Failed or DownloadState.Cancelled);
    public string ProgressText => Total is > 0 ? $"{Received:N0} / {Total:N0} bytes · {BytesPerSecond / 1048576d:F1} MiB/s" : $"{Received:N0} bytes";
}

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

    public Task LoadAsync(CancellationToken cancellationToken = default) => LoadAsync(null, cancellationToken);

    public async Task LoadAsync(string? legacyPreferencesPath, CancellationToken cancellationToken = default)
    {
        var existingHistory = File.Exists(historyPath);
        try
        {
            var restored = existingHistory
                ? JsonSerializer.Deserialize<DownloadTask[]>(await File.ReadAllTextAsync(historyPath, cancellationToken))
                    ?? throw new InvalidDataException("Download history is null.")
                : await ReadLegacyHistoryAsync(legacyPreferencesPath, cancellationToken);
            if (restored.Any(task => task is null || task.Source is null || !task.Source.IsAbsoluteUri ||
                    string.IsNullOrWhiteSpace(task.Destination) || !Enum.IsDefined(task.State)))
                throw new InvalidDataException("Invalid download history entry.");
            lock (sync)
            {
                if (tasks.Count != 0)
                    throw new InvalidOperationException("Load download history before starting the queue.");
                tasks.AddRange(restored.Select((task, index) => task.State is DownloadState.Queued or DownloadState.Downloading
                    ? task with { Id = index, State = DownloadState.Cancelled, BytesPerSecond = 0, Error = "Interrupted by launcher shutdown. Retry to continue download." }
                    : task with { Id = index, BytesPerSecond = 0 }));
            }
            if (!existingHistory && restored.Length > 0)
                await PersistAsync(overwrite: false);
        }
        catch (Exception error) when (error is IOException or InvalidDataException or JsonException or UnauthorizedAccessException or
            InvalidOperationException or FormatException or KeyNotFoundException)
        {
            HistoryError = $"Could not restore download history: {error.Message}";
        }
    }

    private static async Task<DownloadTask[]> ReadLegacyHistoryAsync(string? path, CancellationToken cancellationToken)
    {
        if (path is null || !File.Exists(path))
            return [];
        await using var stream = File.OpenRead(path);
        using var preferences = await JsonDocument.ParseAsync(stream, cancellationToken: cancellationToken);
        var raw = LegacyPreferences.Find(preferences.RootElement, "download_history")?.GetString();
        if (raw is null)
            return [];
        using var history = JsonDocument.Parse(raw);
        return history.RootElement.EnumerateArray().Select((entry, index) =>
        {
            var source = new Uri(entry.GetProperty("uri").GetString() ?? "", UriKind.Absolute);
            var destination = entry.GetProperty("destination").GetString() ?? "";
            var state = entry.GetProperty("state").GetString() switch
            {
                "queued" => DownloadState.Queued,
                "downloading" => DownloadState.Downloading,
                "completed" => DownloadState.Completed,
                "cancelled" => DownloadState.Cancelled,
                "failed" => DownloadState.Failed,
                _ => throw new InvalidDataException("Unknown legacy download state.")
            };
            var error = entry.TryGetProperty("error", out var value) ? value.GetString() : null;
            return new DownloadTask(index, source, destination, state, error);
        }).ToArray();
    }

    public async Task<DownloadTask> EnqueueAsync(Uri source, string destination, CancellationToken cancellationToken = default)
    {
        cancellationToken.ThrowIfCancellationRequested();
        if (!source.IsAbsoluteUri || source.Scheme != Uri.UriSchemeHttps || source.UserInfo.Length != 0)
            throw new ArgumentException("Queue downloads require an HTTPS URL without credentials.", nameof(source));
        DownloadTask queued;
        lock (sync)
        {
            ObjectDisposedException.ThrowIf(disposed, this);
            destination = Path.GetFullPath(destination);
            EnsureDestinationAvailable(destination);
            queued = new DownloadTask(tasks.Count, source, destination, DownloadState.Queued, null, TransferId: Guid.NewGuid());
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
            if (!task.CanRetry)
                throw new InvalidOperationException("Only failed or cancelled HTTPS downloads can be retried.");
            EnsureDestinationAvailable(task.Destination);
            tasks[id] = task with
            {
                State = DownloadState.Queued,
                Error = null,
                BytesPerSecond = 0,
                TransferId = task.TransferId == Guid.Empty ? Guid.NewGuid() : task.TransferId
            };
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
                    tasks[task.Id] = tasks[task.Id] with { Received = value.Received, Total = value.Total, BytesPerSecond = value.BytesPerSecond };
            });
            try
            {
                // Record the transfer ID before writing partial bytes to disk.
                await PersistAsync();
                var result = HistoryError is null
                    ? await client.ResumeAsync(task.Source, task.Destination, task.TransferId, progress, cancellation.Token)
                    : await client.DownloadAsync(task.Source, task.Destination, progress: progress, cancellationToken: cancellation.Token);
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
                if (task.State != DownloadState.Completed)
                    task = task with { Received = tasks[task.Id].Received, Total = tasks[task.Id].Total };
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

    private async Task PersistAsync(bool overwrite = true)
    {
        if (HistoryError is not null) return;
        await historyGate.WaitAsync();
        var temporary = historyPath + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(historyPath)!);
            await using (var stream = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None, 4096, true))
                await JsonSerializer.SerializeAsync(stream, Tasks);
            File.Move(temporary, historyPath, overwrite);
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
        if (Tasks.Count != 0)
            await PersistAsync();
    }
}
