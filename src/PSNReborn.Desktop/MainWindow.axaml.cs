using System.Diagnostics;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Interactivity;
using Avalonia.Media;
using Avalonia.Platform.Storage;
using Avalonia.Styling;
using Avalonia.Threading;
using PSNReborn.Core.Downloads;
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
    private readonly string supportDirectory;
    private readonly HttpClient downloadHttp = new(new HttpClientHandler { AllowAutoRedirect = false });
    private readonly DownloadQueue downloads;
    private readonly DispatcherTimer downloadRefresh = new() { Interval = TimeSpan.FromMilliseconds(400) };
    private Task? downloadHistoryLoad;
    private bool closingDownloads;
    private bool downloadsClosed;
    private CancellationTokenSource? firmwareDownload;

    public MainWindow()
    {
        InitializeComponent();
        supportDirectory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PSNReborn");
        downloads = new DownloadQueue(new DownloadClient(downloadHttp), supportDirectory);
        var settings = new SettingsStore(Path.Combine(supportDirectory, "settings.json"));
        if (OperatingSystem.IsWindows())
        {
            installation = Rpcs3Installation.WindowsBundle(AppContext.BaseDirectory);
            emulator = new Rpcs3Process(installation, Path.Combine(supportDirectory, "rpc-output"));
            model = new MainViewModel(settings, Path.Combine(installation.DataDirectory, "dev_hdd0", "game"),
                Path.Combine(AppContext.BaseDirectory, "games"), Path.Combine(supportDirectory, "games"));
        }
        else
        {
            model = new MainViewModel(settings);
        }
        DataContext = model;
        ActualThemeVariantChanged += (_, _) => ApplyAccent();
        Opened += Initialize;
        Closing += CloseDownloads;
        downloadRefresh.Tick += (_, _) => RefreshDownloads();
    }

    private async void Initialize(object? sender, EventArgs args) => await ExecuteAsync(async () =>
    {
        var settingsPath = Path.Combine(supportDirectory, "settings.json");
        downloadHistoryLoad = downloads.LoadAsync(LegacySettingsImporter.WindowsPreferencesPath());
        await downloadHistoryLoad;
        if (closingDownloads)
            return;
        downloadRefresh.Start();
        await LegacySettingsImporter.TryImportAsync(settingsPath);
        await model.InitializeAsync();
        if (!model.SetupComplete)
            model.Navigate("Setup");
        ApplyTheme();
        await model.RefreshAsync();
    });

    private void ShowHome(object? sender, RoutedEventArgs args) => model.Navigate("Home");
    private void ShowGames(object? sender, RoutedEventArgs args) => model.Navigate("Games");
    private void ShowSettings(object? sender, RoutedEventArgs args) => model.Navigate("Settings");
    private void ShowFirmware(object? sender, RoutedEventArgs args) => model.Navigate("Firmware");
    private void ShowDownloads(object? sender, RoutedEventArgs args)
    {
        model.Navigate("Downloads");
        RefreshDownloads();
    }

    private void RefreshDownloads()
    {
        if (!model.IsDownloads)
            return;
        var tasks = downloads.Tasks;
        if (DownloadList.ItemsSource is not IEnumerable<DownloadTask> previous || !tasks.SequenceEqual(previous))
            DownloadList.ItemsSource = tasks;
        DownloadStatus.Text = downloads.HistoryError ?? (tasks.Count == 0 ? "No downloads yet." : null);
    }

    private async void QueueDownload(object? sender, RoutedEventArgs args) => await ExecuteAsync(async () =>
    {
        if (downloadHistoryLoad?.IsCompletedSuccessfully != true || closingDownloads)
            return;
        if (!Uri.TryCreate(DownloadUrl.Text?.Trim(), UriKind.Absolute, out var source) ||
            source.Scheme != Uri.UriSchemeHttps || source.UserInfo.Length != 0)
            throw new ArgumentException("Enter an HTTPS download URL without credentials.");
        var file = await StorageProvider.SaveFilePickerAsync(new FilePickerSaveOptions { Title = "Choose a new download file" });
        if (file is null || closingDownloads)
            return;
        var target = file.TryGetLocalPath() ?? throw new IOException("Choose a local download file.");
        await downloads.EnqueueAsync(source, target);
        DownloadUrl.Text = null;
        model.Report("");
        RefreshDownloads();
    });

    private async void CancelQueuedDownload(object? sender, RoutedEventArgs args) => await ExecuteAsync(async () =>
    {
        if (sender is Button { DataContext: DownloadTask task } && !closingDownloads)
            await downloads.CancelAsync(task.Id);
        RefreshDownloads();
    });

    private async void RetryQueuedDownload(object? sender, RoutedEventArgs args) => await ExecuteAsync(async () =>
    {
        if (sender is Button { DataContext: DownloadTask task } && !closingDownloads)
            await downloads.RetryAsync(task.Id);
        RefreshDownloads();
    });

    private async void CloseDownloads(object? sender, WindowClosingEventArgs args)
    {
        if (downloadsClosed)
            return;
        args.Cancel = true;
        if (closingDownloads)
            return;
        closingDownloads = true;
        downloadRefresh.Stop();
        firmwareDownload?.Cancel();
        await ExecuteAsync(async () =>
        {
            if (downloadHistoryLoad is not null)
                await downloadHistoryLoad;
            await downloads.DisposeAsync();
        });
        downloadHttp.Dispose();
        downloadsClosed = true;
        Dispatcher.UIThread.Post(() => Close());
    }
    private void ShowSetup(object? sender, RoutedEventArgs args) => model.Navigate("Setup");
    private async void RefreshLibrary(object? sender, RoutedEventArgs args) => await ExecuteAsync(model.RefreshAsync);

    private async void AddFolder(object? sender, RoutedEventArgs args) => await ExecuteAsync(async () =>
    {
        var folders = await StorageProvider.OpenFolderPickerAsync(new FolderPickerOpenOptions { Title = "Add game folder" });
        if (folders.Count == 0)
            return;
        var path = folders[0].TryGetLocalPath() ?? throw new IOException("Choose a local game folder.");
        await model.AddFolderAsync(path);
    });

    private async void CompleteSetup(object? sender, RoutedEventArgs args) => await ExecuteAsync(async () =>
    {
        await model.CompleteSetupAsync();
        model.Navigate("Home");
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
        ImportGameButton.IsEnabled = false;
        try
        {
            var selection = await StorageProvider.OpenFilePickerAsync(new FilePickerOpenOptions
            {
                Title = "Import PS3 game or license",
                FileTypeFilter = [new FilePickerFileType("PS3 packages, disc images and licenses") { Patterns = ["*.pkg", "*.iso", "*.rap"] }]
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
                case ".iso":
                    model.Report("Copying the disc image to your game library…");
                    await new IsoImportService().ImportDiscAsync(path, Path.Combine(supportDirectory, "games"));
                    await model.RefreshAsync();
                    break;
                case ".rap":
                    await Emulator.ImportLicenseAsync(path);
                    model.Report("License added for RPCS3 user 00000001.");
                    break;
                default:
                    throw new InvalidDataException("Choose a PKG, ISO or RAP file.");
            }
        }
        finally
        {
            ImportGameButton.IsEnabled = true;
        }
    });

    private async void OpenSonySupport(object? sender, RoutedEventArgs args) => await ExecuteAsync(() =>
    {
        using var browser = Process.Start(new ProcessStartInfo(FirmwareSource.SupportPage.AbsoluteUri)
        {
            UseShellExecute = true
        });
        return Task.CompletedTask;
    });

    private async void DownloadFirmware(object? sender, RoutedEventArgs args) => await ExecuteAsync(async () =>
    {
        if (firmwareDownload is not null)
            return;
        using var cancellation = new CancellationTokenSource();
        firmwareDownload = cancellation;
        DownloadFirmwareButton.IsEnabled = false;
        CancelFirmwareButton.IsVisible = true;
        FirmwareProgress.IsVisible = true;
        FirmwareProgress.IsIndeterminate = true;
        model.Report("Finding firmware on Sony support…");
        try
        {
            using var client = new HttpClient(new HttpClientHandler { AllowAutoRedirect = false });
            var destination = Path.Combine(supportDirectory, "downloads", Guid.NewGuid().ToString("N"), "PS3UPDAT.PUP");
            var progress = new Progress<DownloadProgress>(value =>
            {
                if (firmwareDownload != cancellation)
                    return;
                FirmwareProgress.IsIndeterminate = value.Fraction is null;
                FirmwareProgress.Value = Math.Clamp(value.Fraction.GetValueOrDefault() * 100, 0, 100);
                model.Report($"Downloading: {value.Received / 1048576d:F1} MiB received · {value.BytesPerSecond / 1048576d:F1} MiB/s");
            });
            await new FirmwareSource(client).DownloadAsync(destination, progress, cancellation.Token);
            model.Report($"Verified download: {destination}{Environment.NewLine}Open RPCS3 and choose File > Install Firmware to install this file.");
        }
        catch (OperationCanceledException) when (cancellation.IsCancellationRequested)
        {
            model.Report("Firmware download cancelled. Select Download from Sony to retry.");
        }
        finally
        {
            firmwareDownload = null;
            FirmwareProgress.IsVisible = false;
            CancelFirmwareButton.IsVisible = false;
            DownloadFirmwareButton.IsEnabled = true;
        }
    });

    private void CancelFirmwareDownload(object? sender, RoutedEventArgs args) => firmwareDownload?.Cancel();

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
    private async void LavenderAccent(object? sender, RoutedEventArgs args) => await ChangeAccentAsync("#CBB8FF");
    private async void BlueAccent(object? sender, RoutedEventArgs args) => await ChangeAccentAsync("#B8C8FF");
    private async void GreenAccent(object? sender, RoutedEventArgs args) => await ChangeAccentAsync("#B7DDBA");

    private Task ChangeThemeAsync(string mode) => ExecuteAsync(async () =>
    {
        await model.SetThemeAsync(mode);
        ApplyTheme();
    });

    private Task ChangeAccentAsync(string color) => ExecuteAsync(async () =>
    {
        await model.SetAccentAsync(color);
        ApplyAccent();
    });

    private void ApplyTheme()
    {
        Application.Current!.RequestedThemeVariant = model.ThemeMode switch
        {
            "light" => ThemeVariant.Light,
            "dark" => ThemeVariant.Dark,
            _ => ThemeVariant.Default
        };
        ApplyAccent();
    }

    private void ApplyAccent()
    {
        var dark = ActualThemeVariant == ThemeVariant.Dark;
        var palette = (model.AccentColor, dark) switch
        {
            ("#B8C8FF", false) => ("#415A9D", "#FFFFFF", "#DBE1FF", "#00164E"),
            ("#B8C8FF", true) => ("#B8C8FF", "#102B65", "#293F80", "#DBE1FF"),
            ("#B7DDBA", false) => ("#366342", "#FFFFFF", "#C0EDC4", "#00210D"),
            ("#B7DDBA", true) => ("#B7DDBA", "#123B24", "#254C31", "#C0EDC4"),
            _ => default
        };
        SetAccentResource("Primary", palette.Item1);
        SetAccentResource("OnPrimary", palette.Item2);
        SetAccentResource("PrimaryContainer", palette.Item3);
        SetAccentResource("OnPrimaryContainer", palette.Item4);
    }

    private void SetAccentResource(string key, string? color)
    {
        if (color is null)
            Resources.Remove(key);
        else
            Resources[key] = new SolidColorBrush(Color.Parse(color));
    }

    private async Task ExecuteAsync(Func<Task> action)
    {
        try { await action(); }
        catch (Exception error) { model.Report(error.Message); }
    }
}
