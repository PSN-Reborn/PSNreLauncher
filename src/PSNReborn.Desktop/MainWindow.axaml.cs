using System.Diagnostics;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Interactivity;
using Avalonia.Platform.Storage;
using Avalonia.Styling;
using PSNReborn.Core.Emulation;
using PSNReborn.Core.Firmware;
using PSNReborn.Core.Library;
using PSNReborn.Core.Settings;

namespace PSNReborn.Desktop;

public sealed partial class MainWindow : Window
{
    private readonly MainViewModel model;
    private readonly Rpcs3Installation? installation;
    private readonly Rpcs3Process? emulator;

    public MainWindow()
    {
        InitializeComponent();
        var directory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PSNReborn");
        var settings = new SettingsStore(Path.Combine(directory, "settings.json"));
        if (OperatingSystem.IsWindows())
        {
            installation = Rpcs3Installation.WindowsBundle(AppContext.BaseDirectory);
            emulator = new Rpcs3Process(installation, Path.Combine(directory, "rpc-output"));
            model = new MainViewModel(settings, Path.Combine(installation.DataDirectory, "dev_hdd0", "game"),
                Path.Combine(AppContext.BaseDirectory, "games"));
        }
        else
        {
            model = new MainViewModel(settings);
        }
        DataContext = model;
        Opened += Initialize;
    }

    private async void Initialize(object? sender, EventArgs args) => await ExecuteAsync(async () =>
    {
        await model.InitializeAsync();
        ApplyTheme();
        await model.RefreshAsync();
    });

    private void ShowHome(object? sender, RoutedEventArgs args) => model.Navigate("Home");
    private void ShowGames(object? sender, RoutedEventArgs args) => model.Navigate("Games");
    private void ShowSettings(object? sender, RoutedEventArgs args) => model.Navigate("Settings");
    private void ShowFirmware(object? sender, RoutedEventArgs args) => model.Navigate("Firmware");
    private async void RefreshLibrary(object? sender, RoutedEventArgs args) => await ExecuteAsync(model.RefreshAsync);

    private async void AddFolder(object? sender, RoutedEventArgs args) => await ExecuteAsync(async () =>
    {
        var folders = await StorageProvider.OpenFolderPickerAsync(new FolderPickerOpenOptions { Title = "Add game folder" });
        if (folders.Count == 0)
            return;
        var path = folders[0].TryGetLocalPath() ?? throw new IOException("Choose a local game folder.");
        await model.AddFolderAsync(path);
    });

    private async void OpenRpcs3(object? sender, RoutedEventArgs args) => await ExecuteAsync(async () =>
    {
        EnsureCleanExit(await Emulator.RunAsync([]));
        if (model.IsFirmware)
            await ReportFirmwareFilesAsync();
        else
            model.Report("RPCS3 closed.");
    });

    private async void PlayGame(object? sender, RoutedEventArgs args) => await ExecuteAsync(async () =>
    {
        if (sender is Button { DataContext: GameEntry game })
        {
            EnsureCleanExit(await Emulator.LaunchGameAsync(game.Directory));
            model.Report("RPCS3 closed.");
        }
    });

    private async void ImportGameFile(object? sender, RoutedEventArgs args) => await ExecuteAsync(async () =>
    {
        var selection = await StorageProvider.OpenFilePickerAsync(new FilePickerOpenOptions
        {
            Title = "Add PS3 package or license",
            FileTypeFilter = [new FilePickerFileType("PS3 packages and licenses") { Patterns = ["*.pkg", "*.rap"] }]
        });
        if (selection.Count == 0)
            return;
        var path = selection[0].TryGetLocalPath() ?? throw new IOException("Choose a local file.");
        switch (Path.GetExtension(path).ToLowerInvariant())
        {
            case ".pkg":
                model.Report("Complete package installation in RPCS3, then close it to refresh Games.");
                EnsureCleanExit(await Emulator.InstallPackageAsync(path));
                await model.RefreshAsync();
                break;
            case ".rap":
                await Emulator.ImportLicenseAsync(path);
                model.Report("License added for RPCS3 user 00000001.");
                break;
            default:
                throw new InvalidDataException("Choose a PKG or RAP file.");
        }
    });

    private async void OpenSonySupport(object? sender, RoutedEventArgs args) => await ExecuteAsync(() =>
    {
        using var browser = Process.Start(new ProcessStartInfo("https://www.playstation.com/en-us/support/hardware/ps3/system-software/")
        {
            UseShellExecute = true
        });
        return Task.CompletedTask;
    });

    private async void CheckFirmware(object? sender, RoutedEventArgs args) => await ExecuteAsync(ReportFirmwareFilesAsync);

    private async Task ReportFirmwareFilesAsync()
    {
        var target = installation ?? throw new PlatformNotSupportedException("Bundled RPCS3 is currently implemented for Windows.");
        var state = await FirmwareFiles.InspectAsync(target.DataDirectory);
        model.Report(state.FilesPresent ? $"Firmware {state.Version} files detected." : "Required firmware files are missing or invalid.");
    }

    private Rpcs3Process Emulator => emulator ?? throw new PlatformNotSupportedException("Bundled RPCS3 is currently implemented for Windows.");

    private static void EnsureCleanExit(Rpcs3Exit exit)
    {
        if (!exit.Successful)
            throw new IOException($"RPCS3 exited with code {exit.Code} (0x{unchecked((uint)exit.Code):X8}). Diagnostics: {exit.StandardErrorPath}");
    }

    private async void SystemTheme(object? sender, RoutedEventArgs args) => await ChangeThemeAsync("system");
    private async void LightTheme(object? sender, RoutedEventArgs args) => await ChangeThemeAsync("light");
    private async void DarkTheme(object? sender, RoutedEventArgs args) => await ChangeThemeAsync("dark");

    private Task ChangeThemeAsync(string mode) => ExecuteAsync(async () =>
    {
        await model.SetThemeAsync(mode);
        ApplyTheme();
    });

    private void ApplyTheme()
    {
        Application.Current!.RequestedThemeVariant = model.ThemeMode switch
        {
            "light" => ThemeVariant.Light,
            "dark" => ThemeVariant.Dark,
            _ => ThemeVariant.Default
        };
    }

    private async Task ExecuteAsync(Func<Task> action)
    {
        try { await action(); }
        catch (Exception error) { model.Report(error.Message); }
    }
}
