using System.Text.Json;

namespace PSNReborn.Core.Settings;

/// <summary>Stores preferences separately from game data. Invalid files are never overwritten on load.</summary>
public sealed class SettingsStore(string path)
{
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web)
    {
        WriteIndented = true
    };
    private readonly string filePath = Path.GetFullPath(path);
    private readonly SemaphoreSlim writes = new(1, 1);

    public async Task<LauncherSettings> LoadAsync(CancellationToken cancellationToken = default)
    {
        if (!File.Exists(filePath))
            return new LauncherSettings();
        await using var stream = File.OpenRead(filePath);
        var settings = await JsonSerializer.DeserializeAsync<LauncherSettings>(stream, JsonOptions, cancellationToken)
            ?? throw new InvalidDataException("Settings file contains null.");
        settings.Validate();
        return settings;
    }

    public Task SaveAsync(LauncherSettings settings, CancellationToken cancellationToken = default) =>
        WriteAsync(settings, overwrite: true, cancellationToken);

    internal Task CreateAsync(LauncherSettings settings, CancellationToken cancellationToken) =>
        WriteAsync(settings, overwrite: false, cancellationToken);

    private async Task WriteAsync(LauncherSettings settings, bool overwrite, CancellationToken cancellationToken)
    {
        settings.Validate();
        await writes.WaitAsync(cancellationToken);
        var temporary = filePath + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(filePath)!);
            await using (var stream = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write,
                FileShare.None, 4096, FileOptions.Asynchronous | FileOptions.WriteThrough))
            {
                await JsonSerializer.SerializeAsync(stream, settings, JsonOptions, cancellationToken);
                await stream.FlushAsync(cancellationToken);
            }
            cancellationToken.ThrowIfCancellationRequested();
            File.Move(temporary, filePath, overwrite);
        }
        finally
        {
            try
            {
                if (File.Exists(temporary))
                    File.Delete(temporary);
            }
            finally
            {
                writes.Release();
            }
        }
    }
}
