using System.IO.Compression;
using System.Text;
using System.Text.Json;
using ThoCam.Core.Models;
using ThoCam.Core.Services.Calculators;
using ThoCam.Core.Services.Catalog;
using Xunit;

namespace ThoCam.Tests;

public sealed class CalculatorAndCatalogTests
{
    [Fact]
    public void TC_B01_StorageCalculator_Raid5NormalCase()
    {
        var res = StorageCalculator.Calculate(new StorageCalcInput(
            CameraCount: 8, ResolutionMp: 4, Fps: 15, Codec: VideoCodec.H265,
            HoursPerDay: 24, RetentionDays: 30, IncludeAudio: true,
            CustomBitrateMbpsPerCam: 0, Raid: RaidLevel.Raid5, DriveCount: 4, DriveSizeTb: 4));

        Assert.True(res.BitrateMbpsPerCamera > 0);
        Assert.True(res.TotalBandwidthMbps > 10);
        Assert.Equal(16.0, res.RawDriveCapacityTb);
        Assert.Equal(12.0, res.RaidUsableCapacityTb);
        Assert.True(res.RequiredUsableTb > 0);
    }

    [Fact]
    public void TC_B02_StorageCalculator_EdgeAndLargeData()
    {
        Assert.Throws<ArgumentOutOfRangeException>(() =>
            StorageCalculator.Calculate(new StorageCalcInput(0, 2, 15, VideoCodec.H265, 24, 30, false, 0, RaidLevel.None, 1, 2)));

        var huge = StorageCalculator.Calculate(new StorageCalcInput(
            500, 8, 25, VideoCodec.H264, 24, 365, true, 0, RaidLevel.Raid6, 16, 20));
        Assert.True(huge.RequiredUsableTb > 1000);
        Assert.Equal(280.0, huge.RaidUsableCapacityTb);
    }

    [Fact]
    public void TC_B03_PoeAndVoltageDropCalculator()
    {
        var res = PoeAndCableCalculator.Calculate(new PoeCalcInput(
            Loads: [new("Cam Bullet", 6, 8.0), new("PTZ SpeedDome", 1, 22.0)],
            SupplyVoltage: 48.0, CableLengthMeters: 80.0, CableAwg: 24, SafetyHeadroomPercent: 20));

        Assert.Equal(7, res.TotalPortsNeeded);
        Assert.Equal(70.0, res.TotalDrawWatts);
        Assert.Equal(84.0, res.RecommendedBudgetWatts);
        Assert.True(res.AnyPortRequiresPoePlus);
        Assert.False(res.AnyPortRequiresPoePlusPlus);
        Assert.True(res.EstimatedVoltageDropVolts > 0);
        Assert.True(res.VoltageWithinSpec);
        Assert.Contains(res.Warnings, w => w.Contains("802.3at"));
    }

    [Fact]
    public void TC_B04_LensAndDoriCalculator_Iec62676()
    {
        var r = LensDoriCalculator.Calculate(new LensDoriInput(
            SensorWidthMm: 5.37, SensorHeightMm: 3.02, FocalLengthMm: 2.8,
            HorizontalPixels: 1920, VerticalPixels: 1080, TargetDistanceMeters: 5.0));

        Assert.InRange(r.HorizontalFovDeg, 80, 100);
        Assert.True(r.IdentifyMaxMeters < r.RecogniseMaxMeters);
        Assert.True(r.RecogniseMaxMeters < r.ObserveMaxMeters);
        Assert.True(r.ObserveMaxMeters < r.DetectMaxMeters);
        Assert.Contains("px/m", r.DoriLevelAtTarget);
    }

    [Fact]
    public void TC_B05_OfflineCatalog_LargeDatasetImportAndFastSearch()
    {
        var svc = new OfflineCatalogService();
        Assert.True(svc.Cameras.Count >= 10);
        Assert.True(svc.ResetGuides.Count >= 3);

        // Generate synthetic 10,000-camera CC0-schema .json.gz to verify large-dataset scale
        string tmp = Path.Combine(Path.GetTempPath(), $"thocam_cams_{Guid.NewGuid():N}.json.gz");
        try
        {
            var payload = new
            {
                schema = 1,
                cams = Enumerable.Range(1, 10_000).Select(i => new
                {
                    i = $"cam-{i}",
                    b = i % 2 == 0 ? "Hikvision" : "Dahua",
                    m = $"MODEL-TEST-{i:D5}",
                    a = new[] { $"ALIAS-{i}" },
                    t = "bullet",
                    r = new[] { 2560, 1440 },
                    l = new[] { new[] { 2.8, 98.0 } },
                    o = 1
                })
            };
            using (var fs = File.Create(tmp))
            using (var gz = new GZipStream(fs, CompressionLevel.Fastest))
            {
                byte[] bytes = Encoding.UTF8.GetBytes(JsonSerializer.Serialize(payload));
                gz.Write(bytes, 0, bytes.Length);
            }

            int loaded = svc.ImportCc0CamerasFile(tmp);
            Assert.Equal(10_000, loaded);

            var hits = svc.SearchCameras("MODEL-TEST-09999");
            Assert.Single(hits);
            Assert.Equal("Dahua", hits[0].Brand);
        }
        finally
        {
            if (File.Exists(tmp)) File.Delete(tmp);
        }
    }
}
