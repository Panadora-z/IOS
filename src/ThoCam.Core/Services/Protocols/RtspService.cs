using System.Diagnostics;
using System.Net.Sockets;
using System.Text;
using System.Text.RegularExpressions;
using ThoCam.Core.Models;

namespace ThoCam.Core.Services.Protocols;

public static class RtspService
{
    public static readonly IReadOnlyList<RtspTemplateDef> Templates =
    [
        new("hikvision", "hik-streaming-channels", 554, "userinfo", "rtsp://{host}:{port}/Streaming/Channels/{channel}0{stream}", "1", "2", 0, "documented"),
        new("dahua", "dahua-realmonitor", 554, "userinfo", "rtsp://{host}:{port}/cam/realmonitor?channel={channel}&subtype={stream}", "0", "1", 0, "community"),
        new("kbvision", "kbvision-realmonitor", 554, "userinfo", "rtsp://{host}:{port}/cam/realmonitor?channel={channel}&subtype={stream}", "0", "1", 0, "community"),
        new("imou", "imou-realmonitor", 554, "userinfo", "rtsp://{host}:{port}/cam/realmonitor?channel={channel}&subtype={stream}", "0", "1", 0, "community"),
        new("amcrest", "amcrest-realmonitor", 554, "userinfo", "rtsp://{host}:{port}/cam/realmonitor?channel={channel}&subtype={stream}", "0", "1", 0, "documented"),
        new("ezviz", "ezviz-av-stream", 554, "userinfo", "rtsp://{host}:{port}/H264/ch{channel}/{stream}/av_stream", "main", "sub", 0, "community"),
        new("uniview", "uniview-unicast", 554, "userinfo", "rtsp://{host}:{port}/unicast/c{channel}/s{stream}/live", "0", "1", 0, "unverified"),
        new("tplink", "tapo-stream", 554, "userinfo", "rtsp://{host}:{port}/stream{stream}", "1", "2", 0, "documented"),
        new("axis", "axis-media-amp", 554, "userinfo", "rtsp://{host}:{port}/axis-media/media.amp", "", "", 0, "unverified"),
        new("hanwha", "hanwha-profile", 554, "userinfo", "rtsp://{host}:{port}/profile{stream}/media.smp", "2", "1", 0, "documented"),
        new("reolink", "reolink-preview", 554, "userinfo", "rtsp://{host}:{port}/h264Preview_{channel}_{stream}", "main", "sub", 2, "documented"),
        new("xiongmai", "xm-user-password-path", 554, "pathCredentials", "rtsp://{host}:{port}/user={user}&password={pass}&channel={channel}&stream={stream}.sdp?real_stream", "0", "1", 0, "unverified"),
        new("foscam", "foscam-video-554", 554, "userinfo", "rtsp://{host}:{port}/{stream}", "videoMain", "videoSub", 0, "documented"),
        new("vivotek", "vivotek-live-sdp", 554, "userinfo", "rtsp://{host}:{port}/{stream}", "live.sdp", "live2.sdp", 0, "unverified"),
        new("bosch", "bosch-inst", 554, "userinfo", "rtsp://{host}:{port}/?inst={stream}", "1", "2", 0, "documented"),
        new("panasonic", "panasonic-mediainput", 554, "userinfo", "rtsp://{host}:{port}/MediaInput/h264", "", "", 0, "unverified"),
        new("generic", "generic-live", 554, "userinfo", "rtsp://{host}:{port}/live", "", "", 0, "unverified")
    ];

    public static string BuildRtspUrl(
        string familyId,
        string host,
        int? port = null,
        string username = "admin",
        string password = "",
        int channel = 1,
        bool mainStream = true,
        bool redactPassword = false)
    {
        var def = Templates.FirstOrDefault(t => t.FamilyId.Equals(familyId, StringComparison.OrdinalIgnoreCase))
                  ?? Templates[^1];
        int actualPort = port is > 0 and <= 65535 ? port.Value : def.DefaultPort;
        string chanText = def.ChannelPad > 0 ? channel.ToString($"D{def.ChannelPad}") : channel.ToString();
        string streamToken = mainStream ? def.MainStreamToken : def.SubStreamToken;
        string safePass = redactPassword && !string.IsNullOrEmpty(password) ? "***" : Uri.EscapeDataString(password ?? "");
        string safeUser = Uri.EscapeDataString(username ?? "");

        string raw = def.Template
            .Replace("{host}", host.Trim())
            .Replace("{port}", actualPort.ToString())
            .Replace("{channel}", chanText)
            .Replace("{stream}", streamToken);

        if (def.AuthMode == "pathCredentials")
        {
            return raw.Replace("{user}", safeUser).Replace("{pass}", safePass);
        }

        if (!string.IsNullOrEmpty(username))
        {
            string cred = string.IsNullOrEmpty(password) ? safeUser : $"{safeUser}:{safePass}";
            return raw.Replace("rtsp://", $"rtsp://{cred}@");
        }
        return raw;
    }

    public static string RedactRtspUrl(string url)
    {
        if (string.IsNullOrWhiteSpace(url)) return "";
        string step1 = Regex.Replace(url, @"((?:rtsps?)://[^:/@\s]+:)([^\s/]+)(@[^/\s]+)", "$1***$3", RegexOptions.IgnoreCase);
        return Regex.Replace(step1, @"(password=)([^&\s]+)", "$1***", RegexOptions.IgnoreCase);
    }

    /// <summary>
    /// Kiểm tra thực tế luồng RTSP qua TCP (OPTIONS + DESCRIBE) và phân tích codec từ SDP.
    /// Không retry sau lỗi 401 để bảo vệ tài khoản camera.
    /// </summary>
    public static async Task<StreamCheckRecord> CheckStreamAsync(string rtspUrl, int timeoutMs = 3000, CancellationToken ct = default)
    {
        string redacted = RedactRtspUrl(rtspUrl);
        if (!Uri.TryCreate(rtspUrl, UriKind.Absolute, out var uri) || !uri.Scheme.Equals("rtsp", StringComparison.OrdinalIgnoreCase))
            return new StreamCheckRecord { RtspUrlRedacted = redacted, Message = "URL RTSP không hợp lệ." };

        string host = uri.Host;
        int port = uri.Port > 0 ? uri.Port : 554;
        var sw = Stopwatch.StartNew();

        try
        {
            using var tcp = new TcpClient();
            using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            cts.CancelAfter(timeoutMs);
            await tcp.ConnectAsync(host, port, cts.Token);
            sw.Stop();
            double latency = Math.Round(sw.Elapsed.TotalMilliseconds, 1);

            await using var stream = tcp.GetStream();
            string cleanUri = $"rtsp://{host}:{port}{uri.PathAndQuery}";

            // 1. OPTIONS
            string optReq = $"OPTIONS {cleanUri} RTSP/1.0\r\nCSeq: 1\r\nUser-Agent: Panadora/1.0\r\n\r\n";
            await stream.WriteAsync(Encoding.ASCII.GetBytes(optReq), cts.Token);
            string optResp = await ReadRtspResponseAsync(stream, cts.Token);
            bool optionsOk = optResp.Contains("200 OK", StringComparison.OrdinalIgnoreCase);

            // 2. DESCRIBE (no auth first; inspect 200 SDP or 401 auth required)
            string descReq = $"DESCRIBE {cleanUri} RTSP/1.0\r\nCSeq: 2\r\nAccept: application/sdp\r\nUser-Agent: Panadora/1.0\r\n\r\n";
            await stream.WriteAsync(Encoding.ASCII.GetBytes(descReq), cts.Token);
            string descResp = await ReadRtspResponseAsync(stream, cts.Token);

            bool authFailed = descResp.Contains("401 Unauthorized", StringComparison.OrdinalIgnoreCase) && !string.IsNullOrEmpty(uri.UserInfo);
            bool describeOk = descResp.Contains("200 OK", StringComparison.OrdinalIgnoreCase);

            string codec = "";
            if (descResp.Contains("H265", StringComparison.OrdinalIgnoreCase) || descResp.Contains("HEVC", StringComparison.OrdinalIgnoreCase))
                codec = "H.265";
            else if (descResp.Contains("H264", StringComparison.OrdinalIgnoreCase))
                codec = "H.264";
            else if (descResp.Contains("JPEG", StringComparison.OrdinalIgnoreCase))
                codec = "MJPEG";

            string msg = describeOk
                ? $"RTSP TCP hoạt động tốt ({latency} ms){(string.IsNullOrEmpty(codec) ? "" : $", Codec {codec}")}."
                : authFailed
                    ? "Camera yêu cầu xác thực / sai tài khoản RTSP (đã dừng không thử lại)."
                    : optionsOk
                        ? $"Cổng RTSP phản hồi OPTIONS ({latency} ms); DESCRIBE yêu cầu xác thực hoặc đường dẫn khác."
                        : "Cổng TCP mở nhưng phản hồi RTSP không hợp lệ.";

            return new StreamCheckRecord
            {
                DeviceIp = host,
                RtspUrlRedacted = redacted,
                TcpReachable = true,
                RtspOptionsOk = optionsOk,
                RtspDescribeOk = describeOk,
                AuthFailed = authFailed,
                DetectedCodec = codec,
                LatencyMs = latency,
                Message = msg
            };
        }
        catch (Exception ex)
        {
            return new StreamCheckRecord
            {
                DeviceIp = host,
                RtspUrlRedacted = redacted,
                TcpReachable = false,
                Message = $"Không kết nối được RTSP ({host}:{port}): {ex.Message}"
            };
        }
    }

    private static async Task<string> ReadRtspResponseAsync(NetworkStream stream, CancellationToken ct)
    {
        var buf = new byte[4096];
        var sb = new StringBuilder();
        using var readCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        readCts.CancelAfter(1200);
        try
        {
            int n = await stream.ReadAsync(buf, readCts.Token);
            if (n > 0) sb.Append(Encoding.UTF8.GetString(buf, 0, n));
        }
        catch { }
        return sb.ToString();
    }
}
