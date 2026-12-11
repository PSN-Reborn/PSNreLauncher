using System.Text.Json;
using PSNReborn.Core.Settings;
using Xunit;

namespace PSNReborn.Core.Tests;

public sealed class SettingsTests : IDisposable
{
    private readonly string root = Path.Combine(Path.GetTempPath(), "PSN settings 测试 " + Guid.NewGuid());

    [Fact]
    public async Task RoundTripPreservesUnicodePathsAndAppearance()
    {
        var store = new SettingsStore(Path.Combine(root, "settings.json"));
        var settings = new LauncherSettings
        {
            ThemeMode = "dark",
            SetupComplete = true,
            GameDirectories = ["games/测试", "games/with spaces"]
        };
        await store.SaveAsync(settings);
        var loaded = await store.LoadAsync();
        Assert.Equal(settings.ThemeMode, loaded.ThemeMode);
        Assert.Equal(settings.GameDirectories, loaded.GameDirectories);
        Assert.True(loaded.SetupComplete);
        Assert.Single(Directory.GetFiles(root));
    }

    [Fact]
    public async Task CancelledWritePreservesPreviousSettings()
    {
        var store = new SettingsStore(Path.Combine(root, "settings.json"));
        await store.SaveAsync(new LauncherSettings { ThemeMode = "dark" });
        using var cancellation = new CancellationTokenSource();
        cancellation.Cancel();
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() =>
            store.SaveAsync(new LauncherSettings { ThemeMode = "light" }, cancellation.Token));
        Assert.Equal("dark", (await store.LoadAsync()).ThemeMode);
    }

    [Fact]
    public async Task CorruptSettingsAreReportedAndPreserved()
    {
        Directory.CreateDirectory(root);
        var path = Path.Combine(root, "settings.json");
        await File.WriteAllTextAsync(path, "{broken");
        await Assert.ThrowsAsync<JsonException>(() => new SettingsStore(path).LoadAsync());
        Assert.Equal("{broken", await File.ReadAllTextAsync(path));
    }

    [Fact]
    public void LegacyPreferencesPreserveLibraryAndSetup()
    {
        using var json = JsonDocument.Parse("""
            {"flutter.theme_mode":"light","flutter.setup_complete":true,
             "flutter.game_directories":["D:/Games/测试"],"flutter.download_history":"[]"}
            """);
        var migrated = LegacyPreferences.Read(json.RootElement);
        Assert.Equal("light", migrated.ThemeMode);
        Assert.True(migrated.SetupComplete);
        Assert.Equal("D:/Games/测试", Assert.Single(migrated.GameDirectories));
    }

    public void Dispose()
    {
        if (Directory.Exists(root))
            Directory.Delete(root, recursive: true);
    }
}
