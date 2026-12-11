using System.ComponentModel;
using System.Runtime.CompilerServices;
using PSNReborn.Core.Library;
using PSNReborn.Core.Settings;

namespace PSNReborn.Desktop;

public sealed class MainViewModel : INotifyPropertyChanged
{
    private readonly SettingsStore store;
    private LauncherSettings settings = new();
    private IReadOnlyList<GameEntry> allGames = [];
    private string page = "Home";
    private string message = "";
    private string search = "";
    private bool scanning;
    private bool settingsLoaded;

    public MainViewModel(SettingsStore store) => this.store = store;
    public event PropertyChangedEventHandler? PropertyChanged;
    public string Page => page;
    public bool IsHome => page == "Home";
    public bool IsGames => page == "Games";
    public bool IsSettings => page == "Settings";
    public bool CanScan => settingsLoaded && !scanning;
    public string ThemeMode => settings.ThemeMode;
    public string ThemeDescription => $"Theme: {ThemeMode}";
    public string Message => message;
    public bool HasMessage => message.Length != 0;
    public IEnumerable<GameEntry> Games => allGames.Where(game =>
        game.Title.Contains(search, StringComparison.OrdinalIgnoreCase) ||
        game.TitleId.Contains(search, StringComparison.OrdinalIgnoreCase));
    public bool IsLibraryEmpty => !scanning && !Games.Any();
    public string Search
    {
        get => search;
        set { search = value; Changed(); Changed(nameof(Games)); Changed(nameof(IsLibraryEmpty)); }
    }

    public async Task InitializeAsync()
    {
        settings = await store.LoadAsync();
        settingsLoaded = true;
        Changed(nameof(CanScan));
        Changed(nameof(ThemeDescription));
    }

    public void Navigate(string destination)
    {
        page = destination;
        Changed(nameof(Page));
        Changed(nameof(IsHome));
        Changed(nameof(IsGames));
        Changed(nameof(IsSettings));
    }

    public void Report(string text)
    {
        message = text;
        Changed(nameof(Message));
        Changed(nameof(HasMessage));
    }

    public async Task SetThemeAsync(string theme)
    {
        if (!settingsLoaded)
            throw new InvalidOperationException("Settings could not be loaded. Original preferences have been preserved.");
        var next = settings with { ThemeMode = theme };
        await store.SaveAsync(next);
        settings = next;
        Changed(nameof(ThemeDescription));
    }

    public async Task AddFolderAsync(string path)
    {
        if (!CanScan)
            return;
        var comparer = OperatingSystem.IsWindows() ? StringComparer.OrdinalIgnoreCase : StringComparer.Ordinal;
        var next = settings with { GameDirectories = settings.GameDirectories.Append(path).Distinct(comparer).ToArray() };
        await store.SaveAsync(next);
        settings = next;
        await RefreshAsync();
    }

    public async Task RefreshAsync()
    {
        if (!CanScan)
            return;
        scanning = true;
        Changed(nameof(CanScan));
        Report("Scanning game folders…");
        try
        {
            var result = await GameLibrary.ScanAsync(settings.GameDirectories);
            allGames = result.Games;
            Report(result.Issues.Count == 0 ? "" : string.Join(Environment.NewLine, result.Issues.Select(issue => $"{issue.Path}: {issue.Message}")));
            Changed(nameof(Games));
        }
        finally
        {
            scanning = false;
            Changed(nameof(CanScan));
            Changed(nameof(IsLibraryEmpty));
        }
    }

    private void Changed([CallerMemberName] string? property = null) => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(property));
}
