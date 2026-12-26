using System.IO;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;
using ThoCam.Core.Models;
using ThoCam.Core.Services.Documents;

namespace ThoCam.App.Views;

public partial class ProjectsView : UserControl
{
    private List<MaterialItem> _materials = [];

    public ProjectsView()
    {
        InitializeComponent();
        JobKindCombo.ItemsSource = new[] { "install", "maintenance", "repair_pc_printer" };
        JobStatusCombo.ItemsSource = new[] { "scheduled", "in_progress", "handed_over", "warranty" };
        RefreshAll();
        App.Services.ActiveProjectChanged += () => Dispatcher.Invoke(RefreshAll);
    }

    public void RefreshAll()
    {
        var idx = App.Services.Repository.LoadProjectIndex();
        ProjectsGrid.ItemsSource = idx;

        var p = App.Services.ActiveProject;
        ProjNameBox.Text = p.Name;
        ClientNameBox.Text = p.ClientName;
        ClientPhoneBox.Text = p.Phone;
        JobKindCombo.SelectedItem = p.JobKind;
        JobStatusCombo.SelectedItem = p.JobStatus;

        if (p.MergeTotalMismatchWarning)
        {
            MergeWarningText.Visibility = Visibility.Visible;
            MergeWarningText.Text = "⚠ " + p.MergeWarningDetail;
        }
        else MergeWarningText.Visibility = Visibility.Collapsed;

        var totals = QuoteService.ComputeTotals(p.Quote);
        ProjStatsText.Text = $"Mã dự án: {p.Id} • Thiết bị: {p.Devices.Count} • Ghim mặt bằng: {p.Pins.Count} • Kiểm tra luồng: {p.StreamChecks.Count} • Tổng báo giá: {totals.GrandTotal:N0} VND";

        _materials = App.Services.Repository.LoadMaterials();
        MaterialsGrid.ItemsSource = null;
        MaterialsGrid.ItemsSource = _materials;

        var allProjects = App.Services.Repository.LoadAllProjects();
        WarrantyGrid.ItemsSource = WarrantyTrackerService.EvaluateAll(allProjects);
    }

    private void OnProjectSelected(object sender, SelectionChangedEventArgs e)
    {
        if (ProjectsGrid.SelectedItem is not ProjectIndexItem item) return;
        if (item.Id == App.Services.ActiveProject.Id) return;
        var loaded = App.Services.Repository.LoadProject(item.Id);
        if (loaded is not null) App.Services.SwitchProject(loaded);
    }

    private void OnCreateProjectClick(object sender, RoutedEventArgs e)
    {
        var doc = new ProjectDocument
        {
            Name = $"Công trình {DateTime.Now:dd/MM HH:mm}",
            Contractor = App.Services.Settings.DefaultContractor
        };
        App.Services.Repository.SaveProject(doc);
        App.Services.SwitchProject(doc);
    }

    private void OnSaveProjectClick(object sender, RoutedEventArgs e)
    {
        var p = App.Services.ActiveProject;
        p.Name = string.IsNullOrWhiteSpace(ProjNameBox.Text) ? "Dự án chưa đặt tên" : ProjNameBox.Text.Trim();
        p.ClientName = ClientNameBox.Text.Trim();
        p.Phone = ClientPhoneBox.Text.Trim();
        p.JobKind = JobKindCombo.SelectedItem?.ToString() ?? "install";
        p.JobStatus = JobStatusCombo.SelectedItem?.ToString() ?? "scheduled";
        App.Services.SaveActiveProject();
        MessageBox.Show("Đã lưu dự án (kèm bản sao an toàn .bak).", "Panadora", MessageBoxButton.OK, MessageBoxImage.Information);
    }

    private void OnDeleteProjectClick(object sender, RoutedEventArgs e)
    {
        var p = App.Services.ActiveProject;
        if (MessageBox.Show($"Xóa dự án '{p.Name}'?", "Xác nhận", MessageBoxButton.YesNo, MessageBoxImage.Warning) != MessageBoxResult.Yes)
            return;
        App.Services.Repository.DeleteProject(p.Id);
        var next = App.Services.Repository.EnsureAtLeastOneProject();
        App.Services.SwitchProject(next);
    }

    private void OnAddMaterialClick(object sender, RoutedEventArgs e)
    {
        if (string.IsNullOrWhiteSpace(MatNameBox.Text)) return;
        _materials.Add(new MaterialItem
        {
            Sku = string.IsNullOrWhiteSpace(MatSkuBox.Text) ? $"VT-{_materials.Count + 1:D3}" : MatSkuBox.Text.Trim(),
            Name = MatNameBox.Text.Trim(),
            Unit = string.IsNullOrWhiteSpace(MatUnitBox.Text) ? "Cái" : MatUnitBox.Text.Trim(),
            UnitPrice = QuoteService.ParseMoneyVnd(MatPriceBox.Text),
            DefaultWarrantyMonths = int.TryParse(MatWarBox.Text, out var m) ? Math.Max(0, m) : 24,
            Category = "Vật tư"
        });
        App.Services.Repository.SaveMaterials(_materials);
        MatSkuBox.Clear();
        MatNameBox.Clear();
        RefreshAll();
    }

    private void OnExportCsvClick(object sender, RoutedEventArgs e)
    {
        var dlg = new SaveFileDialog { Filter = "CSV (*.csv)|*.csv", FileName = "VatTu_Panadora.csv" };
        if (dlg.ShowDialog() == true)
        {
            File.WriteAllText(dlg.FileName, SpreadsheetExportService.ExportMaterialsCsv(_materials));
            MessageBox.Show("Đã xuất danh mục vật tư ra CSV (đã bảo vệ chống công thức độc hại).", "Panadora");
        }
    }

    private void OnImportCsvClick(object sender, RoutedEventArgs e)
    {
        var dlg = new OpenFileDialog { Filter = "CSV (*.csv)|*.csv" };
        if (dlg.ShowDialog() == true)
        {
            var imported = SpreadsheetExportService.ImportMaterialsCsv(File.ReadAllText(dlg.FileName));
            _materials.AddRange(imported);
            App.Services.Repository.SaveMaterials(_materials);
            RefreshAll();
            MessageBox.Show($"Đã nhập thêm {imported.Count} vật tư từ CSV.", "Panadora");
        }
    }

    private void OnAddWarrantyClick(object sender, RoutedEventArgs e)
    {
        if (string.IsNullOrWhiteSpace(WarItemBox.Text)) return;
        var p = App.Services.ActiveProject;
        p.Warranties.Add(new WarrantyItem
        {
            ProjectId = p.Id,
            ProjectName = p.Name,
            ItemName = WarItemBox.Text.Trim(),
            SerialNumber = WarSerialBox.Text.Trim(),
            InstalledAt = DateTime.Today,
            WarrantyMonths = int.TryParse(WarMonthsBox.Text, out var m) ? Math.Max(1, m) : 24,
            NextMaintenanceAt = DateTime.Today.AddMonths(6)
        });
        App.Services.SaveActiveProject();
        WarItemBox.Clear();
        WarSerialBox.Clear();
        RefreshAll();
    }
}
