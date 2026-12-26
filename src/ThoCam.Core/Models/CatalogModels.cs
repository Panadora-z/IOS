namespace ThoCam.Core.Models;

public sealed record CameraSpec(
    string Id,
    string Brand,
    string Model,
    IReadOnlyList<string> Aliases,
    string FormFactor,
    int WidthPx,
    int HeightPx,
    string LensesSummary,
    string IrMeters,
    string IpRating,
    string PoeSpec,
    bool OnvifSupported,
    string SourceNote
);

public sealed record RecorderSpec(
    string Brand,
    string Model,
    string Type,
    int Channels,
    int HddBays,
    double MaxTbPerBay,
    double MaxIncomingMbps,
    double MaxResolutionMp,
    int PoePorts,
    string SourceKind,
    bool Unverified
);

public sealed record LensSpec(
    string Vendor,
    string Model,
    string Sensor,
    int WidthPx,
    int HeightPx,
    string LensType,
    IReadOnlyList<(double Mm, double HfovDeg)> Lenses
);

public sealed record ResetGuide(
    string Brand,
    string MethodTitle,
    IReadOnlyList<string> Steps,
    string ReferenceUrl
);
