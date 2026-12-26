using ThoCam.Core.Models;
using ThoCam.Core.Services.Documents;

namespace ThoCam.Mobile.Pages;

public sealed class ProjectsPage : ContentPage
{
    private readonly Entry _nameEntry = new() { Placeholder = "Tên dự án" };
    private readonly Entry _clientEntry = new() { Placeholder = "Khách hàng" };
    private readonly Entry _phoneEntry = new() { Placeholder = "Số điện thoại" };
    private readonly VerticalStackLayout _listStack = new() { Spacing = 8 };

    public ProjectsPage()
    {
        Title = "Dự án";
        BackgroundColor = Color.FromArgb("#0b1424");

        var saveBtn = new Button { Text = "Lưu dự án", BackgroundColor = Color.FromArgb("#0ea5e9"), TextColor = Colors.Black };
        saveBtn.Clicked += async (_, _) =>
        {
            var p = App.Services.ActiveProject;
            p.Name = string.IsNullOrWhiteSpace(_nameEntry.Text) ? "Dự án mới" : _nameEntry.Text.Trim();
            p.ClientName = (_clientEntry.Text ?? "").Trim();
            p.Phone = (_phoneEntry.Text ?? "").Trim();
            App.Services.SaveActiveProject();
            RefreshUi();
            await DisplayAlert("Panadora", "Đã lưu dự án.", "OK");
        };

        var newBtn = new Button { Text = "+ Dự án mới" };
        newBtn.Clicked += (_, _) =>
        {
            var doc = new ProjectDocument { Name = $"Công trình {DateTime.Now:dd/MM HH:mm}" };
            App.Services.Repository.SaveProject(doc);
            App.Services.SwitchProject(doc);
            RefreshUi();
        };

        var csvBtn = new Button { Text = "Chia sẻ CSV vật tư" };
        csvBtn.Clicked += async (_, _) =>
        {
            string csv = SpreadsheetExportService.ExportMaterialsCsv(App.Services.Repository.LoadMaterials());
            string path = Path.Combine(FileSystem.CacheDirectory, "VatTu_Panadora.csv");
            await File.WriteAllTextAsync(path, csv);
            await Share.Default.RequestAsync(new ShareFileRequest { Title = "Danh mục vật tư Panadora", File = new ShareFile(path) });
        };

        Content = new ScrollView
        {
            Content = new VerticalStackLayout
            {
                Padding = 16,
                Spacing = 10,
                Children =
                {
                    new Label { Text = "Dự án đang mở", FontSize = 17, FontAttributes = FontAttributes.Bold, TextColor = Color.FromArgb("#38bdf8") },
                    _nameEntry, _clientEntry, _phoneEntry,
                    new HorizontalStackLayout { Spacing = 8, Children = { saveBtn, newBtn, csvBtn } },
                    new Label { Text = "Danh sách dự án", FontSize = 16, FontAttributes = FontAttributes.Bold, TextColor = Color.FromArgb("#38bdf8"), Margin = new Thickness(0, 10, 0, 0) },
                    _listStack
                }
            }
        };
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        RefreshUi();
    }

    private void RefreshUi()
    {
        var p = App.Services.ActiveProject;
        _nameEntry.Text = p.Name;
        _clientEntry.Text = p.ClientName;
        _phoneEntry.Text = p.Phone;

        _listStack.Children.Clear();
        foreach (var item in App.Services.Repository.LoadProjectIndex())
        {
            var btn = new Button
            {
                Text = $"{item.Name}  ({item.ClientName})",
                BackgroundColor = item.Id == p.Id ? Color.FromArgb("#0f3a52") : Color.FromArgb("#132238"),
                TextColor = Colors.White
            };
            btn.Clicked += (_, _) =>
            {
                if (App.Services.Repository.LoadProject(item.Id) is { } loaded)
                {
                    App.Services.SwitchProject(loaded);
                    RefreshUi();
                }
            };
            _listStack.Children.Add(btn);
        }
    }
}
