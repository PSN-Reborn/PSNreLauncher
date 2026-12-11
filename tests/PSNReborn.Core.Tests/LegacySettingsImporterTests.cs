using PSNReborn.Core.Settings;
using Xunit;

namespace PSNReborn.Core.Tests;

public sealed class LegacySettingsImporterTests : IDisposable
{
    private readonly string root = Path.Combine(Path.GetTempPath(), "PSN legacy 测试 " + Guid.NewGuid());

    [Fact]
    public async Task ImportsExplicitLegacyFileWithoutDeletingSource()
    {
        var legacy = Path.Combine(root, "legacy.json");
        var destination = Path.Combine(root, "settings.json");
        Directory.CreateDirectory(root);
        await File.WriteAllTextAsync(legacy, "{\"flutter.setup_complete\":true,\"flutter.theme_mode\":\"dark\",\"flutter.game_directories\":[\"games/测试\"]}");
        Assert.True(await LegacySettingsImporter.TryImportFileAsync(legacy, destination));
        var imported = await new SettingsStore(destination).LoadAsync();
        Assert.True(imported.SetupComplete);
        Assert.Equal("dark", imported.ThemeMode);
        Assert.Equal("games/测试", Assert.Single(imported.GameDirectories));
        Assert.True(File.Exists(legacy));
    }

    [Fact]
    public async Task ExistingCSharpSettingsWin()
    {
        var destination = Path.Combine(root, "settings.json");
        var legacy = Path.Combine(root, "legacy.json");
        Directory.CreateDirectory(root);
        await File.WriteAllTextAsync(legacy, "{\"flutter.theme_mode\":\"dark\"}");
        await new SettingsStore(destination).SaveAsync(new LauncherSettings { ThemeMode = "light" });
        Assert.False(await LegacySettingsImporter.TryImportFileAsync(legacy, destination));
        Assert.Equal("light", (await new SettingsStore(destination).LoadAsync()).ThemeMode);
    }

    public void Dispose()
    {
        if (Directory.Exists(root))
            Directory.Delete(root, recursive: true);
    }
}
