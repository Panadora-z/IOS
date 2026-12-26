namespace ThoCam.Mobile.Pages;

public sealed class SettingsPage : ContentPage
{
    private readonly Entry _passEntry = new() { Placeholder = "Mật khẩu mã hóa .panabak (tùy chọn)", IsPassword = true };
    private readonly Label _logLabel = new() { FontFamily = "Courier", FontSize = 12, TextColor = Color.FromArgb("#cbd5e1") };

    public SettingsPage()
    {
        Title = "Cài đặt";
        BackgroundColor = Color.FromArgb("#0b1424");

        var expBtn = new Button { Text = "Xuất & Chia sẻ sao lưu (.panabak)", BackgroundColor = Color.FromArgb("#0ea5e9"), TextColor = Colors.Black };
        expBtn.Clicked += async (_, _) =>
        {
            string path = Path.Combine(FileSystem.CacheDirectory, $"Panadora-backup-{DateTime.Now:yyyyMMdd}.panabak");
            App.Services.BackupMerge.ExportBackup(App.Services.Repository, path, string.IsNullOrEmpty(_passEntry.Text) ? null : _passEntry.Text);
            await Share.Default.RequestAsync(new ShareFileRequest { Title = "Sao lưu Panadora", File = new ShareFile(path) });
        };

        var impBtn = new Button { Text = "Nhập & Gộp tệp .panabak" };
        impBtn.Clicked += async (_, _) =>
        {
            var picked = await FilePicker.Default.PickAsync();
            if (picked is null) return;
            try
            {
                var s = App.Services.BackupMerge.ImportAndMergeBackup(App.Services.Repository, picked.FullPath, string.IsNullOrEmpty(_passEntry.Text) ? null : _passEntry.Text);
                App.Services.SwitchProject(App.Services.Repository.EnsureAtLeastOneProject());
                await DisplayAlert("Panadora", $"Đã nhập {s.ProjectsAdded} dự án mới, gộp {s.ProjectsMerged} dự án.", "OK");
            }
            catch (Exception ex) { await DisplayAlert("Lỗi nhập sao lưu", ex.Message, "OK"); }
        };

        var logBtn = new Button { Text = "Xem nhật ký lỗi" };
        logBtn.Clicked += (_, _) => _logLabel.Text = App.Services.Logger.ReadAll();

        Content = new ScrollView
        {
            Content = new VerticalStackLayout
            {
                Padding = 16,
                Spacing = 10,
                Children =
                {
                    new Label { Text = "Panadora iOS — Copyright (C) 2026 Panadora", FontSize = 15, FontAttributes = FontAttributes.Bold, TextColor = Color.FromArgb("#38bdf8") },
                    _passEntry, expBtn, impBtn, logBtn, _logLabel
                }
            }
        };
    }
}
