using System.IO.Compression;
using System.Text.Json;
using ThoCam.Core.Models;

namespace ThoCam.Core.Services.Catalog;

public sealed class OfflineCatalogService
{
    private readonly List<CameraSpec> _cameras = [];
    private readonly List<RecorderSpec> _recorders = [];
    private readonly List<LensSpec> _lenses = [];
    private readonly List<ResetGuide> _resetGuides = [];

    public OfflineCatalogService()
    {
        SeedBuiltInCatalog();
    }

    public IReadOnlyList<CameraSpec> Cameras => _cameras;
    public IReadOnlyList<RecorderSpec> Recorders => _recorders;
    public IReadOnlyList<LensSpec> Lenses => _lenses;
    public IReadOnlyList<ResetGuide> ResetGuides => _resetGuides;

    public IReadOnlyList<CameraSpec> SearchCameras(string query, string? brandFilter = null, int maxResults = 100)
    {
        string q = (query ?? "").Trim();
        IEnumerable<CameraSpec> src = _cameras;
        if (!string.IsNullOrWhiteSpace(brandFilter) && !brandFilter.Equals("Tất cả", StringComparison.OrdinalIgnoreCase))
            src = src.Where(c => c.Brand.Equals(brandFilter, StringComparison.OrdinalIgnoreCase));
        if (!string.IsNullOrEmpty(q))
            src = src.Where(c =>
                c.Model.Contains(q, StringComparison.OrdinalIgnoreCase) ||
                c.Brand.Contains(q, StringComparison.OrdinalIgnoreCase) ||
                c.Aliases.Any(a => a.Contains(q, StringComparison.OrdinalIgnoreCase)));
        return src.Take(maxResults).ToList();
    }

    public IReadOnlyList<RecorderSpec> SearchRecorders(string query, int maxResults = 100)
    {
        string q = (query ?? "").Trim();
        if (string.IsNullOrEmpty(q)) return _recorders.Take(maxResults).ToList();
        return _recorders
            .Where(r => r.Model.Contains(q, StringComparison.OrdinalIgnoreCase) ||
                        r.Brand.Contains(q, StringComparison.OrdinalIgnoreCase))
            .Take(maxResults)
            .ToList();
    }

    public IReadOnlyList<LensSpec> SearchLenses(string query, int maxResults = 100)
    {
        string q = (query ?? "").Trim();
        if (string.IsNullOrEmpty(q)) return _lenses.Take(maxResults).ToList();
        return _lenses
            .Where(l => l.Model.Contains(q, StringComparison.OrdinalIgnoreCase) ||
                        l.Vendor.Contains(q, StringComparison.OrdinalIgnoreCase))
            .Take(maxResults)
            .ToList();
    }

    public const long MaxDecompressedBytes = 50L * 1024 * 1024;

    /// <summary>
    /// Nạp bộ dữ liệu camera chuẩn CC0 (định dạng cameras.min.json hoặc .json.gz).
    /// </summary>
    public int ImportCc0CamerasFile(string filePath)
    {
        if (!File.Exists(filePath)) throw new FileNotFoundException("Không tìm thấy file dữ liệu camera.", filePath);
        using var fs = File.OpenRead(filePath);
        using Stream stream = filePath.EndsWith(".gz", StringComparison.OrdinalIgnoreCase)
            ? new GZipStream(fs, CompressionMode.Decompress)
            : fs;

        using var ms = new MemoryStream();
        byte[] buf = new byte[16384];
        long total = 0;
        int n;
        while ((n = stream.Read(buf, 0, buf.Length)) > 0)
        {
            total += n;
            if (total > MaxDecompressedBytes)
                throw new InvalidDataException($"Dữ liệu camera giải nén vượt quá giới hạn an toàn ({MaxDecompressedBytes / (1024 * 1024)} MB).");
            ms.Write(buf, 0, n);
        }
        ms.Position = 0;
        using var doc = JsonDocument.Parse(ms);
        if (!doc.RootElement.TryGetProperty("cams", out var camsEl) || camsEl.ValueKind != JsonValueKind.Array)
            return 0;

        var loaded = new List<CameraSpec>();
        foreach (var item in camsEl.EnumerateArray())
        {
            string id = item.TryGetProperty("i", out var pI) ? pI.GetString() ?? "" : "";
            string brand = item.TryGetProperty("b", out var pB) ? pB.GetString() ?? "" : "";
            string model = item.TryGetProperty("m", out var pM) ? pM.GetString() ?? "" : "";
            if (string.IsNullOrEmpty(model)) continue;

            var aliases = new List<string>();
            if (item.TryGetProperty("a", out var pA) && pA.ValueKind == JsonValueKind.Array)
                foreach (var a in pA.EnumerateArray()) if (a.GetString() is string s) aliases.Add(s);

            int w = 0, h = 0;
            if (item.TryGetProperty("r", out var pR) && pR.ValueKind == JsonValueKind.Array && pR.GetArrayLength() >= 2)
            {
                w = pR[0].GetInt32();
                h = pR[1].GetInt32();
            }

            string lenses = "";
            if (item.TryGetProperty("l", out var pL) && pL.ValueKind == JsonValueKind.Array)
            {
                var parts = new List<string>();
                foreach (var pair in pL.EnumerateArray())
                {
                    if (pair.ValueKind == JsonValueKind.Array && pair.GetArrayLength() >= 1)
                    {
                        var mm = pair[0].GetDouble();
                        var fov = pair.GetArrayLength() >= 2 ? $" ({pair[1].GetDouble():0.#}°)" : "";
                        parts.Add($"{mm:0.#}mm{fov}");
                    }
                }
                lenses = string.Join(", ", parts);
            }

            string form = item.TryGetProperty("t", out var pT) ? pT.GetString() ?? "" : "";
            string ip = item.TryGetProperty("ip", out var pIp) ? pIp.GetString() ?? "" : "";
            string ir = item.TryGetProperty("ir", out var pIr) ? $"{pIr}m" : "";
            bool onvif = item.TryGetProperty("o", out var pO) && pO.ValueKind == JsonValueKind.Number && pO.GetInt32() > 0;
            string poe = item.TryGetProperty("p", out var pP) && pP.ValueKind == JsonValueKind.Object && pP.TryGetProperty("std", out var std)
                ? $"802.3{std.GetString()}" : "";

            loaded.Add(new CameraSpec(id, brand, model, aliases, form, w, h, lenses, ir, ip, poe, onvif, "CC0 Datasheet Import"));
        }

        if (loaded.Count > 0)
        {
            _cameras.Clear();
            _cameras.AddRange(loaded);
        }
        return loaded.Count;
    }

    private void SeedBuiltInCatalog()
    {
        // Representative reference hardware specs (public datasheet facts, clean of copyrighted assets)
        _cameras.AddRange([
            new("hik-ds-2cd1021g0-i", "Hikvision", "DS-2CD1021G0-I", ["DS-2CD1021"], "bullet", 1920, 1080, "2.8mm (94°), 4mm (80°)", "30m", "IP67", "802.3af", true, "Reference datasheet"),
            new("hik-ds-2cd1043g2-i", "Hikvision", "DS-2CD1043G2-I", ["DS-2CD1043G2-LIU"], "bullet", 2560, 1440, "2.8mm (99°), 4mm (76°)", "30m", "IP67", "802.3af", true, "Reference datasheet"),
            new("dahua-ipc-hfw1230s-s5", "Dahua", "IPC-HFW1230S-S5", ["DH-IPC-HFW1230S"], "bullet", 1920, 1080, "2.8mm (102°), 3.6mm (84°)", "30m", "IP67", "802.3af", true, "Reference datasheet"),
            new("dahua-ipc-hdw2449t-s-il", "Dahua", "IPC-HDW2449T-S-IL", ["WizSense 4MP"], "turret", 2688, 1520, "2.8mm (95°), 3.6mm (78°)", "30m", "IP67", "802.3af", true, "Reference datasheet"),
            new("kb-kx-a2111n2", "KBVision", "KX-A2111N2", ["KX-A2112N2"], "bullet", 1920, 1080, "2.8mm (102°), 3.6mm (84°)", "30m", "IP67", "802.3af", true, "Reference datasheet"),
            new("unv-ipc2122lb-sf28", "Uniview", "IPC2122LB-SF28-A", ["IPC2122LB"], "bullet", 1920, 1080, "2.8mm (112.9°)", "30m", "IP67", "802.3af", true, "Reference datasheet"),
            new("imou-ipc-f22p", "IMOU", "IPC-F22P (Bullet 2C)", ["F22P"], "bullet", 1920, 1080, "2.8mm (102°)", "30m", "IP67", "12VDC", true, "Reference datasheet"),
            new("ezviz-h3c", "EZVIZ", "CS-H3c 2MP", ["H3c"], "bullet", 1920, 1080, "4mm (82°)", "30m", "IP67", "12VDC", false, "Reference datasheet"),
            new("tapo-c310", "TP-Link", "Tapo C310", ["C310"], "bullet", 2304, 1296, "3.89mm (88°)", "30m", "IP66", "9VDC", true, "Reference datasheet"),
            new("reolink-rlc-810a", "Reolink", "RLC-810A", ["810A"], "bullet", 3840, 2160, "4mm (87°)", "30m", "IP66", "802.3af", true, "Reference datasheet")
        ]);

        _recorders.AddRange([
            new("Hikvision", "DS-7104NI-Q1/4P/M", "nvr", 4, 1, 6, 40, 4, 4, "official-site", false),
            new("Hikvision", "DS-7608NI-Q2/8P", "nvr", 8, 2, 8, 80, 8, 8, "official-site", false),
            new("Hikvision", "DS-7616NXI-K2", "nvr", 16, 2, 10, 160, 12, 0, "official-site", false),
            new("Dahua", "NVR2108HS-8P-S3", "nvr", 8, 1, 16, 80, 12, 8, "official-site", false),
            new("Dahua", "NVR4216-16P-4KS2/L", "nvr", 16, 2, 10, 160, 8, 16, "official-site", false),
            new("KBVision", "KX-CAi4K8108N2", "nvr", 8, 1, 16, 80, 12, 0, "official-site", false),
            new("Uniview", "NVR301-08S3-P8", "nvr", 8, 1, 8, 64, 8, 8, "official-site", false),
            new("TP-Link", "VIGI NVR1008H-8MP", "nvr", 8, 1, 10, 80, 8, 8, "official-site", false),
            new("Reolink", "RLN8-410", "nvr", 8, 1, 6, 64, 12, 8, "official-site", false)
        ]);

        _lenses.AddRange([
            new("hikvision", "DS-2CD1021G0-I", "1/2.9\"", 1920, 1080, "fixed", [(2.8, 94), (4.0, 80)]),
            new("dahua", "IPC-HFW1230S-S5", "1/2.8\"", 1920, 1080, "fixed", [(2.8, 102), (3.6, 84)]),
            new("uniview", "IPC2122LB-SF28-A", "1/2.9\"", 1920, 1080, "fixed", [(2.8, 112.9), (4.0, 86.5)]),
            new("kbvision", "KX-A2111N2", "1/2.8\"", 1920, 1080, "fixed", [(2.8, 102), (3.6, 84)]),
            new("tplink", "VIGI C340", "1/3\"", 2560, 1440, "fixed", [(2.8, 102), (4.0, 79), (6.0, 48)])
        ]);

        _resetGuides.AddRange([
            new("Hikvision / HiLook", "Khôi phục mật khẩu qua SADP (XML / QR)",
            [
                "1. Kết nối máy tính cùng mạng LAN với camera/đầu ghi.",
                "2. Mở SADP Tool chính hãng, chọn thiết bị → bấm 'Forgot Password'.",
                "3. Xuất tệp XML (Export) hoặc quét QR bằng ứng dụng Hik-Partner Pro.",
                "4. Nhập tệp phản hồi từ hãng / mã bảo mật (chú ý không reboot thiết bị trong lúc chờ).",
                "5. Đặt mật khẩu mạnh mới (≥8 ký tự gồm chữ hoa, thường, số)."
            ], "https://www.hikvision.com/ca-en/support/how-to/faq/how-to-reset-password/"),
            new("Dahua / KBVision", "Reset bằng nút cứng hoặc ConfigTool",
            [
                "1. Cách 1 (Nút cứng): Ngắt nguồn, nhấn giữ nút Reset trên thân camera 10–15 giây trong khi cấp lại nguồn.",
                "2. Cách 2 (ConfigTool): Chọn thiết bị → Password Reset → quét QR gửi email/ứng dụng DMSS đã liên kết để nhận mã bảo mật.",
                "3. Sau reset, IP mặc định thường là 192.168.1.108 — cần khởi tạo mật khẩu mới trước khi sử dụng."
            ], "https://dahuawiki.com/Password_Reset"),
            new("EZVIZ / IMOU / Tapo", "Khôi phục thiết bị camera Wi-Fi",
            [
                "1. Cấp nguồn cho camera khởi động hoàn tất (~1 phút).",
                "2. Nhấn giữ nút Reset (gần khe thẻ nhớ) 5–10 giây đến khi nghe tiếng bíp / đèn nháy xanh đỏ.",
                "3. Nếu thiết bị đang gắn tài khoản cũ, cần gỡ liên kết (Unbind) từ tài khoản chính chủ trước khi gán lại."
            ], "https://support.ezviz.com/faq/article/How-to-reset-the-EZVIZ-security-camera")
        ]);
    }
}
