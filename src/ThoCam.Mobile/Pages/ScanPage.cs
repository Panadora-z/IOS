using ThoCam.Core.Models;
using ThoCam.Core.Services.Protocols;

namespace ThoCam.Mobile.Pages;

public sealed class ScanPage : ContentPage
{
    private readonly Entry _rangeEntry = new() { Placeholder = "Dải IP tùy chọn (vd: 192.168.1.1/24)" };
    private readonly Entry _hostEntry = new() { Placeholder = "IP thiết bị (vd: 192.168.1.64)" };
    private readonly Entry _portEntry = new() { Placeholder = "Cổng", Text = "80", Keyboard = Keyboard.Numeric };
    private readonly Entry _userEntry = new() { Placeholder = "Tài khoản", Text = "admin" };
    private readonly Entry _passEntry = new() { Placeholder = "Mật khẩu", IsPassword = true };
    private readonly Picker _vendorPicker = new() { Title = "Hãng RTSP" };
    private readonly Label _statusLabel = new() { Text = "Sẵn sàng quét mạng LAN.", TextColor = Color.FromArgb("#94a3b8") };
    private readonly Label _outLabel = new() { Text = "", FontFamily = "Courier", FontSize = 13, TextColor = Color.FromArgb("#e2e8f0") };
    private readonly VerticalStackLayout _devicesStack = new() { Spacing = 8 };

    public ScanPage()
    {
        Title = "Panadora — Quét LAN";
        BackgroundColor = Color.FromArgb("#0b1424");

        _vendorPicker.ItemsSource = RtspService.Templates.Select(t => t.FamilyId).ToList();
        _vendorPicker.SelectedIndex = 0;

        var scanBtn = new Button { Text = "▶ Quét thiết bị LAN", BackgroundColor = Color.FromArgb("#0ea5e9"), TextColor = Colors.Black, FontAttributes = FontAttributes.Bold };
        scanBtn.Clicked += async (_, _) => await RunScanAsync(scanBtn);

        var onvifBtn = new Button { Text = "ONVIF" };
        onvifBtn.Clicked += async (_, _) => await RunOnvifAsync();

        var isapiBtn = new Button { Text = "ISAPI" };
        isapiBtn.Clicked += async (_, _) => await RunCameraHttpAsync(true);

        var dahuaBtn = new Button { Text = "Dahua" };
        dahuaBtn.Clicked += async (_, _) => await RunCameraHttpAsync(false);

        var rtspBtn = new Button { Text = "RTSP TCP", BackgroundColor = Color.FromArgb("#0ea5e9"), TextColor = Colors.Black };
        rtspBtn.Clicked += async (_, _) => await RunRtspAsync();

        var saveKeyBtn = new Button { Text = "Lưu MK vào Keychain" };
        saveKeyBtn.Clicked += async (_, _) =>
        {
            string host = (_hostEntry.Text ?? "").Trim();
            if (!CameraHttpProtocolService.IsValidHostAndPort(host, 80) || string.IsNullOrEmpty(_passEntry.Text))
            {
                await DisplayAlert("Panadora", "Nhập IP hợp lệ và mật khẩu trước khi lưu.", "OK");
                return;
            }
            App.Services.SecretStore.SetSecret($"proj_{App.Services.ActiveProject.Id}_cam_{host}", _passEntry.Text);
            await DisplayAlert("Panadora", $"Đã lưu mật khẩu cho {host} vào iOS Keychain.", "OK");
        };

        Content = new ScrollView
        {
            Content = new VerticalStackLayout
            {
                Padding = 16,
                Spacing = 10,
                Children =
                {
                    new Label { Text = "Quét Camera LAN (ONVIF / SADP / TCP)", FontSize = 17, FontAttributes = FontAttributes.Bold, TextColor = Color.FromArgb("#38bdf8") },
                    _rangeEntry, scanBtn, _statusLabel, _devicesStack,
                    new BoxView { HeightRequest = 1, Color = Color.FromArgb("#263d5e"), Margin = new Thickness(0, 6) },
                    new Label { Text = "Truy vấn thiết bị & Kiểm tra RTSP", FontSize = 16, FontAttributes = FontAttributes.Bold, TextColor = Color.FromArgb("#38bdf8") },
                    _hostEntry, _portEntry, _userEntry, _passEntry, _vendorPicker,
                    new HorizontalStackLayout { Spacing = 8, Children = { onvifBtn, isapiBtn, dahuaBtn, rtspBtn } },
                    saveKeyBtn,
                    _outLabel
                }
            }
        };
    }

    private async Task RunScanAsync(Button btn)
    {
        btn.IsEnabled = false;
        _statusLabel.Text = "Đang quét mạng LAN...";
        _devicesStack.Children.Clear();
        try
        {
            var nic = App.Services.NicService.GetPrimaryInterface();
            var settings = App.Services.Repository.LoadSettings().Discovery;
            var found = await App.Services.Discovery.ScanAsync(nic, ScanPreset.Cctv, _rangeEntry.Text?.Trim(), settings);
            _statusLabel.Text = $"Tìm thấy {found.Count} thiết bị.";
            foreach (var d in found)
            {
                var pickBtn = new Button
                {
                    Text = $"{d.IpAddress}  •  {d.EffectiveVendor}  ({d.OpenPortsSummary})",
                    BackgroundColor = Color.FromArgb("#132238"),
                    TextColor = Colors.White
                };
                pickBtn.Clicked += (_, _) =>
                {
                    _hostEntry.Text = d.IpAddress;
                    _portEntry.Text = d.OpenPorts.Contains(80) ? "80" : (d.OpenPorts.FirstOrDefault() is int p && p > 0 ? p.ToString() : "80");
                    _passEntry.Text = "";
                    string key = $"proj_{App.Services.ActiveProject.Id}_cam_{d.IpAddress}";
                    if (App.Services.SecretStore.GetSecret(key) is string saved) _passEntry.Text = saved;
                };
                _devicesStack.Children.Add(pickBtn);
            }
        }
        catch (Exception ex) { _statusLabel.Text = $"Lỗi quét: {ex.Message}"; }
        finally { btn.IsEnabled = true; }
    }

    private async Task RunOnvifAsync()
    {
        string host = (_hostEntry.Text ?? "").Trim();
        int port = int.TryParse(_portEntry.Text, out int p) ? p : 80;
        _outLabel.Text = "Đang truy vấn ONVIF...";
        var r = await App.Services.Onvif.GetDeviceInformationAsync(host, port, _userEntry.Text?.Trim() ?? "admin", _passEntry.Text ?? "");
        _outLabel.Text = $"[ONVIF] {(r.Success ? "OK" : "LỖI")}\n{r.Manufacturer} {r.Model} ({r.FirmwareVersion})\nSN: {r.SerialNumber}\n{r.Message}";
    }

    private async Task RunCameraHttpAsync(bool isHik)
    {
        string host = (_hostEntry.Text ?? "").Trim();
        int port = int.TryParse(_portEntry.Text, out int p) ? p : 80;
        string user = _userEntry.Text?.Trim() ?? "admin";
        string pass = _passEntry.Text ?? "";
        _outLabel.Text = isHik ? "Đang đọc ISAPI..." : "Đang đọc Dahua CGI...";

        var r = isHik
            ? await App.Services.CameraHttp.ReadHikvisionIsapiDeviceInfoAsync(host, port, user, pass)
            : await App.Services.CameraHttp.ReadDahuaSystemInfoAsync(host, port, user, pass);

        if (r.RequiresBasicAuthOptIn && await DisplayAlert("Cảnh báo HTTP Basic",
                $"Thiết bị {host} chỉ hỗ trợ HTTP Basic (mật khẩu dạng rõ trên LAN). Cho phép gửi riêng cho thiết bị này?", "Cho phép", "Hủy"))
        {
            var policy = new BasicAuthPolicy(true);
            r = isHik
                ? await App.Services.CameraHttp.ReadHikvisionIsapiDeviceInfoAsync(host, port, user, pass, policy)
                : await App.Services.CameraHttp.ReadDahuaSystemInfoAsync(host, port, user, pass, policy);
        }
        _outLabel.Text = $"[{r.Protocol}] {(r.Success ? "OK" : "LỖI")}\nModel: {r.Model} | FW: {r.FirmwareVersion}\nSN: {r.SerialNumber}\n{r.Message}";
    }

    private async Task RunRtspAsync()
    {
        string host = (_hostEntry.Text ?? "").Trim();
        string family = _vendorPicker.SelectedItem?.ToString() ?? "hikvision";
        string url = RtspService.BuildRtspUrl(family, host, 554, _userEntry.Text?.Trim() ?? "admin", _passEntry.Text ?? "");
        _outLabel.Text = $"Đang kiểm tra RTSP...\n{RtspService.RedactRtspUrl(url)}";
        var check = await RtspService.CheckStreamAsync(url);
        App.Services.ActiveProject.StreamChecks.Insert(0, check);
        App.Services.SaveActiveProject();
        _outLabel.Text = $"URL: {check.RtspUrlRedacted}\n{(check.Passed ? "ĐẠT" : "CHƯA ĐẠT")} | Codec: {check.DetectedCodec} | {check.LatencyMs} ms\n{check.Message}";
    }
}
