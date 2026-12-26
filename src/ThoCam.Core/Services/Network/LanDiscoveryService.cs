using System.Collections.Concurrent;
using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.RegularExpressions;
using ThoCam.Core.Models;
using ThoCam.Core.Services.Calculators;

namespace ThoCam.Core.Services.Network;

public sealed partial class LanDiscoveryService
{
    private readonly ArpAndOuiService _arpOui;
    private readonly VendorFingerprintService _fingerprinter;

    public LanDiscoveryService(ArpAndOuiService arpOui, VendorFingerprintService fingerprinter)
    {
        _arpOui = arpOui;
        _fingerprinter = fingerprinter;
    }

    public static IReadOnlyList<int> GetPortsForPreset(ScanPreset preset, IEnumerable<int>? extraPorts = null)
    {
        int[] basePorts = preset switch
        {
            ScanPreset.Cctv => [80, 443, 554, 8000, 8080, 37777, 34567, 2020, 8899],
            ScanPreset.Web => [80, 443, 8080, 8443, 8000],
            ScanPreset.NvrSdk => [8000, 37777, 34567, 37778, 554, 80, 2020],
            ScanPreset.Full => [21, 22, 23, 53, 80, 88, 443, 554, 1935, 2020, 5000, 7000, 8000, 8080, 8443, 8899, 9000, 34567, 37777],
            _ => [80, 554, 8000, 37777]
        };
        var extra = (extraPorts ?? []).Where(p => p is >= 1 and <= 65535).Take(16);
        return basePorts.Concat(extra).Distinct().OrderBy(p => p).ToList();
    }

    public async Task<IReadOnlyList<DiscoveredDevice>> ScanAsync(
        NicInfo? nic,
        ScanPreset preset,
        string? customIpOrCidr,
        DiscoverySettings settings,
        IProgress<string>? progress = null,
        CancellationToken ct = default)
    {
        var devices = new ConcurrentDictionary<string, DiscoveredDevice>(StringComparer.OrdinalIgnoreCase);
        var ports = GetPortsForPreset(preset, settings.ExtraPorts);
        int listenMs = Math.Clamp(settings.ListenTimeoutMs, 400, 8000);

        // 1. Multicast UDP Discovery (ONVIF WS-Discovery, Hikvision SADP, Uniview WS)
        var udpTasks = new List<Task>();
        if (settings.EnableOnvifWsDiscovery)
            udpTasks.Add(SendMulticastProbeAsync("239.255.255.250", 3702, BuildOnvifProbeXml(), "onvif", listenMs, devices, ct));
        if (settings.EnableHikSadp)
            udpTasks.Add(SendMulticastProbeAsync("239.255.255.250", 37020, BuildSadpProbeXml(), "sadp", listenMs, devices, ct));
        if (settings.EnableUniviewWs)
            udpTasks.Add(SendMulticastProbeAsync("239.255.255.250", 3702, BuildUniviewProbeXml(), "uniview", listenMs, devices, ct));

        progress?.Report("Đang gửi gói dò ONVIF / SADP / Uniview...");
        await Task.WhenAll(udpTasks);

        // 2. TCP Port Scan over target CIDR / custom range
        if (settings.EnableTcpPortScan)
        {
            string rangeExpr = !string.IsNullOrWhiteSpace(customIpOrCidr)
                ? customIpOrCidr
                : nic?.NetworkCidr ?? "";
            var targets = SubnetAndPinoutService.ExpandIpTargets(rangeExpr, maxHosts: 256);

            progress?.Report($"Đang quét TCP {targets.Count} địa chỉ ({ports.Count} cổng)...");
            using var sem = new SemaphoreSlim(64);
            var scanTasks = targets.Select(async ip =>
            {
                await sem.WaitAsync(ct);
                try
                {
                    await ScanHostPortsAsync(ip, ports, 350, devices, ct);
                }
                finally { sem.Release(); }
            });
            await Task.WhenAll(scanTasks);
        }

        // 3. Enrich with Windows ARP table + OUI + Vendor Fingerprinting
        progress?.Report("Đang đối chiếu bảng ARP, OUI và nhận diện hãng...");
        var arpTable = await _arpOui.ReadWindowsArpTableAsync(ct);

        foreach (var dev in devices.Values)
        {
            if (string.IsNullOrEmpty(dev.MacAddress) && arpTable.TryGetValue(dev.IpAddress, out var mac))
                dev.MacAddress = mac;
            if (!string.IsNullOrEmpty(dev.MacAddress))
                dev.OuiVendor = _arpOui.LookupOui(dev.MacAddress);

            _fingerprinter.ClassifyDevice(dev, nic?.IpAddress, nic?.Gateway);
        }

        return devices.Values
            .OrderBy(d => IPAddress.TryParse(d.IpAddress, out var a) ? SubnetAndPinoutService.ToUInt32(a) : uint.MaxValue)
            .ToList();
    }

    private static async Task ScanHostPortsAsync(
        string ip,
        IReadOnlyList<int> ports,
        int timeoutMs,
        ConcurrentDictionary<string, DiscoveredDevice> devices,
        CancellationToken ct)
    {
        var openPorts = new List<int>();
        double bestLatency = double.MaxValue;

        foreach (int port in ports)
        {
            ct.ThrowIfCancellationRequested();
            var sw = Stopwatch.StartNew();
            try
            {
                using var tcp = new TcpClient();
                using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                cts.CancelAfter(timeoutMs);
                await tcp.ConnectAsync(ip, port, cts.Token);
                sw.Stop();
                openPorts.Add(port);
                if (sw.Elapsed.TotalMilliseconds < bestLatency)
                    bestLatency = sw.Elapsed.TotalMilliseconds;
            }
            catch
            {
                // Port closed or filtered
            }
        }

        if (openPorts.Count > 0)
        {
            var dev = devices.GetOrAdd(ip, k => new DiscoveredDevice { IpAddress = k });
            lock (dev)
            {
                foreach (var p in openPorts)
                    if (!dev.OpenPorts.Contains(p)) dev.OpenPorts.Add(p);
                if (!dev.DiscoverySources.Contains("tcp")) dev.DiscoverySources.Add("tcp");
                if (bestLatency < double.MaxValue) dev.LatencyMs = Math.Round(bestLatency, 1);
            }
        }
    }

    private static async Task SendMulticastProbeAsync(
        string multicastIp,
        int port,
        string payload,
        string sourceTag,
        int listenMs,
        ConcurrentDictionary<string, DiscoveredDevice> devices,
        CancellationToken ct)
    {
        try
        {
            using var udp = new UdpClient(AddressFamily.InterNetwork);
            udp.Client.ReceiveTimeout = listenMs;
            udp.EnableBroadcast = true;
            var bytes = Encoding.UTF8.GetBytes(payload);
            var ep = new IPEndPoint(IPAddress.Parse(multicastIp), port);
            await udp.SendAsync(bytes, bytes.Length, ep);

            using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            cts.CancelAfter(listenMs);

            while (!cts.IsCancellationRequested)
            {
                UdpReceiveResult res;
                try { res = await udp.ReceiveAsync(cts.Token); }
                catch (OperationCanceledException) { break; }
                catch { break; }

                string remoteIp = res.RemoteEndPoint.Address.ToString();
                string xml = Encoding.UTF8.GetString(res.Buffer);
                var dev = devices.GetOrAdd(remoteIp, k => new DiscoveredDevice { IpAddress = k });
                lock (dev)
                {
                    if (!dev.DiscoverySources.Contains(sourceTag)) dev.DiscoverySources.Add(sourceTag);
                    if (string.IsNullOrEmpty(dev.HttpBanner))
                        dev.HttpBanner = xml.Length > 400 ? xml[..400] : xml;

                    var macMatch = XmlTagRegex("MAC").Match(xml);
                    if (macMatch.Success && string.IsNullOrEmpty(dev.MacAddress))
                        dev.MacAddress = macMatch.Groups[1].Value.Replace('-', ':').ToUpperInvariant();

                    var modelMatch = XmlTagRegex("DeviceDescription").Match(xml);
                    if (modelMatch.Success && string.IsNullOrEmpty(dev.Model))
                        dev.Model = modelMatch.Groups[1].Value.Trim();

                    var snMatch = XmlTagRegex("DeviceSN").Match(xml);
                    if (snMatch.Success && string.IsNullOrEmpty(dev.SerialNumber))
                        dev.SerialNumber = snMatch.Groups[1].Value.Trim();
                }
            }
        }
        catch
        {
            // Firewall or network unavailable; never crash discovery
        }
    }

    public static string BuildOnvifProbeXml() =>
        $"""<?xml version="1.0" encoding="UTF-8"?><e:Envelope xmlns:e="http://www.w3.org/2003/05/soap-envelope" xmlns:w="http://schemas.xmlsoap.org/ws/2004/08/addressing" xmlns:d="http://schemas.xmlsoap.org/ws/2005/04/discovery" xmlns:dn="http://www.onvif.org/ver10/network/wsdl"><e:Header><w:MessageID>uuid:{Guid.NewGuid()}</w:MessageID><w:To>urn:schemas-xmlsoap-org:ws:2005:04:discovery</w:To><w:Action>http://schemas.xmlsoap.org/ws/2005/04/discovery/Probe</w:Action></e:Header><e:Body><d:Probe><d:Types>dn:NetworkVideoTransmitter</d:Types></d:Probe></e:Body></e:Envelope>""";

    public static string BuildSadpProbeXml() =>
        $"""<?xml version="1.0" encoding="utf-8"?><Probe><Uuid>{Guid.NewGuid().ToString().ToUpperInvariant()}</Uuid><Types>inquiry</Types></Probe>""";

    public static string BuildUniviewProbeXml() =>
        $"""<?xml version="1.0" encoding="UTF-8"?><e:Envelope xmlns:e="http://www.w3.org/2003/05/soap-envelope" xmlns:w="http://schemas.xmlsoap.org/ws/2004/08/addressing" xmlns:d="http://schemas.xmlsoap.org/ws/2005/04/discovery" xmlns:dn="http://www.onvif.org/ver10/network/wsdl"><e:Header><w:MessageID>uuid:{Guid.NewGuid()}</w:MessageID><w:To>urn:schemas-xmlsoap-org:ws:2005:04:discovery</w:To><w:Action>http://schemas.xmlsoap.org/ws/2005/04/discovery/UniviewProbe</w:Action></e:Header><e:Body><d:UniviewProbe><d:Types>dn:NetworkVideoTransmitter</d:Types></d:UniviewProbe></e:Body></e:Envelope>""";

    private static Regex XmlTagRegex(string tag) =>
        new($@"<{tag}[^>]*>([^<]+)</{tag}>", RegexOptions.IgnoreCase);
}
