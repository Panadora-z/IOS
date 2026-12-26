namespace ThoCam.Core.Models;

public sealed record RtspTemplateDef(
    string FamilyId,
    string TemplateId,
    int DefaultPort,
    string AuthMode, // "userinfo" | "pathCredentials"
    string Template,
    string MainStreamToken,
    string SubStreamToken,
    int ChannelPad,
    string Confidence
);

public sealed record StreamCheckRecord
{
    public string Id { get; init; } = Guid.NewGuid().ToString("N")[..10];
    public string DeviceIp { get; init; } = "";
    public string RtspUrlRedacted { get; init; } = "";
    public bool TcpReachable { get; init; }
    public bool RtspOptionsOk { get; init; }
    public bool RtspDescribeOk { get; init; }
    public bool AuthFailed { get; init; }
    public string DetectedCodec { get; init; } = "";
    public string ResolutionHint { get; init; } = "";
    public double LatencyMs { get; init; }
    public bool Passed => TcpReachable && RtspOptionsOk && !AuthFailed;
    public string Message { get; init; } = "";
    public DateTime CheckedAt { get; init; } = DateTime.UtcNow;
}

public sealed record IpChangePlanItem(
    string CurrentIp,
    string TargetIp,
    string SubnetMask,
    string Gateway,
    string DnsPrimary,
    bool UseDhcp,
    string Route,
    bool IsValid,
    bool CrossSubnetWarning,
    string ValidationError
);

public sealed class IpChangeRecord
{
    public string Id { get; set; } = Guid.NewGuid().ToString("N")[..10];
    public string OldIp { get; set; } = "";
    public string NewIp { get; set; } = "";
    public string SubnetMask { get; set; } = "";
    public string Gateway { get; set; } = "";
    public string Route { get; set; } = "";
    public bool Success { get; set; }
    public bool RebootRecommended { get; set; }
    public string Message { get; set; } = "";
    public DateTime ChangedAt { get; set; } = DateTime.UtcNow;
}

public sealed record DeviceInfoResponse(
    bool Success,
    string Protocol,
    string Manufacturer,
    string Model,
    string FirmwareVersion,
    string SerialNumber,
    string StreamUri,
    bool RequiresBasicAuthOptIn,
    bool AuthBudgetExceeded,
    string Message
);

public sealed record BasicAuthPolicy(bool AllowCleartextBasicForThisDevice);
