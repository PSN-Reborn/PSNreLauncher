using System.Text.Json;

namespace PSNReborn.Core.Settings;

/// <summary>Reads Flutter shared_preferences JSON without modifying the original file.</summary>
public static class LegacyPreferences
{
    public static LauncherSettings Read(JsonElement root)
    {
        if (root.ValueKind != JsonValueKind.Object)
            throw new InvalidDataException("Legacy preferences must be an object.");

        JsonElement? Find(string key)
        {
            // Windows shared_preferences prefixes keys; exported fixtures may omit it.
            if (root.TryGetProperty("flutter." + key, out var prefixed))
                return prefixed;
            return root.TryGetProperty(key, out var plain) ? plain : null;
        }

        var settings = new LauncherSettings
        {
            ThemeMode = Find("theme_mode")?.GetString() ?? "system",
            SetupComplete = Find("setup_complete")?.GetBoolean() ?? false,
            GameDirectories = Find("game_directories") is { } directories
                ? directories.EnumerateArray().Select(item => item.GetString()
                    ?? throw new InvalidDataException("Legacy game path is null.")).ToArray()
                : []
        };
        settings.Validate();
        return settings;
    }
}
