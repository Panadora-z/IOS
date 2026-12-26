using System.Collections.Concurrent;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Xml.Linq;
using ThoCam.Core.Models;

namespace ThoCam.Core.Services.Protocols;

public sealed partial class CameraHttpProtocolService
{
    private readonly HttpClient _http;
    private readonly ConcurrentDictionary<string, int> _failedAttempts = new(StringComparer.OrdinalIgnoreCase);
    public int MaxAuthFailuresPerDevice { get; set; } = 3;

    public CameraHttpProtocolService(HttpClient? http = null)
    {
        _http = http ?? new HttpClient(new HttpClientHandler { AllowAutoRedirect = false })
        {
            Timeout = TimeSpan.FromSeconds(6),
            MaxResponseContentBufferSize = 1 * 1024 * 1024
        };
    }

    public static bool IsValidHostAndPort(string? host, int port)
    {
        if (port is < 1 or > 65535 || string.IsNullOrWhiteSpace(host)) return false;
        string trimmed = host.Trim();
        if (IPAddress.TryParse(trimmed, out _)) return true;
        return Uri.CheckHostName(trimmed) == UriHostNameType.Dns &&
               !trimmed.Any(c => char.IsWhiteSpace(c) || c is '/' or '\\' or '?' or '#' or '@' or ':');
    }

    public int GetFailureCount(string deviceKey) => _failedAttempts.TryGetValue(deviceKey, out var n) ? n : 0;
    public void ResetAuthBudget(string deviceKey) => _failedAttempts.TryRemove(deviceKey, out _);

    public async Task<DeviceInfoResponse> ReadHikvisionIsapiDeviceInfoAsync(
        string host, int port, string username, string password,
        BasicAuthPolicy? basicPolicy = null, CancellationToken ct = default)
    {
        if (!IsValidHostAndPort(host, port))
            return new DeviceInfoResponse(false, "ISAPI", "", "", "", "", "", false, false, "Địa chỉ IP/Host hoặc cổng không hợp lệ.");

        string url = $"http://{host.Trim()}:{port}/ISAPI/System/deviceInfo";
        var (ok, status, body, needsBasic, budgetHit, err) = await SendAuthenticatedAsync(
            HttpMethod.Get, url, null, username, password, basicPolicy, $"{host}:{port}", ct);

        if (budgetHit) return new DeviceInfoResponse(false, "ISAPI", "", "", "", "", "", false, true, err);
        if (needsBasic) return new DeviceInfoResponse(false, "ISAPI", "", "", "", "", "", true, false, err);
        if (!ok) return new DeviceInfoResponse(false, "ISAPI", "", "", "", "", "", false, false, err);

        try
        {
            var doc = XDocument.Parse(body);
            string Tag(string n) => doc.Descendants().FirstOrDefault(e => e.Name.LocalName.Equals(n, StringComparison.OrdinalIgnoreCase))?.Value.Trim() ?? "";
            return new DeviceInfoResponse(true, "ISAPI", "Hikvision", Tag("model"), Tag("firmwareVersion"), Tag("serialNumber"), "", false, false, "Đọc ISAPI thành công.");
        }
        catch (Exception ex)
        {
            return new DeviceInfoResponse(false, "ISAPI", "", "", "", "", "", false, false, $"Phản hồi ISAPI không phải XML hợp lệ: {ex.Message}");
        }
    }

    public async Task<DeviceInfoResponse> ReadDahuaSystemInfoAsync(
        string host, int port, string username, string password,
        BasicAuthPolicy? basicPolicy = null, CancellationToken ct = default)
    {
        if (!IsValidHostAndPort(host, port))
            return new DeviceInfoResponse(false, "Dahua CGI", "", "", "", "", "", false, false, "Địa chỉ IP/Host hoặc cổng không hợp lệ.");

        string url = $"http://{host.Trim()}:{port}/cgi-bin/magicBox.cgi?action=getSystemInfo";
        var (ok, _, body, needsBasic, budgetHit, err) = await SendAuthenticatedAsync(
            HttpMethod.Get, url, null, username, password, basicPolicy, $"{host}:{port}", ct);

        if (budgetHit) return new DeviceInfoResponse(false, "Dahua CGI", "", "", "", "", "", false, true, err);
        if (needsBasic) return new DeviceInfoResponse(false, "Dahua CGI", "", "", "", "", "", true, false, err);
        if (!ok) return new DeviceInfoResponse(false, "Dahua CGI", "", "", "", "", "", false, false, err);

        var kv = ParseKeyValueBody(body);
        return new DeviceInfoResponse(
            true,
            "Dahua CGI",
            "Dahua",
            kv.GetValueOrDefault("deviceType", ""),
            kv.GetValueOrDefault("softwareVersion", ""),
            kv.GetValueOrDefault("serialNumber", ""),
            "",
            false,
            false,
            "Đọc Dahua CGI thành công."
        );
    }

    public async Task<(bool Ok, HttpStatusCode Status, string Body, bool RequiresBasicOptIn, bool AuthBudgetExceeded, string Error)>
        SendAuthenticatedAsync(
            HttpMethod method,
            string url,
            string? bodyPayload,
            string username,
            string password,
            BasicAuthPolicy? basicPolicy,
            string deviceKey,
            CancellationToken ct = default)
    {
        if (GetFailureCount(deviceKey) >= MaxAuthFailuresPerDevice)
            return (false, HttpStatusCode.Unauthorized, "", false, true,
                $"Đã chạm giới hạn thử sai mật khẩu ({MaxAuthFailuresPerDevice} lần) cho {deviceKey} nhằm tránh khóa tài khoản camera.");

        try
        {
            // Step 1: Unauthenticated probe to obtain WWW-Authenticate challenge
            using var probeReq = new HttpRequestMessage(method, url);
            if (bodyPayload is not null) probeReq.Content = new StringContent(bodyPayload, Encoding.UTF8, "application/xml");
            using var probeResp = await _http.SendAsync(probeReq, ct);

            if (probeResp.IsSuccessStatusCode)
            {
                ResetAuthBudget(deviceKey);
                return (true, probeResp.StatusCode, await probeResp.Content.ReadAsStringAsync(ct), false, false, "");
            }

            if (probeResp.StatusCode != HttpStatusCode.Unauthorized)
                return (false, probeResp.StatusCode, "", false, false, $"Thiết bị trả HTTP {(int)probeResp.StatusCode}.");

            var challenges = probeResp.Headers.WwwAuthenticate.Select(h => h.ToString().Trim()).ToList();
            string? digestHeader = challenges.FirstOrDefault(c => c.StartsWith("Digest", StringComparison.OrdinalIgnoreCase));
            bool hasBasicOnly = digestHeader is null && challenges.Any(c => c.StartsWith("Basic", StringComparison.OrdinalIgnoreCase));

            string authValue;
            if (digestHeader is not null)
            {
                var uri = new Uri(url);
                authValue = BuildDigestAuthHeader(method.Method, uri.PathAndQuery, username, password, digestHeader);
            }
            else if (hasBasicOnly)
            {
                if (basicPolicy?.AllowCleartextBasicForThisDevice != true)
                {
                    return (false, HttpStatusCode.Unauthorized, "", true, false,
                        "Thiết bị chỉ hỗ trợ đăng nhập HTTP Basic (mật khẩu truyền dạng rõ trên mạng LAN). Ứng dụng đã chặn gửi mặc định; chỉ bật cho thiết bị này nếu bạn tin cậy mạng hiện tại.");
                }
                authValue = "Basic " + Convert.ToBase64String(Encoding.UTF8.GetBytes($"{username}:{password}"));
            }
            else
            {
                return (false, HttpStatusCode.Unauthorized, "", false, false,
                    "Thiết bị trả HTTP 401 nhưng không cung cấp challenge xác thực Digest/Basic hợp lệ. Ứng dụng từ chối gửi mật khẩu.");
            }

            using var authedReq = new HttpRequestMessage(method, url);
            authedReq.Headers.TryAddWithoutValidation("Authorization", authValue);
            if (bodyPayload is not null) authedReq.Content = new StringContent(bodyPayload, Encoding.UTF8, "application/xml");
            using var authedResp = await _http.SendAsync(authedReq, ct);
            string respBody = await authedResp.Content.ReadAsStringAsync(ct);

            if (authedResp.IsSuccessStatusCode)
            {
                ResetAuthBudget(deviceKey);
                return (true, authedResp.StatusCode, respBody, false, false, "");
            }

            if (authedResp.StatusCode == HttpStatusCode.Unauthorized)
            {
                int fails = _failedAttempts.AddOrUpdate(deviceKey, 1, (_, prev) => prev + 1);
                return (false, HttpStatusCode.Unauthorized, respBody, false, fails >= MaxAuthFailuresPerDevice,
                    $"Sai tài khoản hoặc mật khẩu ({fails}/{MaxAuthFailuresPerDevice}).");
            }

            return (false, authedResp.StatusCode, respBody, false, false, $"Thiết bị trả HTTP {(int)authedResp.StatusCode}.");
        }
        catch (Exception ex)
        {
            return (false, 0, "", false, false, $"Lỗi kết nối HTTP: {ex.Message}");
        }
    }

    public static string BuildDigestAuthHeader(string method, string uriPath, string username, string password, string wwwAuthenticate)
    {
        string realm = ExtractChallengeParam(wwwAuthenticate, "realm");
        string nonce = ExtractChallengeParam(wwwAuthenticate, "nonce");
        string qop = ExtractChallengeParam(wwwAuthenticate, "qop");
        string opaque = ExtractChallengeParam(wwwAuthenticate, "opaque");

        string ha1 = Md5Hex($"{username}:{realm}:{password}");
        string ha2 = Md5Hex($"{method}:{uriPath}");
        string nc = "00000001";
        string cnonce = Convert.ToHexString(RandomNumberGenerator.GetBytes(8)).ToLowerInvariant();

        string response = !string.IsNullOrEmpty(qop) && qop.Split(',').Any(x => x.Trim().Equals("auth", StringComparison.OrdinalIgnoreCase))
            ? Md5Hex($"{ha1}:{nonce}:{nc}:{cnonce}:auth:{ha2}")
            : Md5Hex($"{ha1}:{nonce}:{ha2}");

        var sb = new StringBuilder();
        sb.Append($"Digest username=\"{username}\", realm=\"{realm}\", nonce=\"{nonce}\", uri=\"{uriPath}\", response=\"{response}\"");
        if (!string.IsNullOrEmpty(qop)) sb.Append($", qop=auth, nc={nc}, cnonce=\"{cnonce}\"");
        if (!string.IsNullOrEmpty(opaque)) sb.Append($", opaque=\"{opaque}\"");
        return sb.ToString();
    }

    private static string ExtractChallengeParam(string header, string key)
    {
        var m = Regex.Match(header, $@"\b{Regex.Escape(key)}=(?:\""([^\""]*)\""|([^,\s]+))", RegexOptions.IgnoreCase);
        return m.Success ? (m.Groups[1].Success ? m.Groups[1].Value : m.Groups[2].Value) : "";
    }

    private static string Md5Hex(string input) =>
        Convert.ToHexString(MD5.HashData(Encoding.UTF8.GetBytes(input))).ToLowerInvariant();

    private static Dictionary<string, string> ParseKeyValueBody(string body)
    {
        var dict = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (var raw in body.Split('\n', StringSplitOptions.RemoveEmptyEntries))
        {
            var idx = raw.IndexOf('=');
            if (idx > 0) dict[raw[..idx].Trim()] = raw[(idx + 1)..].Trim();
        }
        return dict;
    }
}
