using ThoCam.Core.Models;

namespace ThoCam.Core.Services.Calculators;

public static class StorageCalculator
{
    public static StorageCalcResult Calculate(StorageCalcInput input)
    {
        if (input.CameraCount <= 0)
            throw new ArgumentOutOfRangeException(nameof(input), "Số lượng camera phải lớn hơn 0.");
        if (input.ResolutionMp <= 0)
            throw new ArgumentOutOfRangeException(nameof(input), "Độ phân giải phải lớn hơn 0 MP.");
        if (input.Fps <= 0 || input.Fps > 120)
            throw new ArgumentOutOfRangeException(nameof(input), "FPS phải nằm trong khoảng 1..120.");
        if (input.HoursPerDay <= 0 || input.HoursPerDay > 24)
            throw new ArgumentOutOfRangeException(nameof(input), "Số giờ ghi hình mỗi ngày phải trong khoảng (0..24].");
        if (input.RetentionDays <= 0 || input.RetentionDays > 3650)
            throw new ArgumentOutOfRangeException(nameof(input), "Số ngày lưu trữ phải trong khoảng 1..3650.");

        double bitratePerCam = input.CustomBitrateMbpsPerCam > 0
            ? input.CustomBitrateMbpsPerCam
            : EstimateBitrateMbps(input.ResolutionMp, input.Fps, input.Codec);

        if (input.IncludeAudio)
            bitratePerCam += 0.064; // G.711 64 kbps

        double totalBandwidthMbps = bitratePerCam * input.CameraCount;
        // Mbps -> MB/s (/8) -> GB/hour (*3.6 / 1000 * 1000 = *0.45) -> exact: Mbps * 3600 / 8 / 1000 (decimal GB, HDD manufacturer standard)
        double dailyGb = totalBandwidthMbps * (input.HoursPerDay * 3600.0) / 8.0 / 1000.0;
        double requiredUsableTb = (dailyGb * input.RetentionDays) / 1000.0;

        int driveCount = Math.Max(0, input.DriveCount);
        double driveSizeTb = Math.Max(0, input.DriveSizeTb);
        double rawTb = driveCount * driveSizeTb;
        double raidUsableTb = CalculateRaidUsableTb(input.Raid, driveCount, driveSizeTb);
        bool sufficient = raidUsableTb >= requiredUsableTb && requiredUsableTb > 0;

        int minDrives = EstimateMinDrives(input.Raid, requiredUsableTb, driveSizeTb > 0 ? driveSizeTb : 4.0);

        string summary = $"{input.CameraCount} cam • {totalBandwidthMbps:F1} Mbps • Cần {requiredUsableTb:F2} TB ({input.RetentionDays} ngày)" +
                         (driveCount > 0 ? $" | Khả dụng {input.Raid}: {raidUsableTb:F2} TB" : "");

        return new StorageCalcResult(
            Math.Round(bitratePerCam, 3),
            Math.Round(totalBandwidthMbps, 2),
            Math.Round(dailyGb, 2),
            Math.Round(requiredUsableTb, 3),
            Math.Round(rawTb, 2),
            Math.Round(raidUsableTb, 3),
            sufficient,
            minDrives,
            summary
        );
    }

    public static double EstimateBitrateMbps(double resolutionMp, int fps, VideoCodec codec)
    {
        // Reference baseline: 2MP @ 15fps H.265 ≈ 1.5 Mbps; scales sub-linearly with resolution & fps
        double resFactor = Math.Pow(resolutionMp / 2.0, 0.85);
        double fpsFactor = Math.Pow(fps / 15.0, 0.75);
        double codecFactor = codec switch
        {
            VideoCodec.H265 => 1.0,
            VideoCodec.H264 => 1.75,
            VideoCodec.Mpeg4 => 2.5,
            VideoCodec.Mjpeg => 6.0,
            _ => 1.75
        };
        return Math.Max(0.25, 1.5 * resFactor * fpsFactor * codecFactor);
    }

    public static double CalculateRaidUsableTb(RaidLevel raid, int driveCount, double driveSizeTb)
    {
        if (driveCount <= 0 || driveSizeTb <= 0) return 0;
        return raid switch
        {
            RaidLevel.None or RaidLevel.Raid0 => driveCount * driveSizeTb,
            RaidLevel.Raid1 => driveCount >= 2 ? driveSizeTb : 0,
            RaidLevel.Raid5 => driveCount >= 3 ? (driveCount - 1) * driveSizeTb : 0,
            RaidLevel.Raid6 => driveCount >= 4 ? (driveCount - 2) * driveSizeTb : 0,
            RaidLevel.Raid10 => driveCount >= 4 && driveCount % 2 == 0 ? (driveCount / 2) * driveSizeTb : 0,
            _ => driveCount * driveSizeTb
        };
    }

    private static int EstimateMinDrives(RaidLevel raid, double requiredTb, double perDriveTb)
    {
        if (perDriveTb <= 0) return 1;
        int dataDrives = Math.Max(1, (int)Math.Ceiling(requiredTb / perDriveTb));
        return raid switch
        {
            RaidLevel.None or RaidLevel.Raid0 => dataDrives,
            RaidLevel.Raid1 => Math.Max(2, dataDrives * 2),
            RaidLevel.Raid5 => Math.Max(3, dataDrives + 1),
            RaidLevel.Raid6 => Math.Max(4, dataDrives + 2),
            RaidLevel.Raid10 => Math.Max(4, dataDrives * 2),
            _ => dataDrives
        };
    }
}
