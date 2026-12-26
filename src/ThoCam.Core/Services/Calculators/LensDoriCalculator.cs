using ThoCam.Core.Models;

namespace ThoCam.Core.Services.Calculators;

public static class LensDoriCalculator
{
    public static readonly IReadOnlyDictionary<string, (double WidthMm, double HeightMm)> StandardSensors =
        new Dictionary<string, (double, double)>(StringComparer.OrdinalIgnoreCase)
        {
            ["1/4\""] = (3.6, 2.7),
            ["1/3\""] = (4.8, 3.6),
            ["1/2.9\""] = (5.0, 2.81),
            ["1/2.8\""] = (5.37, 3.02),
            ["1/2.7\""] = (5.37, 3.04),
            ["1/2.5\""] = (5.76, 4.29),
            ["1/1.8\""] = (7.18, 5.32),
            ["1/1.2\""] = (10.67, 6.0)
        };

    // IEC 62676-4 DORI thresholds (pixels per meter)
    public const double DetectPpm = 25.0;
    public const double ObservePpm = 62.5; // Often rounded 63 px/m in UI
    public const double RecognisePpm = 125.0;
    public const double IdentifyPpm = 250.0;

    public static LensDoriResult Calculate(LensDoriInput input)
    {
        if (input.SensorWidthMm <= 0 || input.SensorHeightMm <= 0)
            throw new ArgumentOutOfRangeException(nameof(input), "Kích thước cảm biến phải > 0 mm.");
        if (input.FocalLengthMm <= 0)
            throw new ArgumentOutOfRangeException(nameof(input), "Tiêu cự ống kính phải > 0 mm.");
        if (input.HorizontalPixels <= 0 || input.VerticalPixels <= 0)
            throw new ArgumentOutOfRangeException(nameof(input), "Độ phân giải pixel phải > 0.");
        if (input.TargetDistanceMeters <= 0)
            throw new ArgumentOutOfRangeException(nameof(input), "Khoảng cách mục tiêu phải > 0 m.");

        double hfovRad = 2.0 * Math.Atan(input.SensorWidthMm / (2.0 * input.FocalLengthMm));
        double vfovRad = 2.0 * Math.Atan(input.SensorHeightMm / (2.0 * input.FocalLengthMm));
        double diagMm = Math.Sqrt(input.SensorWidthMm * input.SensorWidthMm + input.SensorHeightMm * input.SensorHeightMm);
        double dfovRad = 2.0 * Math.Atan(diagMm / (2.0 * input.FocalLengthMm));

        double hfovDeg = hfovRad * 180.0 / Math.PI;
        double vfovDeg = vfovRad * 180.0 / Math.PI;
        double dfovDeg = dfovRad * 180.0 / Math.PI;

        double sceneWidthM = 2.0 * input.TargetDistanceMeters * Math.Tan(hfovRad / 2.0);
        double ppmAtTarget = sceneWidthM > 0 ? input.HorizontalPixels / sceneWidthM : 0;

        string level = ppmAtTarget switch
        {
            >= IdentifyPpm => "Identify (Nhận diện khuôn mặt/biển số ≥ 250 px/m)",
            >= RecognisePpm => "Recognise (Nhận ra người quen ≥ 125 px/m)",
            >= ObservePpm => "Observe (Quan sát chi tiết ≥ 63 px/m)",
            >= DetectPpm => "Detect (Phát hiện sự hiện diện ≥ 25 px/m)",
            _ => "Dưới ngưỡng Detect (< 25 px/m)"
        };

        // Distance for target PPM: W_scene = HorizontalPixels / ppm => D = (W_scene / 2) / tan(hfov/2)
        double tanHalf = Math.Tan(hfovRad / 2.0);
        double MaxDist(double ppm) => (input.HorizontalPixels / ppm) / (2.0 * tanHalf);

        return new LensDoriResult(
            Math.Round(hfovDeg, 1),
            Math.Round(vfovDeg, 1),
            Math.Round(dfovDeg, 1),
            Math.Round(sceneWidthM, 2),
            Math.Round(ppmAtTarget, 1),
            level,
            Math.Round(MaxDist(DetectPpm), 1),
            Math.Round(MaxDist(ObservePpm), 1),
            Math.Round(MaxDist(RecognisePpm), 1),
            Math.Round(MaxDist(IdentifyPpm), 1)
        );
    }
}
