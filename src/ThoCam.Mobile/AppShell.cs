using ThoCam.Mobile.Pages;

namespace ThoCam.Mobile;

public sealed class AppShell : Shell
{
    public AppShell()
    {
        BackgroundColor = Color.FromArgb("#0b1424");
        var tabBar = new TabBar();
        tabBar.Items.Add(new ShellContent { Title = "Quét LAN", Route = "scan", ContentTemplate = new DataTemplate(typeof(ScanPage)) });
        tabBar.Items.Add(new ShellContent { Title = "Dự án", Route = "projects", ContentTemplate = new DataTemplate(typeof(ProjectsPage)) });
        tabBar.Items.Add(new ShellContent { Title = "Công cụ", Route = "tools", ContentTemplate = new DataTemplate(typeof(ToolsPage)) });
        tabBar.Items.Add(new ShellContent { Title = "Báo giá", Route = "quote", ContentTemplate = new DataTemplate(typeof(SignOffPage)) });
        tabBar.Items.Add(new ShellContent { Title = "Cài đặt", Route = "settings", ContentTemplate = new DataTemplate(typeof(SettingsPage)) });
        Items.Add(tabBar);
    }
}
