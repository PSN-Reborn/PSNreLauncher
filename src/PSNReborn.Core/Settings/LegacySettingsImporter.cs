using System.Text.Json;

namespace PSNReborn.Core.Settings;

public static class LegacySettingsImporter
{
    public static Task<bool> TryImportAsync(string destination, CancellationToken cancellationToken = default)
    {
        if (!OperatingSystem.IsWindows())
            return Task.FromResult(false);
        var roaming = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
        if (string.IsNullOrEmpty(roaming))
            return Task.FromResult(false);
        // Flutter's Windows path provider uses RoamingAppData/CompanyName/ProductName.
        var source = Path.Combine(roaming, "org.psnreborn", "PSN Reborn", "shared_preferences.json");
        return TryImportFileAsync(source, destination, cancellationToken);
    }

    internal static async Task<bool> TryImportFileAsync(string source, string destination, CancellationToken cancellationToken = default)
    {
        var target = Path.GetFullPath(destination);
        if (File.Exists(target) || !File.Exists(source))
            return false;

        await using var stream = File.OpenRead(source);
        using var document = await JsonDocument.ParseAsync(stream, cancellationToken: cancellationToken);
        var imported = LegacyPreferences.Read(document.RootElement);
        try
        {
            await new SettingsStore(target).CreateAsync(imported, cancellationToken);
            return true;
        }
        catch (IOException) when (File.Exists(target))
        {
            // Another launcher instance created its settings during migration.
            return false;
        }
    }
}
