namespace PSNReborn.Core.Settings;

public sealed record LauncherSettings
{
    public int SchemaVersion { get; init; } = 1;
    public string ThemeMode { get; init; } = "system";
    public string AccentColor { get; init; } = "#CBB8FF";
    public bool SetupComplete { get; init; }
    public string[] GameDirectories { get; init; } = [];

    public void Validate()
    {
        if (SchemaVersion != 1)
            throw new InvalidDataException($"Unsupported settings schema: {SchemaVersion}.");
        if (ThemeMode is not ("system" or "light" or "dark"))
            throw new InvalidDataException("Unknown theme mode.");
        if (AccentColor is null || AccentColor.Length != 7 || AccentColor[0] != '#' ||
            AccentColor.Skip(1).Any(character => !Uri.IsHexDigit(character)))
            throw new InvalidDataException("Accent must be an RGB hex color.");
        if (GameDirectories is null || GameDirectories.Any(string.IsNullOrWhiteSpace))
            throw new InvalidDataException("Game directories contain an empty path.");
    }
}
