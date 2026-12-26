using System.Text;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;
using ThoCam.Core.Models;
using ThoCam.Core.Services.Calculators;
using ThoCam.Core.Services.Network;
using ThoCam.Core.Services.Protocols;

namespace ThoCam.App.Views;

public partial class ToolsView : UserControl
{
    public ToolsView()
    {
        InitializeComponent();

        // Pre-fill real gateway instead of hardcoded 192.168.1.1
        var nic = App.Services.NicService.GetPrimaryInterface();
        DiagHostBox.Text = nic?.Gateway ?? "192.168.1.1";
        SubnetInputBox.Text = nic is not null ? $"{nic.IpAddress}/{nic.PrefixLength}" : "192.168.1.14/24";

        HddCodecCombo.ItemsSource = Enum.GetValues<VideoCodec>();
        HddCodecCombo.SelectedItem = VideoCodec.H265;
        HddRaidCombo.ItemsSource = Enum.GetValues<RaidLevel>();
        HddRaidCombo.SelectedItem = RaidLevel.Raid5;

        SensorCombo.ItemsSource = LensDoriCalculator.StandardSensors.Keys.ToList();
        SensorCombo.SelectedItem = "1/2.8\"";

        PinoutGrid.ItemsSource = SubnetAndPinoutService.GetRj45PoePinout();
        CatalogGrid.ItemsSource = App.Services.Catalog.SearchCameras("");

        RtspVendorCombo.ItemsSource = RtspService.Templates.Select(t => t.FamilyId).ToList();
        RtspVendorCombo.SelectedItem = "hikvision";

        var sb = new StringBuilder("HƯỚNG DẪN KHÔI PHỤC MẬT KHẨU CAMERA PHỔ BIẾN:\n");
        foreach (var g in App.Services.Catalog.ResetGuides)
        {
            sb.AppendLine($"\n■ {g.Brand} — {g.MethodTitle}");
            foreach (var step in g.Steps) sb.AppendLine("   " + step);
        }
        ResetGuidesText.Text = sb.ToString();

        // Compute initial defaults so calculators show immediate live numbers
        OnCalcHddClick(this, new RoutedEventArgs());
        OnCalcPoeClick(this, new RoutedEventArgs());
        OnCalcDoriClick(this, new RoutedEventArgs());
        OnCalcSubnetClick(this, new RoutedEventArgs());
        OnBuildRtspClick(this, new RoutedEventArgs());
    }

    private async void OnTcpPingClick(object sender, RoutedEventArgs e)
    {
        string host = DiagHostBox.Text.Trim();
        var ports = NetworkDiagnosticService.ParsePortExpression(DiagPortsBox.Text);
        int port = ports.Count > 0 ? ports[0] : 80;
        DiagOutputBox.Text = $"Đang TCP Ping {host}:{port}...";
        var rep = await App.Services.Diagnostics.TcpPingAsync(host, port, count: 5);
        var sb = new StringBuilder();
        sb.AppendLine($"TCP Ping {rep.Host}:{rep.Port} — Nhận {rep.Received}/{rep.Sent} (Mất {rep.LossPercent}%)");
        sb.AppendLine($"Min: {rep.MinMs} ms | Avg: {rep.AvgMs} ms | Max: {rep.MaxMs} ms | Jitter: {rep.JitterMs} ms");
        sb.AppendLine($"Chẩn đoán: {rep.DiagnosticHint}\n");
        foreach (var s in rep.Samples)
            sb.AppendLine(s.Success ? $"  #{s.Sequence}: OK ({s.LatencyMs} ms)" : $"  #{s.Sequence}: LỖI ({s.Error})");
        DiagOutputBox.Text = sb.ToString();
    }

    private async void OnPortCheckClick(object sender, RoutedEventArgs e)
    {
        string host = DiagHostBox.Text.Trim();
        var ports = NetworkDiagnosticService.ParsePortExpression(DiagPortsBox.Text);
        if (ports.Count == 0) { DiagOutputBox.Text = "Danh sách cổng không hợp lệ (vd: 80, 554, 8000-8010)."; return; }
        DiagOutputBox.Text = $"Đang kiểm tra {ports.Count} cổng trên {host}...";
        var res = await App.Services.Diagnostics.CheckPortsAsync(host, ports);
        DiagOutputBox.Text = $"KẾT QUẢ KIỂM TRA CỔNG ({host}):\n" +
            string.Join("\n", res.Select(r => $"  Cổng {r.Port,5} ({r.ServiceName,-16}): {(r.IsOpen ? $"MỞ ({r.LatencyMs} ms)" : "Đóng")}"));
    }

    private async void OnTracerouteClick(object sender, RoutedEventArgs e)
    {
        string target = string.IsNullOrWhiteSpace(DiagHostBox.Text) ? "1.1.1.1" : DiagHostBox.Text.Trim();
        DiagOutputBox.Text = $"Đang chạy Traceroute (TTL 1..15) tới {target} & kiểm tra CGNAT...";
        var hopsTask = App.Services.Diagnostics.TracerouteAsync(target, maxTtl: 15);
        var pubIpTask = App.Services.Diagnostics.GetPublicIpAsync();
        await Task.WhenAll(hopsTask, pubIpTask);

        var cgnat = NetworkDiagnosticService.EvaluateCgnat(pubIpTask.Result, WanIpBox.Text.Trim(), hopsTask.Result);
        var sb = new StringBuilder();
        sb.AppendLine($"IP công khai: {(string.IsNullOrEmpty(cgnat.PublicIp) ? "(Không lấy được / Offline)" : cgnat.PublicIp)}");
        sb.AppendLine($"Đánh giá CGNAT [{cgnat.Confidence}]: {cgnat.Explanation}\n");
        foreach (var h in cgnat.Hops)
            sb.AppendLine($"  Hop {h.Ttl,2}: {h.Address,-16} {h.LatencyMs,6} ms  [{h.Status}]{(h.IsCgnatRange ? " <-- DẢI CGNAT 100.64.0.0/10" : "")}");
        DiagOutputBox.Text = sb.ToString();
    }

    private async void OnSpeedTestClick(object sender, RoutedEventArgs e)
    {
        DiagOutputBox.Text = "Đang đo tốc độ mạng (Cloudflare Edge)...";
        var res = await App.Services.Diagnostics.RunSpeedTestAsync();
        DiagOutputBox.Text = res.Success
            ? $"Máy chủ: {res.ServerName}\nĐộ trễ: {res.PingMs} ms\nTải xuống (Download): {res.DownloadMbps} Mbps\nTải lên (Upload): {res.UploadMbps} Mbps"
            : res.Message;
    }

    private async void OnDohClick(object sender, RoutedEventArgs e)
    {
        string domain = DiagHostBox.Text.Trim();
        if (string.IsNullOrEmpty(domain) || char.IsDigit(domain[0])) domain = "cloudflare.com";
        DiagOutputBox.Text = $"Đang truy vấn DoH cho {domain}...";
        var res = await App.Services.Diagnostics.QueryDohAsync(domain);
        DiagOutputBox.Text = res.Success
            ? $"[{res.Provider}] {res.Domain} ({res.RecordType}) — {res.LatencyMs} ms:\n  " + string.Join("\n  ", res.Answers)
            : $"Lỗi DoH: {res.Error}";
    }

    private async void OnWifiScanClick(object sender, RoutedEventArgs e)
    {
        DiagOutputBox.Text = "Đang quét mạng Wi-Fi qua Windows WLAN...";
        var spots = await App.Services.Diagnostics.ScanWindowsWifiAsync("Khảo sát hiện trường");
        if (spots.Count == 0)
        {
            DiagOutputBox.Text = "Không tìm thấy điểm Wi-Fi (máy tính không có card Wi-Fi hoặc đang tắt Wi-Fi).";
            return;
        }
        App.Services.ActiveProject.WifiSpots.AddRange(spots);
        App.Services.SaveActiveProject();
        DiagOutputBox.Text = $"Đã quét {spots.Count} điểm Wi-Fi (đã lưu vào dự án):\n" +
            string.Join("\n", spots.Select(s => $"  {s.Ssid,-24} | {s.Bssid} | Tín hiệu: {s.SignalPercent}% | Kênh {s.Channel} | {s.RadioType}"));
    }

    private void OnCalcHddClick(object sender, RoutedEventArgs e)
    {
        try
        {
            int cams = int.Parse(HddCamsBox.Text);
            double mp = double.Parse(HddMpBox.Text);
            int fps = int.Parse(HddFpsBox.Text);
            int days = int.Parse(HddDaysBox.Text);
            int drives = int.Parse(HddDrivesBox.Text);
            double size = double.Parse(HddSizeBox.Text);
            var codec = (VideoCodec)(HddCodecCombo.SelectedItem ?? VideoCodec.H265);
            var raid = (RaidLevel)(HddRaidCombo.SelectedItem ?? RaidLevel.None);

            var r = StorageCalculator.Calculate(new StorageCalcInput(cams, mp, fps, codec, 24, days, true, 0, raid, drives, size));
            HddResultText.Text = $"Bitrate/cam: {r.BitrateMbpsPerCamera} Mbps | Tổng băng thông: {r.TotalBandwidthMbps} Mbps\n" +
                                 $"Mỗi ngày: {r.DailyStorageGb} GB | Cần tối thiểu: {r.RequiredUsableTb} TB ({days} ngày)\n" +
                                 $"Khả dụng {raid}: {r.RaidUsableCapacityTb} TB / Raw {r.RawDriveCapacityTb} TB → {(r.CapacitySufficient ? "ĐỦ DUNG LƯỢNG ✓" : $"THIẾU (gợi ý ≥ {r.RecommendedMinDrives} ổ)")}";
        }
        catch (Exception ex) { HddResultText.Text = $"Input không hợp lệ: {ex.Message}"; }
    }

    private void OnCalcPoeClick(object sender, RoutedEventArgs e)
    {
        try
        {
            int q1 = int.Parse(PoeStdQtyBox.Text); double w1 = double.Parse(PoeStdWBox.Text);
            int q2 = int.Parse(PoePtzQtyBox.Text); double w2 = double.Parse(PoePtzWBox.Text);
            double len = double.Parse(PoeLenBox.Text); int awg = int.Parse(PoeAwgBox.Text);

            var r = PoeAndCableCalculator.Calculate(new PoeCalcInput(
                [new("Cam cố định", q1, w1), new("PTZ/Tải cao", q2, w2)], 48.0, len, awg, 20));
            PoeResultText.Text = $"Tổng cổng: {r.TotalPortsNeeded} | Công suất thực: {r.TotalDrawWatts}W | Ngân sách (+20%): {r.RecommendedBudgetWatts}W\n" +
                                 $"Gợi ý: {r.RecommendedSwitch}\n" +
                                 $"Sụt áp ước tính ({len}m, {awg}AWG): -{r.EstimatedVoltageDropVolts}V → còn {r.VoltageAtCameraVolts}V ({(r.VoltageWithinSpec ? "Đạt chuẩn" : "Cảnh báo tụt áp")})" +
                                 (r.Warnings.Count > 0 ? "\n⚠ " + string.Join("\n⚠ ", r.Warnings) : "");
        }
        catch (Exception ex) { PoeResultText.Text = $"Input không hợp lệ: {ex.Message}"; }
    }

    private void OnCalcDoriClick(object sender, RoutedEventArgs e)
    {
        try
        {
            string sensorKey = SensorCombo.SelectedItem?.ToString() ?? "1/2.8\"";
            var (sw, sh) = LensDoriCalculator.StandardSensors[sensorKey];
            double focal = double.Parse(FocalBox.Text);
            int pxW = int.Parse(ResWBox.Text);
            double dist = double.Parse(DistBox.Text);

            var r = LensDoriCalculator.Calculate(new LensDoriInput(sw, sh, focal, pxW, (int)(pxW * 9.0 / 16.0), dist));
            DoriResultText.Text = $"Góc nhìn: HFOV {r.HorizontalFovDeg}° | VFOV {r.VerticalFovDeg}° | DFOV {r.DiagonalFovDeg}°\n" +
                                  $"Tại {dist}m: bề rộng khung {r.SceneWidthAtTargetMeters}m ({r.PixelsPerMeterAtTarget} px/m) → {r.DoriLevelAtTarget}\n" +
                                  $"IEC 62676-4: Identify ≤ {r.IdentifyMaxMeters}m | Recognise ≤ {r.RecogniseMaxMeters}m | Observe ≤ {r.ObserveMaxMeters}m | Detect ≤ {r.DetectMaxMeters}m";
        }
        catch (Exception ex) { DoriResultText.Text = $"Input không hợp lệ: {ex.Message}"; }
    }

    private void OnCalcSubnetClick(object sender, RoutedEventArgs e)
    {
        var r = SubnetAndPinoutService.CalculateSubnet(SubnetInputBox.Text);
        SubnetResultText.Text = r.IsValid
            ? $"CIDR: {r.CidrNotation} | Mask: {r.SubnetMask} | Wildcard: {r.WildcardMask}\nNetwork: {r.NetworkAddress} | Broadcast: {r.BroadcastAddress}\nDải host: {r.FirstUsableHost} — {r.LastUsableHost} ({r.UsableHostCount} host)"
            : $"Lỗi: {r.Error}";
    }

    private void OnSearchCatalogClick(object sender, RoutedEventArgs e)
    {
        CatalogGrid.ItemsSource = App.Services.Catalog.SearchCameras(CatalogSearchBox.Text);
    }

    private void OnImportCc0Click(object sender, RoutedEventArgs e)
    {
        var dlg = new OpenFileDialog { Filter = "Camera DB (*.json;*.gz)|*.json;*.gz" };
        if (dlg.ShowDialog() == true)
        {
            try
            {
                int count = App.Services.Catalog.ImportCc0CamerasFile(dlg.FileName);
                CatalogGrid.ItemsSource = App.Services.Catalog.SearchCameras("");
                MessageBox.Show($"Đã nạp thành công {count:N0} model camera.", "Panadora");
            }
            catch (Exception ex) { MessageBox.Show($"Lỗi nạp file: {ex.Message}", "Panadora"); }
        }
    }

    private void OnLookupOuiClick(object sender, RoutedEventArgs e)
    {
        string org = App.Services.ArpOui.LookupOui(OuiMacBox.Text);
        OuiResultText.Text = string.IsNullOrEmpty(org) ? "Không tìm thấy tiền tố MAC trong bảng OUI." : org;
    }

    private void OnBuildRtspClick(object sender, RoutedEventArgs e)
    {
        string family = RtspVendorCombo.SelectedItem?.ToString() ?? "hikvision";
        int port = int.TryParse(RtspPortBox.Text, out var p) ? p : 554;
        int ch = int.TryParse(RtspChanBox.Text, out var c) ? c : 1;
        RtspUrlBox.Text = RtspService.BuildRtspUrl(family, RtspHostBox.Text.Trim(), port, RtspUserBox.Text.Trim(), RtspPassBox.Password, ch, RtspMainCheck.IsChecked == true);
    }

    private async void OnTestRtspClick(object sender, RoutedEventArgs e)
    {
        RtspOutputBox.Text = "Đang kiểm tra RTSP TCP...";
        var res = await RtspService.CheckStreamAsync(RtspUrlBox.Text.Trim());
        RtspOutputBox.Text = $"URL (đã ẩn MK): {res.RtspUrlRedacted}\nKết quả: {(res.Passed ? "ĐẠT" : "CHƯA ĐẠT")}\nTCP: {res.TcpReachable} | OPTIONS: {res.RtspOptionsOk} | DESCRIBE: {res.RtspDescribeOk}\nCodec: {res.DetectedCodec} | Độ trễ: {res.LatencyMs} ms\nChi tiết: {res.Message}";
    }
}
