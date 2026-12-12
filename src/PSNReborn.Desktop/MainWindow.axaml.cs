using System.Diagnostics;
using System.Text.Json;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Interactivity;
using Avalonia.Media;
using Avalonia.Platform.Storage;
using Avalonia.Styling;
using Avalonia.Threading;
using PSNReborn.Core.Backend;
using PSNReborn.Core.Downloads;
using PSNReborn.Core.Emulation;
using PSNReborn.Core.Firmware;
using PSNReborn.Core.Library;
using PSNReborn.Core.Settings;
using PSNReborn.Core.Updates;

namespace PSNReborn.Desktop;

public sealed partial class MainWindow : Window
{
    private readonly MainViewModel model;
    private readonly Rpcs3Installation? installation;
    private readonly Rpcs3Process? emulator;
    private readonly string supportDirectory;
    private readonly HttpClient downloadHttp = new(new HttpClientHandler { AllowAutoRedirect = false });
    private readonly HttpClient releaseHttp = new(new HttpClientHandler { AllowAutoRedirect = false });
    private readonly HttpClient accountHttp = new(new HttpClientHandler { AllowAutoRedirect = false, UseCookies = false })
    { Timeout = TimeSpan.FromSeconds(15) };
    private PsnServerClient? account;
    private readonly DownloadQueue downloads;
    private readonly DispatcherTimer downloadRefresh = new() { Interval = TimeSpan.FromMilliseconds(400) };
    private Task? downloadHistoryLoad;
    private bool closingDownloads;
    private bool downloadsClosed;
    private ReleaseAsset? launcherUpdate;
    private CancellationTokenSource? launcherUpdateDownload;
    private ReleaseAsset? rpcs3Update;
    private bool applyingRpcs3Update;
    private CancellationTokenSource? firmwareDownload;

    public MainWindow()
    {
        InitializeComponent();
        SizeChanged += (_, args) => ShellLayout.Classes.Set("compact", args.NewSize.Width < 840 || args.NewSize.Height < 600);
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
        model.PropertyChanged += (_, args) =>
        {
            if (args.PropertyName == nameof(MainViewModel.Page))
                PageScroll.Offset = new Vector(0, 0);
        };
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
        SyncThemePicker();
        ApplyTheme();
        RestoreAccount();
        if (installation is not null)
            await ExecuteAsync(async () => { await InspectFirmwareAsync(); });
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

    private void ShowAbout(object? sender, RoutedEventArgs args) => model.Navigate("About");

    private async void OpenProjectPage(object? sender, RoutedEventArgs args) => await ExecuteAsync(() =>
    {
        using var browser = Process.Start(new ProcessStartInfo("https://github.com/PSN-Reborn/PSNreLauncher") { UseShellExecute = true });
        return Task.CompletedTask;
    });

    private void RefreshDownloads()
    {
        if (!model.IsDownloads)
            return;
        var tasks = downloads.Tasks;
        if (DownloadList.ItemsSource is not IEnumerable<DownloadTask> previous || !tasks.SequenceEqual(previous))
            DownloadList.ItemsSource = tasks;
        DownloadStatus.Text = downloads.HistoryError ?? (tasks.Count == 0 ? "No downloads yet." : null);
        DownloadStatus.IsVisible = !string.IsNullOrEmpty(DownloadStatus.Text);
        DownloadList.IsVisible = tasks.Count != 0;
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
        if (applyingRpcs3Update)
        {
            args.Cancel = true;
            return;
        }
        if (downloadsClosed)
            return;
        args.Cancel = true;
        if (closingDownloads)
            return;
        closingDownloads = true;
        downloadRefresh.Stop();
        firmwareDownload?.Cancel();
        launcherUpdateDownload?.Cancel();
        await ExecuteAsync(async () =>
        {
            if (downloadHistoryLoad is not null)
                await downloadHistoryLoad;
            await downloads.DisposeAsync();
        });
        downloadHttp.Dispose();
        releaseHttp.Dispose();
        accountHttp.Dispose();
        downloadsClosed = true;
        Dispatcher.UIThread.Post(() => Close());
    }

    private async void CheckLauncherUpdate(object? sender, RoutedEventArgs args)
    {
        CheckLauncherUpdateButton.IsEnabled = false;
        ApplyLauncherUpdateButton.IsVisible = false;
        launcherUpdate = null;
        try
        {
            var installed = typeof(MainWindow).Assembly.GetName().Version ?? throw new InvalidOperationException("Launcher version missing.");
            launcherUpdate = await new ReleaseCatalog(releaseHttp).CheckLauncherAsync(installed);
            ApplyLauncherUpdateButton.IsVisible = launcherUpdate is not null && File.Exists(InstallationManifest);
            LauncherUpdateStatus.Text = launcherUpdate switch
            {
                null => "No newer stable launcher release found.",
                var available when ApplyLauncherUpdateButton.IsVisible => $"{available.Tag} is available.",
                var available => $"{available.Tag} is available. Portable installations use the ZIP from GitHub Releases."
            };
        }
        catch (Exception error)
        {
            LauncherUpdateStatus.Text = $"Update check failed: {error.Message}";
        }
        finally
        {
            CheckLauncherUpdateButton.IsEnabled = true;
        }
    }

    private string InstallationManifest => Path.Combine(AppContext.BaseDirectory, "installation.json");
    private string AccountPath => Path.Combine(supportDirectory, "account.dpapi");

    private void RestoreAccount()
    {
        if (!OperatingSystem.IsWindows())
            return;
        try
        {
            var saved = new WindowsAccountStore(AccountPath).Load();
            if (saved is null)
                return;
            var restored = new PsnServerClient(accountHttp, saved.ServerAddress);
            restored.RestoreSession(saved.Session);
            account = restored;
            ServerAddress.Text = restored.ServerAddress.AbsoluteUri;
            RememberAccount.IsChecked = true;
            AccountStatus.Text = "Saved session loaded. Refresh profile to connect.";
            UpdateAccountControls();
        }
        catch (Exception error)
        {
            AccountStatus.Text = $"Could not restore saved session: {error.Message}";
        }
    }

    private PsnServerClient ConnectServer()
    {
        if (!Uri.TryCreate(ServerAddress.Text?.Trim(), UriKind.Absolute, out var address))
            throw new ArgumentException("Enter the PSNserver URL.");
        return new PsnServerClient(accountHttp, address);
    }

    private async void CheckServer(object? sender, RoutedEventArgs args) => await RunAccountActionAsync(async () =>
    {
        var ready = await (account ?? ConnectServer()).IsReadyAsync();
        AccountStatus.Text = ready ? "PSNserver is ready." : "PSNserver is not ready.";
    });

    private async void SignIn(object? sender, RoutedEventArgs args) => await RunAccountActionAsync(async () =>
    {
        var password = AccountPassword.Text ?? "";
        AccountPassword.Text = null;
        var email = AccountEmail.Text?.Trim() ?? "";
        if (email.Length == 0 || password.Length == 0)
            throw new ArgumentException("Enter email and password.");
        var next = ConnectServer();
        await next.LoginAsync(email, password, "psn-reborn-launcher");
        account = next;
        await ShowProfileAsync();
    });

    private async void RefreshProfile(object? sender, RoutedEventArgs args) => await RunAccountActionAsync(ShowProfileAsync);

    private async Task ShowProfileAsync()
    {
        var profile = await (account ?? throw new InvalidOperationException("Sign in first.")).GetProfileAsync();
        AccountStatus.Text = $"Signed in as {profile.GetProperty("display_name").GetString()} ({profile.GetProperty("online_id").GetString()}).";
        ProfileDescription.Text = profile.GetProperty("description").GetString();
    }

    private async void SignOut(object? sender, RoutedEventArgs args) => await RunAccountActionAsync(async () =>
    {
        if (account is not null)
            await account.LogoutAsync();
        account = null;
        AccountStatus.Text = "Signed out.";
    });

    private async Task RunAccountActionAsync(Func<Task> action)
    {
        AccountControls.IsEnabled = false;
        var previousSession = account?.Session;
        try
        {
            await action();
        }
        catch (Exception error)
        {
            AccountStatus.Text = error.Message;
        }
        finally
        {
            try
            {
                if (OperatingSystem.IsWindows() && previousSession != account?.Session)
                {
                    var saved = RememberAccount.IsChecked == true && account?.Session is { } session
                        ? new WindowsAccountStore.SavedAccount(account.ServerAddress, session)
                        : null;
                    new WindowsAccountStore(AccountPath).Save(saved);
                }
            }
            catch (Exception error)
            {
                AccountStatus.Text += $" Could not update saved session: {error.Message}";
            }
            UpdateAccountControls();
        }
    }

    private void UpdateAccountControls()
    {
        var signedIn = account?.IsSignedIn == true;
        ServerAddress.IsReadOnly = signedIn;
        RememberAccount.IsEnabled = !signedIn;
        AccountEmail.IsVisible = AccountPassword.IsVisible = SignInButton.IsVisible = !signedIn;
        ProfileButton.IsVisible = SignOutButton.IsVisible = signedIn;
        if (!signedIn)
        {
            account = null;
            ProfileDescription.Text = null;
        }
        AccountControls.IsEnabled = true;
    }

    private async void CheckRpcs3Update(object? sender, RoutedEventArgs args)
    {
        CheckRpcs3UpdateButton.IsEnabled = false;
        ApplyRpcs3UpdateButton.IsVisible = false;
        rpcs3Update = null;
        try
        {
            var target = installation ?? throw new PlatformNotSupportedException();
            var metadata = Path.Combine(target.DataDirectory, Rpcs3ReleaseInstaller.ReleaseMetadataName);
            if (!File.Exists(metadata))
                metadata = Path.Combine(AppContext.BaseDirectory, "rpcs3.json");
            await using var stream = File.OpenRead(metadata);
            using var document = await JsonDocument.ParseAsync(stream);
            var tag = document.RootElement.GetProperty("tag").GetString() ?? throw new InvalidDataException("Installed RPCS3 tag missing.");
            rpcs3Update = await new ReleaseCatalog(releaseHttp).CheckRpcs3Async(tag);
            ApplyRpcs3UpdateButton.IsVisible = rpcs3Update is not null;
            Rpcs3UpdateStatus.Text = rpcs3Update is null ? "Bundled RPCS3 is current." : $"{rpcs3Update.Tag} is available.";
        }
        catch (Exception error)
        {
            Rpcs3UpdateStatus.Text = $"RPCS3 update check failed: {error.Message}";
        }
        finally
        {
            CheckRpcs3UpdateButton.IsEnabled = true;
        }
    }

    private async void ApplyRpcs3Update(object? sender, RoutedEventArgs args)
    {
        if (rpcs3Update is not { } update || applyingRpcs3Update || closingDownloads || launcherUpdateDownload is not null)
            return;
        applyingRpcs3Update = true;
        CheckRpcs3UpdateButton.IsEnabled = ApplyRpcs3UpdateButton.IsEnabled = ApplyLauncherUpdateButton.IsEnabled = false;
        var folder = Path.Combine(supportDirectory, "updates", Guid.NewGuid().ToString("N"));
        try
        {
            var target = installation ?? throw new PlatformNotSupportedException();
            if (File.Exists(InstallationManifest))
                throw new InvalidOperationException("Use a launcher update to replace RPCS3 in an installed copy. Standalone RPCS3 updates are available in portable copies.");
            var archive = Path.Combine(folder, update.Name);
            Rpcs3UpdateStatus.Text = "Downloading PSN Reborn RPCS3 archive…";
            await GitHubAssetDownload.DownloadAsync(releaseHttp, update, archive);
            Rpcs3UpdateStatus.Text = "Applying RPCS3 update…";
            await Emulator.WhileStoppedAsync(async () =>
            {
                var backup = await Task.Run(() => new Rpcs3ReleaseInstaller().ApplyAsync(update, archive, target.DataDirectory));
                Rpcs3UpdateStatus.Text = $"RPCS3 updated. Original installation retained at {backup}.";
            });
            rpcs3Update = null;
            ApplyRpcs3UpdateButton.IsVisible = false;
        }
        catch (Exception error)
        {
            Rpcs3UpdateStatus.Text = $"RPCS3 update failed: {error.Message}";
        }
        finally
        {
            applyingRpcs3Update = false;
            CheckRpcs3UpdateButton.IsEnabled = ApplyRpcs3UpdateButton.IsEnabled = ApplyLauncherUpdateButton.IsEnabled = true;
            if (Directory.Exists(folder))
            {
                try { Directory.Delete(folder, recursive: true); }
                catch (IOException error) { Rpcs3UpdateStatus.Text += $" Cleanup failed: {error.Message}"; }
                catch (UnauthorizedAccessException error) { Rpcs3UpdateStatus.Text += $" Cleanup failed: {error.Message}"; }
            }
        }
    }

    private async void ApplyLauncherUpdate(object? sender, RoutedEventArgs args)
    {
        if (launcherUpdate is not { } update || launcherUpdateDownload is not null || applyingRpcs3Update || closingDownloads)
            return;
        using var cancellation = new CancellationTokenSource();
        launcherUpdateDownload = cancellation;
        CheckLauncherUpdateButton.IsEnabled = ApplyLauncherUpdateButton.IsEnabled = false;
        LauncherUpdateProgress.IsVisible = LauncherUpdateProgress.IsIndeterminate = true;
        string? directory = null;
        try
        {
            if (!File.Exists(InstallationManifest))
                throw new IOException("Only installed copies can apply launcher updates.");
            directory = Path.Combine(supportDirectory, "updates", Guid.NewGuid().ToString("N"));
            var destination = Path.Combine(directory, update.Name);
            LauncherUpdateStatus.Text = $"Downloading {update.Tag} from GitHub Releases…";
            await GitHubAssetDownload.DownloadAsync(releaseHttp, update, destination, cancellation.Token);
            cancellation.Token.ThrowIfCancellationRequested();
            await Emulator.WhileStoppedAsync(() =>
            {
                var start = new ProcessStartInfo(destination) { UseShellExecute = false, WorkingDirectory = directory };
                start.ArgumentList.Add("--upgrade-after-exit");
                start.ArgumentList.Add(Path.TrimEndingDirectorySeparator(AppContext.BaseDirectory));
                start.ArgumentList.Add(Environment.ProcessId.ToString(System.Globalization.CultureInfo.InvariantCulture));
                using var setup = Process.Start(start) ?? throw new IOException("Update setup could not start.");
                directory = null; // Setup is still using its executable.
                IsEnabled = false;
                Close();
                return Task.CompletedTask;
            });
        }
        catch (Exception error)
        {
            LauncherUpdateStatus.Text = $"Update failed: {error.Message}";
        }
        finally
        {
            launcherUpdateDownload = null;
            LauncherUpdateProgress.IsVisible = false;
            CheckLauncherUpdateButton.IsEnabled = ApplyLauncherUpdateButton.IsEnabled = true;
            if (directory is not null && Directory.Exists(directory))
            {
                try { Directory.Delete(directory, recursive: true); }
                catch (IOException error) { LauncherUpdateStatus.Text += $" Cleanup failed: {error.Message}"; }
                catch (UnauthorizedAccessException error) { LauncherUpdateStatus.Text += $" Cleanup failed: {error.Message}"; }
            }
        }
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
        if (!(await InspectFirmwareAsync()).FilesPresent)
            throw new InvalidOperationException("Install firmware before finishing setup.");
        await model.CompleteSetupAsync();
        model.Navigate("Home");
    });

    private async void OpenRpcs3(object? sender, RoutedEventArgs args) => await ExecuteAsync(async () =>
    {
        EnsureCleanExit(await Emulator.RunAsync([]));
        if (model.ShowsFirmwareControls)
            await ReportFirmwareFilesAsync();
        else
        {
            await InspectFirmwareAsync();
            model.Report("RPCS3 closed.");
        }
    });

    private async void PlayGame(object? sender, RoutedEventArgs args) => await ExecuteAsync(async () =>
    {
        if (sender is Button { DataContext: GameEntry game })
        {
            EnsureCleanExit(await Emulator.LaunchGameAsync(game.Directory));
            model.Report("RPCS3 closed.");
        }
    });

    private async void OpenXmb(object? sender, RoutedEventArgs args) => await ExecuteAsync(async () =>
    {
        EnsureCleanExit(await Emulator.LaunchXmbAsync());
        model.Report("PS3 menu closed.");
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
        var state = await InspectFirmwareAsync();
        model.Report(state.FilesPresent ? $"Firmware {state.Version} files detected." : "Required firmware files are missing or invalid.");
    }

    private async Task<FirmwareState> InspectFirmwareAsync()
    {
        var state = await FirmwareFiles.InspectAsync(installation?.DataDirectory
            ?? throw new PlatformNotSupportedException("Bundled RPCS3 is currently implemented for Windows."));
        model.SetFirmwarePresent(state.FilesPresent);
        return state;
    }

    private Rpcs3Process Emulator => emulator ?? throw new PlatformNotSupportedException("Bundled RPCS3 is currently implemented for Windows.");

    private static void EnsureCleanExit(Rpcs3Exit exit)
    {
        if (!exit.Successful)
            throw new IOException($"RPCS3 exited with code {exit.Code} (0x{unchecked((uint)exit.Code):X8}). Diagnostics: {exit.StandardErrorPath}");
    }

    private async void LavenderAccent(object? sender, RoutedEventArgs args) => await ChangeAccentAsync("#CBB8FF");
    private async void BlueAccent(object? sender, RoutedEventArgs args) => await ChangeAccentAsync("#B8C8FF");
    private async void GreenAccent(object? sender, RoutedEventArgs args) => await ChangeAccentAsync("#B7DDBA");

    private async void SelectTheme(object? sender, SelectionChangedEventArgs args)
    {
        if (sender is not ComboBox { SelectedItem: ComboBoxItem { Tag: string mode } } picker || mode == model.ThemeMode)
            return;

        picker.IsEnabled = false;
        try
        {
            await ExecuteAsync(async () =>
            {
                await model.SetThemeAsync(mode);
                ApplyTheme();
            });
            SyncThemePicker();
        }
        finally
        {
            picker.IsEnabled = true;
        }
    }

    private void SyncThemePicker() => ThemePicker.SelectedItem = ThemePicker.Items.OfType<ComboBoxItem>()
        .FirstOrDefault(item => Equals(item.Tag, model.ThemeMode));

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
