namespace PSNReborn.Core.Library;

public sealed record GameEntry(string Title, string TitleId, string Directory, string? IconPath);
public sealed record LibraryIssue(string Path, string Message);
public sealed record LibraryScan(IReadOnlyList<GameEntry> Games, IReadOnlyList<LibraryIssue> Issues);

public static class GameLibrary
{
    // Directory enumeration and metadata parsing run off the UI thread.
    public static Task<LibraryScan> ScanAsync(IEnumerable<string> roots, CancellationToken cancellationToken = default)
    {
        var snapshot = roots.ToArray();
        return Task.Run(() => Scan(snapshot, cancellationToken), cancellationToken);
    }

    private static LibraryScan Scan(string[] roots, CancellationToken cancellationToken)
    {
        var comparer = OperatingSystem.IsWindows() ? StringComparer.OrdinalIgnoreCase : StringComparer.Ordinal;
        var visited = new HashSet<string>(comparer);
        var games = new List<GameEntry>();
        var issues = new List<LibraryIssue>();
        var pending = new Stack<string>(roots.Select(Path.GetFullPath));
        while (pending.TryPop(out var directory))
        {
            cancellationToken.ThrowIfCancellationRequested();
            if (!visited.Add(directory))
                continue;
            try
            {
                if ((File.GetAttributes(directory) & FileAttributes.ReparsePoint) != 0)
                    continue;
                foreach (var child in Directory.EnumerateDirectories(directory))
                    if (!Path.GetFileName(child).StartsWith(".psn-disc-", StringComparison.Ordinal))
                        pending.Push(child);
                var sfo = Path.Combine(directory, "PARAM.SFO");
                if (!File.Exists(sfo) || !File.Exists(Path.Combine(directory, "USRDIR", "EBOOT.BIN")))
                    continue;
                if ((File.GetAttributes(sfo) & FileAttributes.ReparsePoint) != 0)
                    continue;
                // PARAM.SFO is metadata, not game content. Bound memory before reading.
                if (new FileInfo(sfo).Length > 1024 * 1024)
                    throw new InvalidDataException("PARAM.SFO exceeds the 1 MiB metadata limit.");
                var metadata = SfoReader.Read(File.ReadAllBytes(sfo));
                if (!metadata.TryGetValue("TITLE", out var title) ||
                    !metadata.TryGetValue("TITLE_ID", out var id) ||
                    string.IsNullOrWhiteSpace(title) || string.IsNullOrWhiteSpace(id))
                    throw new InvalidDataException("PARAM.SFO has no title or title ID.");
                var icon = Path.Combine(directory, "ICON0.PNG");
                games.Add(new GameEntry(title, id, directory, File.Exists(icon) ? icon : null));
            }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException or System.Text.DecoderFallbackException)
            {
                issues.Add(new LibraryIssue(directory, error.Message));
            }
        }
        return new LibraryScan(games.OrderBy(game => game.Title, StringComparer.OrdinalIgnoreCase).ToArray(), issues);
    }
}
