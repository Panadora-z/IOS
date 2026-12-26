using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using ThoCam.Core.Models;
using ThoCam.Core.Services.Protocols;

namespace ThoCam.App.Views;

public partial class ScanView : UserControl
{
    private CancellationTokenSource? _scanCts;
    private IReadOnlyList<NicInfo> _nics = [];
    private DiscoveredDevice? _selected;

    public ScanView()
    {
        InitializeComponent();
        VendorCombo.ItemsSource = RtspService.Templates.Select(t => t.FamilyId).ToList();
        VendorCombo.SelectedItem = "hikvision";
        LoadNics();
    }

    public void TriggerScan() => OnStartScanClick(this, new RoutedEventArgs());

    private void LoadNics()
    {
        _nics = App.Services.NicService.GetActiveInterfaces();
        NicCombo.ItemsSource = _nics;
        if (_nics.Count > 0) NicCombo.SelectedIndex = 0;
        UpdateNicReadout();
    }

    private void UpdateNicReadout()
    {
        if (NicCombo.SelectedItem is NicInfo nic)
        {
            IpText.Text = nic.IpAddress;
            SubnetText.Text = $"{nic.SubnetMask} (/{nic.PrefixLength})";
            GatewayText.Text = nic.Gateway;
            HostsText.Text = $"{nic.UsableHosts} ({nic.NetworkCidr})";
        }
        else
        {
            IpText.Text = "Không có card mạng";
            SubnetText.Text = "-";
            GatewayText.Text = "-";
            HostsText.Text = "0";
        }
    }

    private void OnRefreshNicClick(object sender, RoutedEventArgs e) => LoadNics();
    private void OnNicChanged(object sender, SelectionChangedEventArgs e) => UpdateNicReadout();

    private async void OnStartScanClick(object sender, RoutedEventArgs e)
    {
        if (_scanCts is not null)
        {
            _scanCts.Cancel();
            return;
        }

        _scanCts = new CancellationTokenSource();
        ScanBtn.Content = "■ Dừng quét";
        ScanStatusText.Text = "Đang khởi chạy...";

        var preset = PresetWeb.IsChecked == true ? ScanPreset.Web
            : PresetNvr.IsChecked == true ? ScanPreset.NvrSdk
            : PresetFull.IsChecked == true ? ScanPreset.Full
            : ScanPreset.Cctv;

        try
        {
            var nic = NicCombo.SelectedItem as NicInfo;
            var progress = new Progress<string>(msg => ScanStatusText.Text = msg);
            var found = await App.Services.Discovery.ScanAsync(
                nic, preset, CustomRangeBox.Text.Trim(), App.Services.Settings.Discovery, progress, _scanCts.Token);

            App.Services.LastScannedDevices = found.ToList();
            DevicesGrid.ItemsSource = found;
            ScanStatusText.Text = $"Tìm thấy {found.Count} thiết bị.";
        }
        catch (OperationCanceledException)
        {
            ScanStatusText.Text = "Đã dừng quét.";
        }
        catch (Exception ex)
        {
            App.Services.Logger.Log("ERROR", "Scan", ex.Message);
            ScanStatusText.Text = $"Lỗi: {ex.Message}";
        }
        finally
        {
            _scanCts.Dispose();
            _scanCts = null;
            ScanBtn.Content = "▶ Bắt đầu quét LAN";
        }
    }

    private void OnDeviceSelected(object sender, SelectionChangedEventArgs e)
    {
        if (DevicesGrid.SelectedItem is not DiscoveredDevice dev) return;
        _selected = dev;
        TargetIpBox.Text = dev.IpAddress;
        TargetPortBox.Text = dev.OpenPorts.Contains(80) ? "80" : (dev.OpenPorts.FirstOrDefault(p => p is 8080 or 8000 or 2020) is int p && p > 0 ? p.ToString() : "80");
        VendorCombo.SelectedItem = RtspService.Templates.Any(t => t.FamilyId == dev.EffectiveVendor) ? dev.EffectiveVendor : "generic";

        SelectedSummaryText.Text = $"IP: {dev.IpAddress} | Hãng: {dev.EffectiveVendor} (OUI: {dev.OuiVendor})\nMAC: {dev.MacAddress} | Tuyến: {dev.IpRoute} | Nguồn: {dev.SourcesSummary}\nCổng mở: {dev.OpenPortsSummary}";

        if (dev.IsGatewayConflict || dev.IsLocalHostConflict)
        {
            ConflictBanner.Visibility = Visibility.Visible;
            ConflictBanner.Text = dev.IsGatewayConflict
                ? $"⚠ CẢNH BÁO TRÙNG IP: Thiết bị đang trùng địa chỉ Gateway/Router ({dev.IpAddress})!"
                : $"⚠ CẢNH BÁO TRÙNG IP: Thiết bị trùng địa chỉ IP máy tính này ({dev.IpAddress})!";
        }
        else
        {
            ConflictBanner.Visibility = Visibility.Collapsed;
        }

        // Always clear previous device's password first, then load project+MAC-scoped DPAPI secret if matched
        PassBox.Clear();
        string secretKey = BuildSecretKey(App.Services.ActiveProject.Id, dev.IpAddress, dev.MacAddress);
        if (App.Services.SecretStore.GetSecret(secretKey) is string saved)
        {
            PassBox.Password = saved;
            SelectedSummaryText.Text += "\n(Đã nạp mật khẩu DPAPI đã lưu riêng cho dự án & thiết bị này)";
        }
    }

    private static string BuildSecretKey(string projectId, string ip, string? mac)
    {
        string idPart = !string.IsNullOrWhiteSpace(mac)
            ? new string(mac.Where(Uri.IsHexDigit).Select(char.ToUpperInvariant).ToArray())
            : ip.Trim();
        return $"proj_{projectId}_cam_{idPart}";
    }

    private bool TryGetValidTarget(out string host, out int port)
    {
        host = TargetIpBox.Text.Trim();
        port = int.TryParse(TargetPortBox.Text.Trim(), out var p) ? p : 80;
        if (!CameraHttpProtocolService.IsValidHostAndPort(host, port))
        {
            DeviceOutputBox.Text = "Địa chỉ IP/Host hoặc cổng (1..65535) không hợp lệ.";
            return false;
        }
        return true;
    }

    private async void OnReadOnvifClick(object sender, RoutedEventArgs e)
    {
        if (!TryGetValidTarget(out var host, out var port)) return;
        DeviceOutputBox.Text = "Đang truy vấn ONVIF GetDeviceInformation...";
        var res = await App.Services.Onvif.GetDeviceInformationAsync(host, port, UserBox.Text.Trim(), PassBox.Password);
        DeviceOutputBox.Text = $"[{res.Protocol}] {(res.Success ? "THÀNH CÔNG" : "THẤT BẠI")}\nHãng: {res.Manufacturer}\nModel: {res.Model}\nFirmware: {res.FirmwareVersion}\nSerial: {res.SerialNumber}\nGhi chú: {res.Message}";
    }

    private async void OnReadIsapiClick(object sender, RoutedEventArgs e)
    {
        if (!TryGetValidTarget(out var host, out var port)) return;
        DeviceOutputBox.Text = "Đang truy vấn Hikvision ISAPI...";
        var res = await App.Services.CameraHttp.ReadHikvisionIsapiDeviceInfoAsync(host, port, UserBox.Text.Trim(), PassBox.Password);
        if (res.RequiresBasicAuthOptIn && ConfirmBasicAuth(host))
            res = await App.Services.CameraHttp.ReadHikvisionIsapiDeviceInfoAsync(host, port, UserBox.Text.Trim(), PassBox.Password, new BasicAuthPolicy(true));
        DeviceOutputBox.Text = $"[{res.Protocol}] {(res.Success ? "THÀNH CÔNG" : "THẤT BẠI")}\nModel: {res.Model}\nFirmware: {res.FirmwareVersion}\nSerial: {res.SerialNumber}\nGhi chú: {res.Message}";
    }

    private async void OnReadDahuaClick(object sender, RoutedEventArgs e)
    {
        if (!TryGetValidTarget(out var host, out var port)) return;
        DeviceOutputBox.Text = "Đang truy vấn Dahua CGI...";
        var res = await App.Services.CameraHttp.ReadDahuaSystemInfoAsync(host, port, UserBox.Text.Trim(), PassBox.Password);
        if (res.RequiresBasicAuthOptIn && ConfirmBasicAuth(host))
            res = await App.Services.CameraHttp.ReadDahuaSystemInfoAsync(host, port, UserBox.Text.Trim(), PassBox.Password, new BasicAuthPolicy(true));
        DeviceOutputBox.Text = $"[{res.Protocol}] {(res.Success ? "THÀNH CÔNG" : "THẤT BẠI")}\nModel: {res.Model}\nFirmware: {res.FirmwareVersion}\nSerial: {res.SerialNumber}\nGhi chú: {res.Message}";
    }

    private async void OnCheckRtspClick(object sender, RoutedEventArgs e)
    {
        if (!TryGetValidTarget(out var host, out _)) return;
        string family = VendorCombo.SelectedItem?.ToString() ?? "generic";
        string url = RtspService.BuildRtspUrl(family, host, 554, UserBox.Text.Trim(), PassBox.Password);
        DeviceOutputBox.Text = $"Đang kiểm tra RTSP TCP...\nURL: {RtspService.RedactRtspUrl(url)}";
        var check = await RtspService.CheckStreamAsync(url);
        App.Services.ActiveProject.StreamChecks.Insert(0, check);
        App.Services.SaveActiveProject();
        DeviceOutputBox.Text = $"URL: {check.RtspUrlRedacted}\nKết quả: {(check.Passed ? "ĐẠT" : "CHƯA ĐẠT")}\nTCP: {check.TcpReachable} | OPTIONS: {check.RtspOptionsOk} | DESCRIBE: {check.RtspDescribeOk}\nCodec: {check.DetectedCodec} | Độ trễ: {check.LatencyMs} ms\nGhi chú: {check.Message}\n(Đã lưu vào dự án '{App.Services.ActiveProject.Name}')";
    }

    private void OnOpenWebClick(object sender, RoutedEventArgs e)
    {
        if (!TryGetValidTarget(out var host, out var port)) return;
        string scheme = port == 443 ? "https" : "http";
        try { Process.Start(new ProcessStartInfo($"{scheme}://{host}:{port}/") { UseShellExecute = true }); }
        catch (Exception ex) { DeviceOutputBox.Text = $"Không mở được trình duyệt: {ex.Message}"; }
    }

    private void OnAttachToProjectClick(object sender, RoutedEventArgs e)
    {
        var dev = _selected ?? new DiscoveredDevice
        {
            IpAddress = TargetIpBox.Text.Trim(),
            DetectedVendor = VendorCombo.SelectedItem?.ToString() ?? "unknown"
        };
        if (!App.Services.ActiveProject.Devices.Any(d => d.IpAddress == dev.IpAddress))
            App.Services.ActiveProject.Devices.Add(dev);
        App.Services.SaveActiveProject();
        DeviceOutputBox.Text = $"Đã gắn thiết bị {dev.IpAddress} vào dự án '{App.Services.ActiveProject.Name}'.";
    }

    private void OnSaveSecretClick(object sender, RoutedEventArgs e)
    {
        if (!TryGetValidTarget(out var ip, out _)) return;
        if (string.IsNullOrEmpty(PassBox.Password)) return;
        string? mac = _selected is not null && string.Equals(_selected.IpAddress, ip, StringComparison.OrdinalIgnoreCase)
            ? _selected.MacAddress
            : null;
        string secretKey = BuildSecretKey(App.Services.ActiveProject.Id, ip, mac);
        App.Services.SecretStore.SetSecret(secretKey, PassBox.Password);
        DeviceOutputBox.Text = $"Đã lưu mật khẩu riêng cho dự án '{App.Services.ActiveProject.Name}' / {ip} bằng Windows DPAPI (không xuất ra JSON/Backup).";
    }

    private void OnBatchIpPlanClick(object sender, RoutedEventArgs e)
    {
        var nic = NicCombo.SelectedItem as NicInfo;
        var devs = App.Services.LastScannedDevices;
        if (devs.Count == 0)
        {
            DeviceOutputBox.Text = "Chưa có thiết bị nào được quét. Hãy quét LAN trước khi lập kế hoạch đổi IP hàng loạt.";
            return;
        }
        string startIp = nic is not null ? string.Join(".", nic.IpAddress.Split('.').Take(3)) + ".101" : "192.168.1.101";
        var plan = IpValidationService.BuildBatchPlan(devs, startIp, nic?.SubnetMask ?? "255.255.255.0", nic?.Gateway ?? "192.168.1.1", "8.8.8.8", nic?.IpAddress);
        DeviceOutputBox.Text = "=== KẾ HOẠCH ĐỔI IP HÀNG LOẠT (XEM TRƯỚC) ===\n" +
            string.Join("\n", plan.Select(i => $"{i.CurrentIp} → {i.TargetIp} ({i.Route}) | {(i.IsValid ? "Hợp lệ" : "LỖI: " + i.ValidationError)}{(i.CrossSubnetWarning ? " [Khác subnet]" : "")}"));
    }

    private static bool ConfirmBasicAuth(string ip) =>
        MessageBox.Show(
            $"Thiết bị {ip} chỉ hỗ trợ đăng nhập HTTP Basic (mật khẩu truyền dạng rõ trên mạng LAN).\nBạn có chắc chắn tin cậy mạng này và cho phép gửi riêng cho thiết bị này?",
            "Cảnh báo bảo mật HTTP Basic", MessageBoxButton.YesNo, MessageBoxImage.Warning) == MessageBoxResult.Yes;
}
