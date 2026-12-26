namespace ThoCam.Core.Models;

public enum ScanPreset
{
    Cctv,
    Web,
    NvrSdk,
    Full
}

public sealed record NicInfo(
    string Id,
    string Name,
    string Description,
    string InterfaceType,
    string IpAddress,
    string SubnetMask,
    int PrefixLength,
    string NetworkCidr,
    string Gateway,
    int UsableHosts,
    string MacAddress,
    bool IsUp
)
{
    public override string ToString() => $"{Name} ({IpAddress})";
}

public sealed class DiscoveredDevice
{
    public string IpAddress { get; set; } = "";
    public string MacAddress { get; set; } = "";
    public string OuiVendor { get; set; } = "";
    public string DetectedVendor { get; set; } = "unknown";
    public string DisplayVendorOverride { get; set; } = "";
    public string ApiFamily { get; set; } = "unknown";
    public string IpRoute { get; set; } = "isapiThenDahua";
    public string Model { get; set; } = "";
    public string SerialNumber { get; set; } = "";
    public string FirmwareVersion { get; set; } = "";
    public string HttpBanner { get; set; } = "";
    public List<int> OpenPorts { get; set; } = [];
    public List<string> DiscoverySources { get; set; } = [];
    public bool IsGatewayConflict { get; set; }
    public bool IsLocalHostConflict { get; set; }
    public double LatencyMs { get; set; }
    public DateTime DiscoveredAt { get; set; } = DateTime.UtcNow;

    public string EffectiveVendor => string.IsNullOrWhiteSpace(DisplayVendorOverride) ? DetectedVendor : DisplayVendorOverride;
    public string OpenPortsSummary => string.Join(", ", OpenPorts.OrderBy(p => p));
    public string SourcesSummary => string.Join(", ", DiscoverySources);
}

public sealed record PingSample(int Sequence, bool Success, double LatencyMs, string? Error = null);

public sealed record PingReport(
    string Host,
    int Port,
    int Sent,
    int Received,
    double LossPercent,
    double MinMs,
    double AvgMs,
    double MaxMs,
    double JitterMs,
    IReadOnlyList<PingSample> Samples,
    string DiagnosticHint
);

public sealed record PortCheckResult(int Port, string ServiceName, bool IsOpen, double LatencyMs);

public sealed record TraceHop(int Ttl, string Address, double LatencyMs, string Status, bool IsCgnatRange);

public sealed record CgnatAssessment(
    string PublicIp,
    string RouterWanIp,
    bool HasCgnatEvidence,
    string Confidence,
    string Explanation,
    IReadOnlyList<TraceHop> Hops
);

public sealed record SpeedTestResult(
    string ServerName,
    double PingMs,
    double DownloadMbps,
    double UploadMbps,
    bool Success,
    string Message
);

public sealed record DnsQueryResult(
    string Provider,
    string Domain,
    string RecordType,
    bool Success,
    IReadOnlyList<string> Answers,
    double LatencyMs,
    string? Error = null
);

public sealed class WifiSpot
{
    public string Id { get; set; } = Guid.NewGuid().ToString("N")[..10];
    public string LocationLabel { get; set; } = "";
    public string Ssid { get; set; } = "";
    public string Bssid { get; set; } = "";
    public int SignalPercent { get; set; }
    public string Channel { get; set; } = "";
    public string RadioType { get; set; } = "";
    public DateTime CapturedAt { get; set; } = DateTime.UtcNow;
}
