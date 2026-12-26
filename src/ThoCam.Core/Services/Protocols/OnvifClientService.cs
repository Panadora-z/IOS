using System.Collections.Concurrent;
using System.Security.Cryptography;
using System.Text;
using System.Xml.Linq;
using ThoCam.Core.Models;

namespace ThoCam.Core.Services.Protocols;

public sealed class OnvifClientService
{
    private readonly HttpClient _http;
    private readonly ConcurrentDictionary<string, int> _failedAttempts = new(StringComparer.OrdinalIgnoreCase);
    public int MaxAuthFailuresPerDevice { get; set; } = 3;

    public OnvifClientService(HttpClient? http = null)
    {
        _http = http ?? new HttpClient(new HttpClientHandler { AllowAutoRedirect = false })
        {
            Timeout = TimeSpan.FromSeconds(6),
            MaxResponseContentBufferSize = 1 * 1024 * 1024
        };
    }

    public int GetFailureCount(string deviceKey) => _failedAttempts.TryGetValue(deviceKey, out var n) ? n : 0;
    public void ResetAuthBudget(string deviceKey) => _failedAttempts.TryRemove(deviceKey, out _);

    public static string BuildWsSecurityHeader(string username, string password, byte[]? fixedNonce = null, DateTime? utcNow = null)
    {
        byte[] nonce = fixedNonce ?? RandomNumberGenerator.GetBytes(16);
        string created = (utcNow ?? DateTime.UtcNow).ToString("yyyy-MM-ddTHH:mm:ss.fffZ");
        byte[] createdBytes = Encoding.UTF8.GetBytes(created);
        byte[] passBytes = Encoding.UTF8.GetBytes(password ?? "");

        byte[] combined = new byte[nonce.Length + createdBytes.Length + passBytes.Length];
        Buffer.BlockCopy(nonce, 0, combined, 0, nonce.Length);
        Buffer.BlockCopy(createdBytes, 0, combined, nonce.Length, createdBytes.Length);
        Buffer.BlockCopy(passBytes, 0, combined, nonce.Length + createdBytes.Length, passBytes.Length);

        string digestB64 = Convert.ToBase64String(SHA1.HashData(combined));
        string nonceB64 = Convert.ToBase64String(nonce);

        return $"""
            <s:Header>
              <Security s:mustUnderstand="1" xmlns="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-secext-1.0.xsd">
                <UsernameToken>
                  <Username>{SecurityElementEscape(username)}</Username>
                  <Password Type="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-username-token-profile-1.0#PasswordDigest">{digestB64}</Password>
                  <Nonce EncodingType="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-soap-message-security-1.0#Base64Binary">{nonceB64}</Nonce>
                  <Created xmlns="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd">{created}</Created>
                </UsernameToken>
              </Security>
            </s:Header>
            """;
    }

    public static string BuildSoapEnvelope(string bodyXml, string? username = null, string? password = null)
    {
        string header = !string.IsNullOrEmpty(username)
            ? BuildWsSecurityHeader(username, password ?? "")
            : "<s:Header/>";
        return $"""<?xml version="1.0" encoding="UTF-8"?><s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:tds="http://www.onvif.org/ver10/device/wsdl" xmlns:trt="http://www.onvif.org/ver10/media/wsdl" xmlns:tptz="http://www.onvif.org/ver20/ptz/wsdl" xmlns:tt="http://www.onvif.org/ver10/schema">{header}<s:Body>{bodyXml}</s:Body></s:Envelope>""";
    }

    public async Task<DeviceInfoResponse> GetDeviceInformationAsync(
        string host, int port, string username, string password, CancellationToken ct = default)
    {
        if (!CameraHttpProtocolService.IsValidHostAndPort(host, port))
            return new DeviceInfoResponse(false, "ONVIF", "", "", "", "", "", false, false, "Địa chỉ IP/Host hoặc cổng ONVIF không hợp lệ.");

        string cleanHost = host.Trim();
        string deviceKey = $"{cleanHost}:{port}";
        if (GetFailureCount(deviceKey) >= MaxAuthFailuresPerDevice)
            return new DeviceInfoResponse(false, "ONVIF", "", "", "", "", "", false, true,
                $"Đã chạm giới hạn thử sai mật khẩu ONVIF ({MaxAuthFailuresPerDevice} lần) cho {deviceKey} nhằm tránh khóa tài khoản camera.");

        string url = $"http://{cleanHost}:{port}/onvif/device_service";
        string envelope = BuildSoapEnvelope("""<tds:GetDeviceInformation xmlns:tds="http://www.onvif.org/ver10/device/wsdl"/>""", username, password);

        try
        {
            using var content = new StringContent(envelope, Encoding.UTF8, "application/soap+xml");
            using var resp = await _http.PostAsync(url, content, ct);
            string body = await resp.Content.ReadAsStringAsync(ct);

            if ((int)resp.StatusCode is >= 300 and < 400)
                return new DeviceInfoResponse(false, "ONVIF", "", "", "", "", "", false, false,
                    $"Thiết bị phản hồi chuyển hướng HTTP {(int)resp.StatusCode} (ứng dụng đã chặn tự động chuyển hướng vì lý do bảo mật).");

            if ((int)resp.StatusCode == 401)
            {
                int fails = _failedAttempts.AddOrUpdate(deviceKey, 1, (_, prev) => prev + 1);
                return new DeviceInfoResponse(false, "ONVIF", "", "", "", "", "", false, fails >= MaxAuthFailuresPerDevice,
                    $"Sai tài khoản/mật khẩu ONVIF ({fails}/{MaxAuthFailuresPerDevice}).");
            }
            if (!resp.IsSuccessStatusCode)
                return new DeviceInfoResponse(false, "ONVIF", "", "", "", "", "", false, false, $"ONVIF lỗi HTTP {(int)resp.StatusCode}.");

            ResetAuthBudget(deviceKey);
            var doc = XDocument.Parse(body);
            string GetTag(string local) => doc.Descendants().FirstOrDefault(e => e.Name.LocalName.Equals(local, StringComparison.OrdinalIgnoreCase))?.Value.Trim() ?? "";

            string mfg = GetTag("Manufacturer");
            string model = GetTag("Model");
            string fw = GetTag("FirmwareVersion");
            string sn = GetTag("SerialNumber");

            return new DeviceInfoResponse(true, "ONVIF", mfg, model, fw, sn, "", false, false, "Đọc thông tin ONVIF thành công.");
        }
        catch (Exception ex)
        {
            return new DeviceInfoResponse(false, "ONVIF", "", "", "", "", "", false, false, $"Không thể kết nối ONVIF ({host}:{port}): {ex.Message}");
        }
    }

    public static string BuildSetNetworkInterfacesBody(string interfaceToken, string ipAddress, int prefixLength, bool dhcp) =>
        $"""<tds:SetNetworkInterfaces xmlns:tds="http://www.onvif.org/ver10/device/wsdl"><tds:InterfaceToken>{SecurityElementEscape(interfaceToken)}</tds:InterfaceToken><tds:NetworkInterface><tt:Enabled>true</tt:Enabled><tt:IPv4><tt:Enabled>true</tt:Enabled><tt:Manual><tt:Address>{SecurityElementEscape(ipAddress)}</tt:Address><tt:PrefixLength>{prefixLength}</tt:PrefixLength></tt:Manual><tt:DHCP>{dhcp.ToString().ToLowerInvariant()}</tt:DHCP></tt:IPv4></tds:NetworkInterface></tds:SetNetworkInterfaces>""";

    public static string BuildGetStreamUriBody(string profileToken, string protocol = "RTSP") =>
        $"""<trt:GetStreamUri xmlns:trt="http://www.onvif.org/ver10/media/wsdl"><trt:StreamSetup><tt:Stream>RTP-Unicast</tt:Stream><tt:Transport><tt:Protocol>{SecurityElementEscape(protocol)}</tt:Protocol></tt:Transport></trt:StreamSetup><trt:ProfileToken>{SecurityElementEscape(profileToken)}</trt:ProfileToken></trt:GetStreamUri>""";

    public static string BuildRebootBody() =>
        """<tds:SystemReboot xmlns:tds="http://www.onvif.org/ver10/device/wsdl"/>""";

    private static string SecurityElementEscape(string s) =>
        (s ?? "").Replace("&", "&amp;").Replace("<", "&lt;").Replace(">", "&gt;").Replace("\"", "&quot;").Replace("'", "&apos;");
}
