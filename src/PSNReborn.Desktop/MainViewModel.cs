using System.ComponentModel;
using System.Runtime.CompilerServices;
using PSNReborn.Core.Library;
using PSNReborn.Core.Settings;

namespace PSNReborn.Desktop;

public sealed class MainViewModel : INotifyPropertyChanged
{
    private readonly SettingsStore store;
    private readonly string[] bundledGameRoots;
    private readonly SemaphoreSlim settingsGate = new(1, 1);
    private LauncherSettings settings = new();
    private IReadOnlyList<GameEntry> allGames = [];
    private string page = "Home";
    private string message = "";
    private string search = "";
    private bool scanning;
    private bool settingsLoaded;
    private bool needsFirmware;

    public MainViewModel(SettingsStore store, params string[] bundledGameRoots)
    {
        this.store = store;
        this.bundledGameRoots = bundledGameRoots;
    }
    public event PropertyChangedEventHandler? PropertyChanged;
    public string Page => page;
    public bool IsHome => page == "Home";
    public bool IsGames => page == "Games";
    public bool IsSettings => page == "Settings";
    public bool IsFirmware => page == "Firmware";
    public bool IsDownloads => page == "Downloads";
    public bool IsAbout => page == "About";
    public bool IsSetup => page == "Setup";
    public bool ShowsFirmwareControls => IsFirmware || IsSetup;
    public bool IsStandardPage => IsDownloads || IsSettings || IsAbout;
    public bool SetupComplete => settings.SetupComplete;
    public bool IsWindowsBundle => OperatingSystem.IsWindows();
    public bool NeedsFirmware => needsFirmware;
    public bool CanFinishSetup { get; private set; }
    public bool CanScan => settingsLoaded && !scanning;
    public string ThemeMode => settings.ThemeMode;
    public string ThemeDescription => $"Theme: {ThemeMode}";
    public string AccentColor => settings.AccentColor;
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
        Changed(nameof(AccentColor));
    }

    public void Navigate(string destination)
    {
        page = destination;
        Changed(nameof(Page));
        Changed(nameof(IsHome));
        Changed(nameof(IsGames));
        Changed(nameof(IsSettings));
        Changed(nameof(IsFirmware));
        Changed(nameof(IsDownloads));
        Changed(nameof(IsAbout));
        Changed(nameof(IsSetup));
        Changed(nameof(ShowsFirmwareControls));
        Changed(nameof(IsStandardPage));
    }

    public void Report(string text)
    {
        message = text;
        Changed(nameof(Message));
        Changed(nameof(HasMessage));
    }

    public void SetFirmwarePresent(bool present)
    {
        needsFirmware = !present;
        CanFinishSetup = present;
        Changed(nameof(NeedsFirmware));
        Changed(nameof(CanFinishSetup));
    }

    public async Task SetThemeAsync(string theme)
    {
        if (!settingsLoaded)
            throw new InvalidOperationException("Settings could not be loaded. Original preferences have been preserved.");
        await SaveSettingsAsync(current => current with { ThemeMode = theme });
        Changed(nameof(ThemeDescription));
    }

    public async Task SetAccentAsync(string color)
    {
        await SaveSettingsAsync(current => current with { AccentColor = color });
        Changed(nameof(AccentColor));
    }

    public async Task AddFolderAsync(string path)
    {
        if (!CanScan)
            return;
        var comparer = OperatingSystem.IsWindows() ? StringComparer.OrdinalIgnoreCase : StringComparer.Ordinal;
        await SaveSettingsAsync(current => current with
        {
            GameDirectories = current.GameDirectories.Append(path).Distinct(comparer).ToArray()
        });
        await RefreshAsync();
    }

    public async Task CompleteSetupAsync()
    {
        await SaveSettingsAsync(current => current with { SetupComplete = true });
        Report("Setup complete.");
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
            var result = await GameLibrary.ScanAsync(settings.GameDirectories.Concat(bundledGameRoots.Where(Directory.Exists)));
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

    private async Task SaveSettingsAsync(Func<LauncherSettings, LauncherSettings> change)
    {
        if (!settingsLoaded)
            throw new InvalidOperationException("Settings could not be loaded. Original preferences have been preserved.");
        await settingsGate.WaitAsync();
        try
        {
            var next = change(settings);
            await store.SaveAsync(next);
            settings = next;
        }
        finally
        {
            settingsGate.Release();
        }
    }

    private void Changed([CallerMemberName] string? property = null) => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(property));
}
