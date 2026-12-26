namespace ThoCam.Core.Models;

public enum VideoCodec
{
    H265,
    H264,
    Mpeg4,
    Mjpeg
}

public enum RaidLevel
{
    None,
    Raid0,
    Raid1,
    Raid5,
    Raid6,
    Raid10
}

public sealed record StorageCalcInput(
    int CameraCount,
    double ResolutionMp,
    int Fps,
    VideoCodec Codec,
    double HoursPerDay,
    int RetentionDays,
    bool IncludeAudio,
    double CustomBitrateMbpsPerCam,
    RaidLevel Raid,
    int DriveCount,
    double DriveSizeTb
);

public sealed record StorageCalcResult(
    double BitrateMbpsPerCamera,
    double TotalBandwidthMbps,
    double DailyStorageGb,
    double RequiredUsableTb,
    double RawDriveCapacityTb,
    double RaidUsableCapacityTb,
    bool CapacitySufficient,
    int RecommendedMinDrives,
    string Summary
);

public sealed record PoeDeviceLoad(string Name, int Quantity, double WattsPerUnit);

public sealed record PoeCalcInput(
    IReadOnlyList<PoeDeviceLoad> Loads,
    double SupplyVoltage,
    double CableLengthMeters,
    int CableAwg,
    double SafetyHeadroomPercent
);

public sealed record PoeCalcResult(
    int TotalPortsNeeded,
    double TotalDrawWatts,
    double RecommendedBudgetWatts,
    bool AnyPortRequiresPoePlus,
    bool AnyPortRequiresPoePlusPlus,
    string RecommendedSwitch,
    double EstimatedVoltageDropVolts,
    double VoltageAtCameraVolts,
    bool VoltageWithinSpec,
    IReadOnlyList<string> Warnings
);

public sealed record LensDoriInput(
    double SensorWidthMm,
    double SensorHeightMm,
    double FocalLengthMm,
    int HorizontalPixels,
    int VerticalPixels,
    double TargetDistanceMeters
);

public sealed record LensDoriResult(
    double HorizontalFovDeg,
    double VerticalFovDeg,
    double DiagonalFovDeg,
    double SceneWidthAtTargetMeters,
    double PixelsPerMeterAtTarget,
    string DoriLevelAtTarget,
    double DetectMaxMeters,
    double ObserveMaxMeters,
    double RecogniseMaxMeters,
    double IdentifyMaxMeters
);

public sealed record SubnetCalcResult(
    bool IsValid,
    string Error,
    string InputIp,
    int PrefixLength,
    string SubnetMask,
    string WildcardMask,
    string NetworkAddress,
    string BroadcastAddress,
    string FirstUsableHost,
    string LastUsableHost,
    long UsableHostCount,
    string CidrNotation
);

public sealed record PinoutWire(int Pin, string T568AColor, string T568BColor, string DataRole, string PoeModeA, string PoeModeB);
