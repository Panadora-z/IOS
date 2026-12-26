using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;
using ThoCam.Core.Services.Network;

namespace ThoCam.App.Views;

public partial class SettingsView : UserControl
{
    public SettingsView()
    {
        InitializeComponent();
        LoadFromSettings();
    }

    public void LoadFromSettings()
    {
        var s = App.Services.Settings;
        DarkThemeCheck.IsChecked = s.IsDarkTheme;
        RepairTradeCheck.IsChecked = s.EnablePcPrinterRepairTrade;
        KeepScreenCheck.IsChecked = s.KeepScreenOnLiveView;

        ContractorNameBox.Text = s.DefaultContractor.CompanyName;
        ContractorHotlineBox.Text = s.DefaultContractor.Hotline;
        ContractorAddrBox.Text = s.DefaultContractor.Address;

        DiscOnvifCheck.IsChecked = s.Discovery.EnableOnvifWsDiscovery;
        DiscSadpCheck.IsChecked = s.Discovery.EnableHikSadp;
        DiscUniviewCheck.IsChecked = s.Discovery.EnableUniviewWs;
        DiscTcpCheck.IsChecked = s.Discovery.EnableTcpPortScan;
        ListenMsBox.Text = s.Discovery.ListenTimeoutMs.ToString();
        ExtraPortsBox.Text = string.Join(", ", s.Discovery.ExtraPorts);

        LogBox.Text = App.Services.Logger.ReadAll();
    }

    private void OnToggleThemeClick(object sender, RoutedEventArgs e)
    {
        App.Services.Settings.IsDarkTheme = DarkThemeCheck.IsChecked == true;
        App.ApplyTheme(App.Services.Settings.IsDarkTheme);
        App.Services.SaveSettings();
    }

    private void OnSaveSettingsClick(object sender, RoutedEventArgs e)
    {
        var s = App.Services.Settings;
        s.IsDarkTheme = DarkThemeCheck.IsChecked == true;
        s.EnablePcPrinterRepairTrade = RepairTradeCheck.IsChecked == true;
        s.KeepScreenOnLiveView = KeepScreenCheck.IsChecked == true;

        s.DefaultContractor.CompanyName = ContractorNameBox.Text.Trim();
        s.DefaultContractor.Hotline = ContractorHotlineBox.Text.Trim();
        s.DefaultContractor.Address = ContractorAddrBox.Text.Trim();

        s.Discovery.EnableOnvifWsDiscovery = DiscOnvifCheck.IsChecked == true;
        s.Discovery.EnableHikSadp = DiscSadpCheck.IsChecked == true;
        s.Discovery.EnableUniviewWs = DiscUniviewCheck.IsChecked == true;
        s.Discovery.EnableTcpPortScan = DiscTcpCheck.IsChecked == true;
        s.Discovery.ListenTimeoutMs = int.TryParse(ListenMsBox.Text, out var ms) ? Math.Clamp(ms, 400, 8000) : 1500;
        s.Discovery.ExtraPorts = NetworkDiagnosticService.ParsePortExpression(ExtraPortsBox.Text).Take(16).ToList();

        App.Services.SaveSettings();
        MessageBox.Show("Đã lưu toàn bộ cài đặt.", "Panadora");
    }

    private void OnExportBackupClick(object sender, RoutedEventArgs e)
    {
        var dlg = new SaveFileDialog { Filter = "Panadora Backup (*.panabak;*.thocambak)|*.panabak;*.thocambak", FileName = $"Panadora-backup-{DateTime.Now:yyyyMMdd}.panabak" };
        if (dlg.ShowDialog() == true)
        {
            try
            {
                App.Services.BackupMerge.ExportBackup(App.Services.Repository, dlg.FileName, BackupPassBox.Password);
                App.Services.Settings.LastBackupAt = DateTime.UtcNow;
                App.Services.SaveSettings();
                MessageBox.Show($"Đã xuất bản sao lưu an toàn{(string.IsNullOrEmpty(BackupPassBox.Password) ? "" : " (mã hóa AES-256-GCM)")}:\n{dlg.FileName}", "Panadora");
            }
            catch (Exception ex) { MessageBox.Show($"Lỗi sao lưu: {ex.Message}", "Panadora"); }
        }
    }

    private void OnImportBackupClick(object sender, RoutedEventArgs e)
    {
        var dlg = new OpenFileDialog { Filter = "Panadora Backup (*.panabak;*.thocambak)|*.panabak;*.thocambak" };
        if (dlg.ShowDialog() == true)
        {
            try
            {
                var summary = App.Services.BackupMerge.ImportAndMergeBackup(App.Services.Repository, dlg.FileName, BackupPassBox.Password);
                var fresh = App.Services.Repository.EnsureAtLeastOneProject();
                App.Services.SwitchProject(fresh);

                string msg = $"Gộp sao lưu thành công!\n• Dự án mới: {summary.ProjectsAdded}\n• Dự án đã gộp: {summary.ProjectsMerged}\n• Vật tư mới: {summary.MaterialsMerged}\n• Combo mới: {summary.CombosMerged}";
                if (summary.HasTotalMismatchWarning)
                    msg += "\n\n⚠ CẢNH BÁO:\n" + string.Join("\n", summary.Warnings);
                MessageBox.Show(msg, "Panadora");
            }
            catch (Exception ex) { MessageBox.Show($"Không thể nhập sao lưu: {ex.Message}", "Panadora", MessageBoxButton.OK, MessageBoxImage.Warning); }
        }
    }

    private void OnRefreshLogClick(object sender, RoutedEventArgs e) => LogBox.Text = App.Services.Logger.ReadAll();

    private void OnClearLogClick(object sender, RoutedEventArgs e)
    {
        App.Services.Logger.Clear();
        LogBox.Text = App.Services.Logger.ReadAll();
    }
}
