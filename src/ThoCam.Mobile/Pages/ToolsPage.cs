using ThoCam.Core.Models;
using ThoCam.Core.Services.Calculators;

namespace ThoCam.Mobile.Pages;

public sealed class ToolsPage : ContentPage
{
    public ToolsPage()
    {
        Title = "Công cụ";
        BackgroundColor = Color.FromArgb("#0b1424");

        var camsEntry = new Entry { Text = "8", Keyboard = Keyboard.Numeric, Placeholder = "Số camera" };
        var mpEntry = new Entry { Text = "2", Keyboard = Keyboard.Numeric, Placeholder = "Độ phân giải (MP)" };
        var daysEntry = new Entry { Text = "30", Keyboard = Keyboard.Numeric, Placeholder = "Số ngày lưu" };
        var hddOut = new Label { TextColor = Color.FromArgb("#cbd5e1"), FontSize = 13 };
        var hddBtn = new Button { Text = "Tính ổ cứng (H.265 / 15fps / RAID 5)", BackgroundColor = Color.FromArgb("#0ea5e9"), TextColor = Colors.Black };
        hddBtn.Clicked += (_, _) =>
        {
            try
            {
                int cams = int.Parse(camsEntry.Text ?? "8");
                double mp = double.Parse(mpEntry.Text ?? "2");
                int days = int.Parse(daysEntry.Text ?? "30");
                var r = StorageCalculator.Calculate(new StorageCalcInput(cams, mp, 15, VideoCodec.H265, 24, days, true, 0, RaidLevel.Raid5, 4, 4));
                hddOut.Text = $"Tổng băng thông: {r.TotalBandwidthMbps} Mbps | Mỗi ngày: {r.DailyStorageGb} GB\nCần tối thiểu: {r.RequiredUsableTb} TB | RAID5 (4x4TB): {r.RaidUsableCapacityTb} TB";
            }
            catch (Exception ex) { hddOut.Text = $"Lỗi: {ex.Message}"; }
        };

        var cidrEntry = new Entry { Text = "192.168.1.14/24", Placeholder = "IP/CIDR" };
        var subOut = new Label { TextColor = Color.FromArgb("#cbd5e1"), FontSize = 13 };
        var subBtn = new Button { Text = "Tính Subnet CIDR" };
        subBtn.Clicked += (_, _) =>
        {
            var r = SubnetAndPinoutService.CalculateSubnet(cidrEntry.Text ?? "");
            subOut.Text = r.IsValid
                ? $"CIDR: {r.CidrNotation} | Mask: {r.SubnetMask}\nHost: {r.FirstUsableHost} — {r.LastUsableHost} ({r.UsableHostCount} host)"
                : $"Lỗi: {r.Error}";
        };

        var macEntry = new Entry { Placeholder = "MAC OUI (vd: 44:19:B6:00:00:01)" };
        var ouiOut = new Label { TextColor = Color.FromArgb("#cbd5e1"), FontSize = 13 };
        var ouiBtn = new Button { Text = "Tra hãng theo MAC (OUI)" };
        ouiBtn.Clicked += (_, _) =>
        {
            string org = App.Services.ArpOui.LookupOui(macEntry.Text ?? "");
            ouiOut.Text = string.IsNullOrEmpty(org) ? "Không tìm thấy trong bảng OUI." : org;
        };

        Content = new ScrollView
        {
            Content = new VerticalStackLayout
            {
                Padding = 16,
                Spacing = 10,
                Children =
                {
                    new Label { Text = "Tính lưu trữ HDD / RAID", FontSize = 17, FontAttributes = FontAttributes.Bold, TextColor = Color.FromArgb("#38bdf8") },
                    camsEntry, mpEntry, daysEntry, hddBtn, hddOut,
                    new BoxView { HeightRequest = 1, Color = Color.FromArgb("#263d5e") },
                    new Label { Text = "Subnet & Tra OUI MAC", FontSize = 17, FontAttributes = FontAttributes.Bold, TextColor = Color.FromArgb("#38bdf8") },
                    cidrEntry, subBtn, subOut,
                    macEntry, ouiBtn, ouiOut
                }
            }
        };
    }
}
