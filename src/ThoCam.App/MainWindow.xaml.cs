using System.Windows;
using System.Windows.Input;
using ThoCam.App.Views;

namespace ThoCam.App;

public partial class MainWindow : Window
{
    private readonly ScanView _scanView = new();
    private readonly ProjectsView _projectsView = new();
    private readonly ToolsView _toolsView = new();
    private readonly PlansView _plansView = new();
    private readonly SignOffView _signOffView = new();
    private readonly SettingsView _settingsView = new();

    public MainWindow()
    {
        InitializeComponent();
        PageHost.Content = _scanView;
        UpdateChrome();
        App.Services.ActiveProjectChanged += () => Dispatcher.Invoke(UpdateChrome);
    }

    private void UpdateChrome()
    {
        ActiveProjNameText.Text = App.Services.ActiveProject.Name;
        var nic = App.Services.NicService.GetPrimaryInterface();
        StatusNicText.Text = nic is not null
            ? $"↔ {nic.InterfaceType} ({nic.Name})  •  IP: {nic.IpAddress}  •  GW: {nic.Gateway}"
            : "↔ Chưa phát hiện card mạng đang kết nối";
    }

    private void OnNavScanClick(object sender, RoutedEventArgs e) => PageHost.Content = _scanView;
    private void OnNavProjectsClick(object sender, RoutedEventArgs e) { _projectsView.RefreshAll(); PageHost.Content = _projectsView; }
    private void OnNavToolsClick(object sender, RoutedEventArgs e) => PageHost.Content = _toolsView;
    private void OnNavPlansClick(object sender, RoutedEventArgs e) { _plansView.LoadFloors(); PageHost.Content = _plansView; }
    private void OnNavSignOffClick(object sender, RoutedEventArgs e) { _signOffView.LoadFromProject(); PageHost.Content = _signOffView; }
    private void OnNavSettingsClick(object sender, RoutedEventArgs e) { _settingsView.LoadFromSettings(); PageHost.Content = _settingsView; }

    private void OnWindowKeyDown(object sender, KeyEventArgs e)
    {
        if (Keyboard.Modifiers == ModifierKeys.Control && e.Key == Key.R)
        {
            PageHost.Content = _scanView;
            _scanView.TriggerScan();
            e.Handled = true;
        }
        else if (Keyboard.Modifiers == ModifierKeys.Control && e.Key == Key.D)
        {
            App.Services.Settings.IsDarkTheme = !App.Services.Settings.IsDarkTheme;
            App.ApplyTheme(App.Services.Settings.IsDarkTheme);
            App.Services.SaveSettings();
            _settingsView.LoadFromSettings();
            e.Handled = true;
        }
    }
}
