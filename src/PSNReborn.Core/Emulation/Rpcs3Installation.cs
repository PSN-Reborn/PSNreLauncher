namespace PSNReborn.Core.Emulation;

/// <summary>Explicit executable and data paths avoid assuming every platform uses Windows portable layout.</summary>
public sealed record Rpcs3Installation(string ExecutablePath, string WorkingDirectory, string DataDirectory)
{
    public static Rpcs3Installation WindowsBundle(string applicationDirectory)
    {
        var directory = Path.GetFullPath(Path.Combine(applicationDirectory, "rpcs3"));
        return new Rpcs3Installation(Path.Combine(directory, "rpcs3.exe"), directory, directory);
    }

    public void Validate()
    {
        if (!Path.IsPathFullyQualified(ExecutablePath) || !Path.IsPathFullyQualified(WorkingDirectory) ||
            !Path.IsPathFullyQualified(DataDirectory))
            throw new InvalidDataException("RPCS3 paths must be absolute.");
        if (!File.Exists(ExecutablePath))
            throw new FileNotFoundException("Bundled RPCS3 executable is missing.", ExecutablePath);
        if (!Directory.Exists(WorkingDirectory))
            throw new DirectoryNotFoundException("RPCS3 working directory is missing.");
    }
}
