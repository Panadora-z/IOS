using System.Net;
using System.Net.Sockets;
using System.Text;
using ThoCam.Core.Models;
using ThoCam.Core.Services.Calculators;
using ThoCam.Core.Services.Network;
using ThoCam.Core.Services.Protocols;
using Xunit;

namespace ThoCam.Tests;

public sealed class NetworkAndProtocolTests
{
    [Fact]
    public void TC_A01_SubnetCalculator_ValidCidr()
    {
        var r = SubnetAndPinoutService.CalculateSubnet("192.168.1.14/24");
        Assert.True(r.IsValid);
        Assert.Equal("255.255.255.0", r.SubnetMask);
        Assert.Equal("0.0.0.255", r.WildcardMask);
        Assert.Equal("192.168.1.0", r.NetworkAddress);
        Assert.Equal("192.168.1.255", r.BroadcastAddress);
        Assert.Equal("192.168.1.1", r.FirstUsableHost);
        Assert.Equal("192.168.1.254", r.LastUsableHost);
        Assert.Equal(254, r.UsableHostCount);
    }

    [Theory]
    [InlineData("")]
    [InlineData("999.1.1.1/24")]
    [InlineData("192.168.1.1/33")]
    [InlineData("not-an-ip")]
    public void TC_A02_SubnetCalculator_InvalidInputs(string input)
    {
        var r = SubnetAndPinoutService.CalculateSubnet(input);
        Assert.False(r.IsValid);
        Assert.NotEmpty(r.Error);
    }

    [Fact]
    public void TC_A03_VendorFingerprinting_AndGatewayConflict()
    {
        var fp = new VendorFingerprintService();

        var hik = new DiscoveredDevice { IpAddress = "192.168.1.1", OuiVendor = "Hangzhou Hikvision Digital Technology", OpenPorts = [80, 554, 8000] };
        fp.ClassifyDevice(hik, localIp: "192.168.1.14", gatewayIp: "192.168.1.1");
        Assert.Equal("hikvision", hik.DetectedVendor);
        Assert.Equal("isapi", hik.IpRoute);
        Assert.True(hik.IsGatewayConflict);
        Assert.False(hik.IsLocalHostConflict);

        var xm = new DiscoveredDevice { IpAddress = "192.168.1.64", OpenPorts = [80, 34567] };
        fp.ClassifyDevice(xm, localIp: "192.168.1.14", gatewayIp: "192.168.1.1");
        Assert.Equal("xm", xm.ApiFamily);
        Assert.Equal("dvripXiongmai", xm.IpRoute);

        var tplink = new DiscoveredDevice { IpAddress = "192.168.1.65", OpenPorts = [2020, 554] };
        fp.ClassifyDevice(tplink);
        Assert.Equal("tplink", tplink.DetectedVendor);
        Assert.Equal("onvif", tplink.IpRoute);

        var seetong = new DiscoveredDevice { IpAddress = "192.168.1.66", DiscoverySources = ["seetong"] };
        fp.ClassifyDevice(seetong);
        Assert.Equal("seetongUdp", seetong.IpRoute);
    }

    [Fact]
    public void TC_A04_IpValidation_AndBatchPlanner()
    {
        var netAddr = IpValidationService.ValidateSingle("192.168.1.64", "192.168.1.0", "255.255.255.0", "192.168.1.1", "8.8.8.8", false, "isapi");
        Assert.False(netAddr.IsValid);

        var badGw = IpValidationService.ValidateSingle("192.168.1.64", "192.168.2.50", "255.255.255.0", "192.168.1.1", "8.8.8.8", false, "isapi");
        Assert.False(badGw.IsValid);

        var xmDhcp = IpValidationService.ValidateSingle("192.168.1.64", "", "", "", "", true, "dvripXiongmai");
        Assert.False(xmDhcp.IsValid);

        var cross = IpValidationService.ValidateSingle("192.168.1.64", "192.168.2.50", "255.255.255.0", "192.168.2.1", "8.8.8.8", false, "isapi", localHostIp: "192.168.1.14");
        Assert.True(cross.IsValid);
        Assert.True(cross.CrossSubnetWarning);

        var devs = Enumerable.Range(1, 5).Select(i => new DiscoveredDevice { IpAddress = $"192.168.1.{10 + i}", IpRoute = "isapi" }).ToList();
        var plan = IpValidationService.BuildBatchPlan(devs, "192.168.1.100", "255.255.255.0", "192.168.1.1", localHostIp: "192.168.1.101");
        Assert.Equal(5, plan.Count);
        Assert.All(plan, p => Assert.True(p.IsValid));
        Assert.DoesNotContain(plan, p => p.TargetIp == "192.168.1.101");
        Assert.Equal(5, plan.Select(p => p.TargetIp).Distinct().Count());
    }

    [Fact]
    public async Task TC_A05_BasicAuthBlockedByDefault_AndAuthBudgetStopsRetries()
    {
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        int port = ((IPEndPoint)listener.LocalEndpoint).Port;

        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        _ = Task.Run(async () =>
        {
            while (!cts.IsCancellationRequested)
            {
                try
                {
                    using var client = await listener.AcceptTcpClientAsync(cts.Token);
                    await using var ns = client.GetStream();
                    var buf = new byte[2048];
                    _ = await ns.ReadAsync(buf, cts.Token);
                    const string resp = "HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Basic realm=\"Camera\"\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                    await ns.WriteAsync(Encoding.ASCII.GetBytes(resp), cts.Token);
                }
                catch { break; }
            }
        });

        var svc = new CameraHttpProtocolService { MaxAuthFailuresPerDevice = 2 };

        // 1. Must block Basic auth by default
        var blocked = await svc.ReadHikvisionIsapiDeviceInfoAsync("127.0.0.1", port, "admin", "wrong");
        Assert.False(blocked.Success);
        Assert.True(blocked.RequiresBasicAuthOptIn);

        // 2. With opt-in, hitting wrong password twice triggers AuthBudgetExceeded
        var optIn = new BasicAuthPolicy(true);
        var fail1 = await svc.ReadHikvisionIsapiDeviceInfoAsync("127.0.0.1", port, "admin", "wrong", optIn);
        Assert.False(fail1.Success);
        Assert.False(fail1.AuthBudgetExceeded);

        var fail2 = await svc.ReadHikvisionIsapiDeviceInfoAsync("127.0.0.1", port, "admin", "wrong", optIn);
        Assert.False(fail2.Success);
        Assert.True(fail2.AuthBudgetExceeded);
    }

    [Fact]
    public async Task TC_A06_OnvifAndIsapiDigest_LoopbackIntegration()
    {
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        int port = ((IPEndPoint)listener.LocalEndpoint).Port;

        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        _ = Task.Run(async () =>
        {
            while (!cts.IsCancellationRequested)
            {
                try
                {
                    using var client = await listener.AcceptTcpClientAsync(cts.Token);
                    await using var ns = client.GetStream();
                    var buf = new byte[4096];
                    int n = await ns.ReadAsync(buf, cts.Token);
                    string req = Encoding.UTF8.GetString(buf, 0, n);

                    string body;
                    string statusLine = "HTTP/1.1 200 OK\r\n";
                    string extraHeader = "";

                    if (req.Contains("/onvif/device_service"))
                    {
                        Assert.Contains("PasswordDigest", req);
                        body = """<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope"><s:Body><tds:GetDeviceInformationResponse xmlns:tds="http://www.onvif.org/ver10/device/wsdl"><tds:Manufacturer>TestCam</tds:Manufacturer><tds:Model>IPC-2026</tds:Model><tds:FirmwareVersion>V5.8.0</tds:FirmwareVersion><tds:SerialNumber>SN12345</tds:SerialNumber></tds:GetDeviceInformationResponse></s:Body></s:Envelope>""";
                    }
                    else if (req.Contains("/ISAPI/System/deviceInfo") && !req.Contains("Authorization: Digest"))
                    {
                        statusLine = "HTTP/1.1 401 Unauthorized\r\n";
                        extraHeader = "WWW-Authenticate: Digest realm=\"DS-CAM\", nonce=\"abc123\", qop=\"auth\"\r\n";
                        body = "";
                    }
                    else
                    {
                        body = """<DeviceInfo><model>DS-2CD1021G0-I</model><serialNumber>HK999</serialNumber><firmwareVersion>V5.7.1</firmwareVersion></DeviceInfo>""";
                    }

                    byte[] bodyBytes = Encoding.UTF8.GetBytes(body);
                    string raw = $"{statusLine}{extraHeader}Content-Length: {bodyBytes.Length}\r\nConnection: close\r\n\r\n{body}";
                    await ns.WriteAsync(Encoding.UTF8.GetBytes(raw), cts.Token);
                }
                catch { break; }
            }
        });

        var onvif = new OnvifClientService();
        var oRes = await onvif.GetDeviceInformationAsync("127.0.0.1", port, "admin", "P@ss123");
        Assert.True(oRes.Success);
        Assert.Equal("TestCam", oRes.Manufacturer);
        Assert.Equal("IPC-2026", oRes.Model);

        var httpSvc = new CameraHttpProtocolService();
        var hRes = await httpSvc.ReadHikvisionIsapiDeviceInfoAsync("127.0.0.1", port, "admin", "P@ss123");
        Assert.True(hRes.Success);
        Assert.Equal("DS-2CD1021G0-I", hRes.Model);
        Assert.Equal("HK999", hRes.SerialNumber);
    }

    [Fact]
    public async Task TC_A07_RtspTemplates_AndLoopbackStreamCheck()
    {
        Assert.Equal(17, RtspService.Templates.Count);
        Assert.Equal("rtsp://admin:1234@192.168.1.10:554/h264Preview_01_main",
            RtspService.BuildRtspUrl("reolink", "192.168.1.10", 554, "admin", "1234", 1, true));
        Assert.Contains("user=admin&password=***",
            RtspService.BuildRtspUrl("xiongmai", "192.168.1.10", 554, "admin", "secret", 1, true, redactPassword: true));

        // Loopback RTSP mock server
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        int port = ((IPEndPoint)listener.LocalEndpoint).Port;

        _ = Task.Run(async () =>
        {
            using var client = await listener.AcceptTcpClientAsync();
            await using var ns = client.GetStream();
            var buf = new byte[2048];
            _ = await ns.ReadAsync(buf);
            await ns.WriteAsync(Encoding.ASCII.GetBytes("RTSP/1.0 200 OK\r\nCSeq: 1\r\nPublic: OPTIONS, DESCRIBE, SETUP, PLAY\r\n\r\n"));
            _ = await ns.ReadAsync(buf);
            await ns.WriteAsync(Encoding.ASCII.GetBytes("RTSP/1.0 200 OK\r\nCSeq: 2\r\nContent-Type: application/sdp\r\n\r\nv=0\r\nm=video 0 RTP/AVP 96\r\na=rtpmap:96 H265/90000\r\n"));
        });

        var check = await RtspService.CheckStreamAsync($"rtsp://admin:secret@127.0.0.1:{port}/Streaming/Channels/101");
        Assert.True(check.Passed);
        Assert.Equal("H.265", check.DetectedCodec);
        Assert.DoesNotContain("secret", check.RtspUrlRedacted);
    }

    [Fact]
    public async Task TC_A08_A09_TcpPing_PortCheck_Cgnat_AndOfflineTimeout()
    {
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        int openPort = ((IPEndPoint)listener.LocalEndpoint).Port;
        _ = Task.Run(async () =>
        {
            for (int i = 0; i < 6; i++)
            {
                try { using var c = await listener.AcceptTcpClientAsync(); } catch { break; }
            }
        });

        var diag = new NetworkDiagnosticService();
        var pingOk = await diag.TcpPingAsync("127.0.0.1", openPort, count: 3, timeoutMs: 500);
        Assert.Equal(3, pingOk.Received);
        Assert.Equal(0, pingOk.LossPercent);

        var ports = NetworkDiagnosticService.ParsePortExpression($"{openPort}, 8000-8002, 99999");
        Assert.Equal(new[] { openPort, 8000, 8001, 8002 }.OrderBy(x => x).ToList(), ports);

        var check = await diag.CheckPortsAsync("127.0.0.1", [openPort], timeoutMs: 500);
        Assert.Single(check);
        Assert.True(check[0].IsOpen);

        var cgnatYes = NetworkDiagnosticService.EvaluateCgnat("14.161.1.10", "100.64.22.5", []);
        Assert.True(cgnatYes.HasCgnatEvidence);

        var cgnatNo = NetworkDiagnosticService.EvaluateCgnat("14.161.1.10", "14.161.1.10", []);
        Assert.False(cgnatNo.HasCgnatEvidence);

        // Closed/unreachable port returns clean loss without crashing
        var pingFail = await diag.TcpPingAsync("127.0.0.1", 1, count: 1, timeoutMs: 200);
        Assert.Equal(100, pingFail.LossPercent);
    }
}
