#if AVALONIA_INSTALLER
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Layout;
using Avalonia.Markup.Xaml.Styling;
using Avalonia.Platform.Storage;
using Avalonia.Themes.Simple;
using Microsoft.Win32;

namespace PsnReborn.Setup;

internal static partial class Program
{
    private static int OpenAvaloniaInterface(string[] args) => AppBuilder.Configure<SetupApp>()
        .UsePlatformDetect().StartWithClassicDesktopLifetime(args);

    public sealed class SetupApp : Application
    {
        public override void Initialize()
        {
            Styles.Add(new SimpleTheme());
            Styles.Add(new StyleInclude(new Uri("avares://PSN-Reborn-Setup-x64/"))
            {
                Source = new Uri("avares://PSN-Reborn-Setup-x64/Styles/Material.axaml")
            });
        }

        public override void OnFrameworkInitializationCompleted()
        {
            if (ApplicationLifetime is IClassicDesktopStyleApplicationLifetime desktop)
                desktop.MainWindow = BuildWindow(desktop.Args ?? []);
            base.OnFrameworkInitializationCompleted();
        }

        private static Window BuildWindow(string[] args)
        {
            var registered = Registry.GetValue(@"HKEY_CURRENT_USER\" + RegistryPath, "InstallLocation", null) as string;
            var remove = args is ["--uninstall", _];
            var upgrade = !remove && !string.IsNullOrWhiteSpace(registered);
            var heading = remove ? "Uninstall PSN Reborn" : upgrade ? "Upgrade PSN Reborn" : "Install PSN Reborn";
            var window = new Window { Title = heading, Width = 640, SizeToContent = SizeToContent.Height, CanResize = false };
            var title = new TextBlock { Text = heading, Classes = { "title" } };
            var description = new TextBlock
            {
                Text = remove || upgrade ? "Close PSN Reborn and RPCS3 before continuing. Personal game data stays in place." :
                    "Install PSN Reborn and bundled RPCS3 for this Windows account.",
                TextWrapping = Avalonia.Media.TextWrapping.Wrap
            };
            var destination = new TextBox
            {
                Text = remove ? args[1] : registered ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", "PSN Reborn"),
                IsReadOnly = remove || upgrade,
                PlaceholderText = "Installation directory"
            };
            var desktop = new CheckBox { Content = "Desktop shortcut", IsChecked = true, IsVisible = !remove && !upgrade };
            var startMenu = new CheckBox { Content = "Start menu shortcut", IsChecked = true, IsVisible = !remove && !upgrade };
            var browse = new Button { Content = "Browse", Classes = { "tonal" }, IsVisible = !remove && !upgrade };
            browse.Click += async (_, _) =>
            {
                try
                {
                    var folders = await window.StorageProvider.OpenFolderPickerAsync(new FolderPickerOpenOptions { Title = "Choose installation folder" });
                    if (folders.Count > 0 && folders[0].TryGetLocalPath() is { } path)
                        destination.Text = path;
                }
                catch (Exception error)
                {
                    description.Text = error.Message;
                }
            };
            var progress = new ProgressBar { IsIndeterminate = true, IsVisible = false };
            var action = new Button { Content = remove ? "Uninstall" : upgrade ? "Upgrade" : "Install" };
            var close = new Button { Content = "Close", Classes = { "tonal" } };
            close.Click += (_, _) => window.Close();
            window.Closing += (_, e) => e.Cancel = progress.IsVisible;
            action.Click += async (_, _) =>
            {
                var target = destination.Text;
                if (string.IsNullOrWhiteSpace(target))
                {
                    description.Text = "Choose an installation directory.";
                    return;
                }
                var addDesktop = desktop.IsChecked == true;
                var addStartMenu = startMenu.IsChecked == true;
                action.IsEnabled = close.IsEnabled = browse.IsEnabled = destination.IsEnabled = desktop.IsEnabled = startMenu.IsEnabled = false;
                progress.IsVisible = true;
                try
                {
                    await RunOnSetupThreadAsync(() =>
                    {
                        if (remove) Remove(target);
                        else if (upgrade) Upgrade(target);
                        else Install(target, addDesktop, addStartMenu);
                    });
                    description.Text = remove ? "Application removed. Personal files preserved." : "PSN Reborn is ready.";
                }
                catch (Exception error)
                {
                    description.Text = error.Message;
                    action.IsEnabled = browse.IsEnabled = destination.IsEnabled = desktop.IsEnabled = startMenu.IsEnabled = true;
                }
                finally
                {
                    progress.IsVisible = false;
                    close.IsEnabled = true;
                }
            };
            window.Content = new Border
            {
                Classes = { "card" }, Margin = new Thickness(24),
                Child = new StackPanel
                {
                    Spacing = 12,
                    Children = { title, description, destination, browse, desktop, startMenu, progress,
                        new StackPanel { Orientation = Orientation.Horizontal, Spacing = 12, Children = { action, close } } }
                }
            };
            return window;
        }

        private static Task RunOnSetupThreadAsync(Action action)
        {
            // Windows shortcuts use apartment-threaded shell COM objects.
            var completion = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            var thread = new Thread(() =>
            {
                try
                {
                    action();
                    completion.SetResult();
                }
                catch (Exception error)
                {
                    completion.SetException(error);
                }
            });
            thread.SetApartmentState(ApartmentState.STA);
            thread.Start();
            return completion.Task;
        }
    }
}
#endif
