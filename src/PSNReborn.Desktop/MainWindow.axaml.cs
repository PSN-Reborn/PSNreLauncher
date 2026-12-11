using Avalonia;
using Avalonia.Controls;
using Avalonia.Interactivity;
using Avalonia.Platform.Storage;
using Avalonia.Styling;
using PSNReborn.Core.Settings;

namespace PSNReborn.Desktop;

public sealed partial class MainWindow : Window
{
    private readonly MainViewModel model;

    public MainWindow()
    {
        InitializeComponent();
        var directory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PSNReborn");
        model = new MainViewModel(new SettingsStore(Path.Combine(directory, "settings.json")));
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
    private async void RefreshLibrary(object? sender, RoutedEventArgs args) => await ExecuteAsync(model.RefreshAsync);

    private async void AddFolder(object? sender, RoutedEventArgs args) => await ExecuteAsync(async () =>
    {
        var folders = await StorageProvider.OpenFolderPickerAsync(new FolderPickerOpenOptions { Title = "Add game folder" });
        if (folders.Count == 0)
            return;
        var path = folders[0].TryGetLocalPath() ?? throw new IOException("Choose a local game folder.");
        await model.AddFolderAsync(path);
    });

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
