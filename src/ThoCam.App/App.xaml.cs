using System.Windows;

namespace ThoCam.App;

public partial class App : Application
{
    public static AppServices Services { get; private set; } = null!;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        Services = new AppServices();
        ApplyTheme(Services.Settings.IsDarkTheme);

        DispatcherUnhandledException += (_, args) =>
        {
            Services.Logger.Log("ERROR", "UI", args.Exception.ToString());
            MessageBox.Show($"Đã xảy ra lỗi không mong muốn (đã ghi nhật ký an toàn):\n{args.Exception.Message}",
                "Panadora", MessageBoxButton.OK, MessageBoxImage.Warning);
            args.Handled = true;
        };
    }

    public static void ApplyTheme(bool isDark)
    {
        var dicts = Current.Resources.MergedDictionaries;
        dicts.Clear();
        dicts.Add(new ResourceDictionary
        {
            Source = new Uri(isDark ? "Themes/DarkTheme.xaml" : "Themes/LightTheme.xaml", UriKind.Relative)
        });
    }
}
