using System.Diagnostics;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text.Json;
using System.Text.RegularExpressions;
using ThoCam.Core.Models;
using ThoCam.Core.Services.Calculators;

namespace ThoCam.Core.Services.Network;

public sealed class NetworkDiagnosticService
{
    // Strict TLS HttpClient for external Internet endpoints (never bypasses certificates)
    private readonly HttpClient _internetHttp;

    public NetworkDiagnosticService(HttpClient? internetHttp = null)
    {
        _internetHttp = internetHttp ?? new HttpClient { Timeout = TimeSpan.FromSeconds(10) };
    }

    public async Task<PingReport> TcpPingAsync(string host, int port = 80, int count = 5, int timeoutMs = 1500, CancellationToken ct = default)
    {
        host = (host ?? "").Trim();
        if (string.IsNullOrEmpty(host))
            return new PingReport("", port, 0, 0, 100, 0, 0, 0, 0, [], "Vui lòng nhập IP hoặc tên miền.");

        count = Math.Clamp(count, 1, 20);
        var samples = new List<PingSample>(count);

        for (int i = 1; i <= count; i++)
        {
            ct.ThrowIfCancellationRequested();
            var sw = Stopwatch.StartNew();
            try
            {
                using var tcp = new TcpClient();
                using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                cts.CancelAfter(timeoutMs);
                await tcp.ConnectAsync(host, port, cts.Token);
                sw.Stop();
                samples.Add(new PingSample(i, true, Math.Round(sw.Elapsed.TotalMilliseconds, 2)));
            }
            catch (Exception ex)
            {
                sw.Stop();
                samples.Add(new PingSample(i, false, 0, ex.Message));
            }
            if (i < count) await Task.Delay(150, ct);
        }

        var ok = samples.Where(s => s.Success).Select(s => s.LatencyMs).ToList();
        int received = ok.Count;
        double loss = Math.Round((count - received) * 100.0 / count, 1);
        double min = received > 0 ? ok.Min() : 0;
        double max = received > 0 ? ok.Max() : 0;
        double avg = received > 0 ? Math.Round(ok.Average(), 2) : 0;
        double jitter = 0;
        if (ok.Count >= 2)
        {
            double diffs = 0;
            for (int i = 1; i < ok.Count; i++) diffs += Math.Abs(ok[i] - ok[i - 1]);
            jitter = Math.Round(diffs / (ok.Count - 1), 2);
        }

        string hint = received == 0
            ? $"Không có phản hồi TCP cổng {port} sau {count} lượt. Kiểm tra lại IP, dây mạng, dải subnet hoặc cổng dịch vụ."
            : loss > 0
                ? $"Mất {loss}% gói tin (Jitter {jitter} ms) — đường truyền chập chờn."
                : $"Kết nối ổn định (TB {avg} ms, Jitter {jitter} ms).";

        return new PingReport(host, port, count, received, loss, min, avg, max, jitter, samples, hint);
    }

    public static IReadOnlyList<int> ParsePortExpression(string expression)
    {
        var ports = new SortedSet<int>();
        if (string.IsNullOrWhiteSpace(expression)) return [];
        foreach (var raw in expression.Split([',', ';', ' '], StringSplitOptions.RemoveEmptyEntries))
        {
            var tok = raw.Trim();
            if (tok.Contains('-'))
            {
                var p = tok.Split('-', 2);
                if (int.TryParse(p[0], out int a) && int.TryParse(p[1], out int b))
                {
                    if (a > b) (a, b) = (b, a);
                    for (int cur = Math.Max(1, a); cur <= Math.Min(65535, b) && ports.Count < 256; cur++)
                        ports.Add(cur);
                }
            }
            else if (int.TryParse(tok, out int single) && single is >= 1 and <= 65535)
            {
                ports.Add(single);
            }
        }
        return ports.ToList();
    }

    public async Task<IReadOnlyList<PortCheckResult>> CheckPortsAsync(string host, IEnumerable<int> ports, int timeoutMs = 800, CancellationToken ct = default)
    {
        var portList = ports.Where(p => p is >= 1 and <= 65535).Distinct().OrderBy(p => p).ToList();
        var results = new PortCheckResult[portList.Count];
        using var sem = new SemaphoreSlim(32);

        var tasks = portList.Select(async (port, idx) =>
        {
            await sem.WaitAsync(ct);
            try
            {
                var sw = Stopwatch.StartNew();
                bool isOpen = false;
                try
                {
                    using var tcp = new TcpClient();
                    using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                    cts.CancelAfter(timeoutMs);
                    await tcp.ConnectAsync(host, port, cts.Token);
                    isOpen = true;
                }
                catch { }
                sw.Stop();
                results[idx] = new PortCheckResult(port, GetCommonServiceName(port), isOpen, isOpen ? Math.Round(sw.Elapsed.TotalMilliseconds, 1) : 0);
            }
            finally { sem.Release(); }
        });

        await Task.WhenAll(tasks);
        return results;
    }

    public async Task<IReadOnlyList<TraceHop>> TracerouteAsync(string target, int maxTtl = 15, int timeoutMs = 1500, CancellationToken ct = default)
    {
        var hops = new List<TraceHop>();
        maxTtl = Math.Clamp(maxTtl, 1, 30);
        using var ping = new Ping();
        var buffer = new byte[32];

        for (int ttl = 1; ttl <= maxTtl; ttl++)
        {
            ct.ThrowIfCancellationRequested();
            try
            {
                var opts = new PingOptions(ttl, true);
                var sw = Stopwatch.StartNew();
                var reply = await ping.SendPingAsync(target, timeoutMs, buffer, opts);
                sw.Stop();

                string addr = reply.Address?.ToString() ?? "*";
                bool cgnat = SubnetAndPinoutService.IsCgnatIp(addr);
                hops.Add(new TraceHop(ttl, addr, Math.Round(sw.Elapsed.TotalMilliseconds, 1), reply.Status.ToString(), cgnat));

                if (reply.Status == IPStatus.Success) break;
            }
            catch (Exception ex)
            {
                hops.Add(new TraceHop(ttl, "*", 0, ex.Message, false));
            }
        }
        return hops;
    }

    public static CgnatAssessment EvaluateCgnat(string publicIp, string? routerWanIp, IReadOnlyList<TraceHop> hops)
    {
        string pub = (publicIp ?? "").Trim();
        string wan = (routerWanIp ?? "").Trim();
        bool hopInCgnat = hops.Any(h => h.IsCgnatRange);

        if (!string.IsNullOrEmpty(wan) && !string.IsNullOrEmpty(pub))
        {
            if (string.Equals(wan, pub, StringComparison.OrdinalIgnoreCase))
                return new CgnatAssessment(pub, wan, false, "Xác nhận", "Không có CGNAT: IP WAN trên router trùng khớp hoàn toàn với IP công khai.", hops);
            if (SubnetAndPinoutService.IsCgnatIp(wan))
                return new CgnatAssessment(pub, wan, true, "Xác nhận", $"Phát hiện CGNAT (RFC 6598): IP WAN router ({wan}) nằm trong dải 100.64.0.0/10 và khác IP công khai ({pub}).", hops);
            return new CgnatAssessment(pub, wan, true, "Cao", $"NAT nhiều lớp / CGNAT: IP WAN router ({wan}) khác IP công khai ({pub}). Mở port trực tiếp sẽ không hoạt động.", hops);
        }

        if (hopInCgnat)
            return new CgnatAssessment(pub, wan, true, "Gợi ý mạnh", "Traceroute đi qua địa chỉ dải CGNAT 100.64.0.0/10. Nhập thêm IP WAN từ router để xác nhận tuyệt đối.", hops);

        return new CgnatAssessment(pub, wan, false, "Gợi ý", "Traceroute chưa thấy dấu hiệu CGNAT. Nhập IP WAN đọc trên router để xác nhận chắc chắn.", hops);
    }

    public async Task<string> GetPublicIpAsync(CancellationToken ct = default)
    {
        string[] endpoints = ["https://api.ipify.org", "https://checkip.amazonaws.com/"];
        foreach (var url in endpoints)
        {
            try
            {
                var txt = (await _internetHttp.GetStringAsync(url, ct)).Trim();
                if (IPAddress.TryParse(txt, out _)) return txt;
            }
            catch { }
        }
        return "";
    }

    public async Task<DnsQueryResult> QueryDohAsync(string domain, string recordType = "A", CancellationToken ct = default)
    {
        domain = (domain ?? "").Trim();
        if (string.IsNullOrEmpty(domain))
            return new DnsQueryResult("Cloudflare DoH", "", recordType, false, [], 0, "Tên miền rỗng.");

        var sw = Stopwatch.StartNew();
        try
        {
            string url = $"https://cloudflare-dns.com/dns-query?name={Uri.EscapeDataString(domain)}&type={Uri.EscapeDataString(recordType)}";
            using var req = new HttpRequestMessage(HttpMethod.Get, url);
            req.Headers.Add("Accept", "application/dns-json");
            using var resp = await _internetHttp.SendAsync(req, ct);
            resp.EnsureSuccessStatusCode();
            string json = await resp.Content.ReadAsStringAsync(ct);
            sw.Stop();

            using var doc = JsonDocument.Parse(json);
            var answers = new List<string>();
            if (doc.RootElement.TryGetProperty("Answer", out var ans) && ans.ValueKind == JsonValueKind.Array)
            {
                foreach (var a in ans.EnumerateArray())
                {
                    if (a.TryGetProperty("data", out var d)) answers.Add(d.GetString() ?? "");
                }
            }
            return new DnsQueryResult("Cloudflare DoH", domain, recordType, true, answers, Math.Round(sw.Elapsed.TotalMilliseconds, 1));
        }
        catch (Exception ex)
        {
            sw.Stop();
            return new DnsQueryResult("Cloudflare DoH", domain, recordType, false, [], Math.Round(sw.Elapsed.TotalMilliseconds, 1), ex.Message);
        }
    }

    public async Task<SpeedTestResult> RunSpeedTestAsync(CancellationToken ct = default)
    {
        try
        {
            // Latency probe to Cloudflare edge
            var swPing = Stopwatch.StartNew();
            using (var head = await _internetHttp.GetAsync("https://speed.cloudflare.com/__down?bytes=1", ct))
                head.EnsureSuccessStatusCode();
            swPing.Stop();
            double pingMs = Math.Round(swPing.Elapsed.TotalMilliseconds, 1);

            // Download 5 MB test payload
            const int downBytes = 5_000_000;
            var swDown = Stopwatch.StartNew();
            var data = await _internetHttp.GetByteArrayAsync($"https://speed.cloudflare.com/__down?bytes={downBytes}", ct);
            swDown.Stop();
            double downMbps = Math.Round((data.Length * 8.0) / (swDown.Elapsed.TotalSeconds * 1_000_000.0), 2);

            // Upload 1 MB test payload
            const int upBytes = 1_000_000;
            var payload = new byte[upBytes];
            var swUp = Stopwatch.StartNew();
            using (var content = new ByteArrayContent(payload))
            using (var upResp = await _internetHttp.PostAsync("https://speed.cloudflare.com/__up", content, ct))
                upResp.EnsureSuccessStatusCode();
            swUp.Stop();
            double upMbps = Math.Round((upBytes * 8.0) / (swUp.Elapsed.TotalSeconds * 1_000_000.0), 2);

            return new SpeedTestResult("Cloudflare Edge", pingMs, downMbps, upMbps, true, "Đo tốc độ hoàn tất.");
        }
        catch (Exception ex)
        {
            return new SpeedTestResult("Cloudflare Edge", 0, 0, 0, false, $"Không thể đo tốc độ (mất mạng hoặc bị chặn): {ex.Message}");
        }
    }

    public async Task<IReadOnlyList<WifiSpot>> ScanWindowsWifiAsync(string locationLabel = "", CancellationToken ct = default)
    {
        var spots = new List<WifiSpot>();
        if (!OperatingSystem.IsWindows()) return spots;
        try
        {
            using var proc = new Process
            {
                StartInfo = new ProcessStartInfo
                {
                    FileName = Path.Combine(Environment.SystemDirectory, "netsh.exe"),
                    Arguments = "wlan show networks mode=bssid",
                    RedirectStandardOutput = true,
                    UseShellExecute = false,
                    CreateNoWindow = true
                }
            };
            proc.Start();
            string text = await proc.StandardOutput.ReadToEndAsync(ct);
            await proc.WaitForExitAsync(ct);

            string currentSsid = "";
            WifiSpot? current = null;
            foreach (var rawLine in text.Split('\n'))
            {
                var line = rawLine.Trim();
                if (Regex.IsMatch(line, @"^SSID\s+\d+\s*:"))
                {
                    currentSsid = line[(line.IndexOf(':') + 1)..].Trim();
                }
                else if (Regex.IsMatch(line, @"^BSSID\s+\d+\s*:"))
                {
                    current = new WifiSpot
                    {
                        LocationLabel = locationLabel,
                        Ssid = string.IsNullOrEmpty(currentSsid) ? "(Mạng ẩn)" : currentSsid,
                        Bssid = line[(line.IndexOf(':') + 1)..].Trim().ToUpperInvariant()
                    };
                    spots.Add(current);
                }
                else if (current is not null && line.StartsWith("Signal", StringComparison.OrdinalIgnoreCase))
                {
                    var m = Regex.Match(line, @"(\d+)\s*%");
                    if (m.Success) current.SignalPercent = int.Parse(m.Groups[1].Value);
                }
                else if (current is not null && line.StartsWith("Channel", StringComparison.OrdinalIgnoreCase))
                {
                    current.Channel = line[(line.IndexOf(':') + 1)..].Trim();
                }
                else if (current is not null && line.StartsWith("Radio type", StringComparison.OrdinalIgnoreCase))
                {
                    current.RadioType = line[(line.IndexOf(':') + 1)..].Trim();
                }
            }
        }
        catch { }
        return spots;
    }

    public static string GetCommonServiceName(int port) => port switch
    {
        21 => "FTP",
        22 => "SSH",
        23 => "Telnet",
        53 => "DNS",
        80 => "HTTP",
        88 => "Foscam RTSP/Web",
        443 => "HTTPS",
        554 => "RTSP",
        1935 => "RTMP",
        2020 => "TP-Link ONVIF",
        5000 => "UPnP / Media",
        8000 => "Hikvision SDK",
        8080 => "HTTP Alt / ONVIF",
        8443 => "HTTPS Alt",
        8899 => "ONVIF Alt",
        34567 => "Xiongmai DVRIP",
        37777 => "Dahua SDK",
        _ => "TCP"
    };
}
