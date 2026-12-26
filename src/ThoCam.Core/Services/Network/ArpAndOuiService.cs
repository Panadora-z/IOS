using System.Diagnostics;
using System.IO.Compression;
using System.Text.RegularExpressions;

namespace ThoCam.Core.Services.Network;

public sealed partial class ArpAndOuiService
{
    private readonly Dictionary<string, string> _ouiMap = new(StringComparer.OrdinalIgnoreCase);

    public ArpAndOuiService()
    {
        SeedCommonCctvOuis();
    }

    public int LoadedOuiCount => _ouiMap.Count;

    private const long MaxDecompressedBytes = 25 * 1024 * 1024;
    private const int MaxLines = 200_000;

    public int LoadOuiTsvFile(string filePath)
    {
        if (!File.Exists(filePath)) throw new FileNotFoundException("Không tìm thấy tệp OUI.", filePath);
        using var fs = File.OpenRead(filePath);
        using Stream stream = filePath.EndsWith(".gz", StringComparison.OrdinalIgnoreCase)
            ? new GZipStream(fs, CompressionMode.Decompress)
            : fs;
        using var reader = new StreamReader(stream);

        int count = 0;
        int linesRead = 0;
        long bytesApprox = 0;
        while (reader.ReadLine() is string line)
        {
            linesRead++;
            bytesApprox += (line.Length + 1L) * sizeof(char);
            if (linesRead > MaxLines || bytesApprox > MaxDecompressedBytes)
                throw new InvalidDataException("Tệp OUI vượt quá giới hạn dung lượng/số dòng cho phép.");

            if (string.IsNullOrWhiteSpace(line) || line.StartsWith('#')) continue;
            var tab = line.IndexOf('\t');
            if (tab <= 0) continue;
            string prefix = line[..tab].Trim().ToUpperInvariant();
            string org = line[(tab + 1)..].Trim();
            if (prefix.Length == 6 && !string.IsNullOrEmpty(org))
            {
                _ouiMap[prefix] = org;
                count++;
            }
        }
        return count;
    }

    public string LookupOui(string macAddress)
    {
        if (string.IsNullOrWhiteSpace(macAddress)) return "";
        string hex = new(macAddress.Where(Uri.IsHexDigit).Select(char.ToUpperInvariant).ToArray());
        if (hex.Length < 6) return "";
        return _ouiMap.TryGetValue(hex[..6], out var org) ? org : "";
    }

    public async Task<Dictionary<string, string>> ReadWindowsArpTableAsync(CancellationToken ct = default)
    {
        var map = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        if (!OperatingSystem.IsWindows()) return map;
        try
        {
            using var proc = new Process
            {
                StartInfo = new ProcessStartInfo
                {
                    FileName = Path.Combine(Environment.SystemDirectory, "arp.exe"),
                    Arguments = "-a",
                    RedirectStandardOutput = true,
                    UseShellExecute = false,
                    CreateNoWindow = true
                }
            };
            proc.Start();
            string output = await proc.StandardOutput.ReadToEndAsync(ct);
            await proc.WaitForExitAsync(ct);

            foreach (Match m in ArpEntryRegex().Matches(output))
            {
                string ip = m.Groups[1].Value;
                string mac = m.Groups[2].Value.Replace('-', ':').ToUpperInvariant();
                if (mac != "FF:FF:FF:FF:FF:FF")
                    map[ip] = mac;
            }
        }
        catch
        {
            // Graceful fallback: return empty map if ARP cannot be read
        }
        return map;
    }

    private void SeedCommonCctvOuis()
    {
        // IEEE public MA-L prefixes for major CCTV vendors (can be extended by LoadOuiTsvFile)
        var pairs = new (string Prefix, string Org)[]
        {
            ("4419B6", "Hangzhou Hikvision Digital Technology Co.,Ltd."),
            ("C056E3", "Hangzhou Hikvision Digital Technology Co.,Ltd."),
            ("BCAD28", "Hangzhou Hikvision Digital Technology Co.,Ltd."),
            ("2857BE", "Hangzhou Hikvision Digital Technology Co.,Ltd."),
            ("A41437", "Hangzhou Hikvision Digital Technology Co.,Ltd."),
            ("38AF29", "Zhejiang Dahua Technology Co., Ltd."),
            ("E0508B", "Zhejiang Dahua Technology Co., Ltd."),
            ("9002A9", "Zhejiang Dahua Technology Co., Ltd."),
            ("A0BD1D", "Zhejiang Dahua Technology Co., Ltd."),
            ("4C11BF", "Zhejiang Dahua Technology Co., Ltd."),
            ("48EA63", "Zhejiang Uniview Technologies Co., Ltd."),
            ("6C1C71", "Zhejiang Uniview Technologies Co., Ltd."),
            ("ACCC8E", "Axis Communications AB"),
            ("00408C", "Axis Communications AB"),
            ("000918", "Hanwha Vision Co., Ltd."),
            ("00166C", "Samsung Techwin Co., Ltd."),
            ("EC71DB", "Reolink Innovation Limited"),
            ("B0BE76", "TP-Link Corporation Limited"),
            ("50C7BF", "TP-Link Corporation Limited"),
            ("001212", "PLUS Corporation / Xiongmai"),
            ("7C6D62", "EZVIZ Inc."),
            ("C8028F", "Dahua Zhilian (IMOU)"),
            ("D4A33D", "KBVision")
        };
        foreach (var (p, o) in pairs) _ouiMap[p] = o;
    }

    [GeneratedRegex(@"(\d{1,3}(?:\.\d{1,3}){3})\s+([0-9a-fA-F]{2}(?:-[0-9a-fA-F]{2}){5})")]
    private static partial Regex ArpEntryRegex();
}
