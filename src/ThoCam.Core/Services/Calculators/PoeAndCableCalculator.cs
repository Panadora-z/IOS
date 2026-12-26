using ThoCam.Core.Models;

namespace ThoCam.Core.Services.Calculators;

public static class PoeAndCableCalculator
{
    // Copper loop resistance (Ohm per meter, round-trip 2 conductors, 20°C)
    private static double LoopResistancePerMeter(int awg) => awg switch
    {
        22 => 0.1056,
        23 => 0.1332, // Cat6 typical
        24 => 0.1680, // Cat5e typical
        26 => 0.2670, // Patch cord
        _ => 0.1680
    };

    public static PoeCalcResult Calculate(PoeCalcInput input)
    {
        if (input.Loads is null || input.Loads.Count == 0)
            throw new ArgumentException("Danh sách thiết bị PoE không được rỗng.", nameof(input));
        if (input.SupplyVoltage <= 0)
            throw new ArgumentOutOfRangeException(nameof(input), "Điện áp nguồn phải > 0V.");
        if (input.CableLengthMeters < 0)
            throw new ArgumentOutOfRangeException(nameof(input), "Chiều dài cáp không được âm.");

        var warnings = new List<string>();
        int totalPorts = 0;
        double totalWatts = 0;
        double maxSinglePortWatts = 0;

        foreach (var load in input.Loads)
        {
            if (load.Quantity <= 0 || load.WattsPerUnit < 0) continue;
            totalPorts += load.Quantity;
            totalWatts += load.Quantity * load.WattsPerUnit;
            if (load.WattsPerUnit > maxSinglePortWatts)
                maxSinglePortWatts = load.WattsPerUnit;

            if (load.WattsPerUnit > 15.4 && load.WattsPerUnit <= 30.0)
                warnings.Add($"'{load.Name}' ({load.WattsPerUnit:F1}W) cần cổng PoE+ (IEEE 802.3at, tối đa 30W/cổng).");
            else if (load.WattsPerUnit > 30.0)
                warnings.Add($"'{load.Name}' ({load.WattsPerUnit:F1}W) cần cổng PoE++ (IEEE 802.3bt, 60W–90W/cổng).");
        }

        double headroom = Math.Max(0, input.SafetyHeadroomPercent);
        double budget = totalWatts * (1.0 + headroom / 100.0);

        bool needsAt = maxSinglePortWatts > 15.4;
        bool needsBt = maxSinglePortWatts > 30.0;

        string switchRec = totalPorts switch
        {
            <= 4 => $"Switch PoE 4 cổng (ngân sách ≥ {Math.Ceiling(budget)}W)",
            <= 8 => $"Switch PoE 8 cổng (ngân sách ≥ {Math.Ceiling(budget)}W)",
            <= 16 => $"Switch PoE 16 cổng (ngân sách ≥ {Math.Ceiling(budget)}W)",
            <= 24 => $"Switch PoE 24 cổng (ngân sách ≥ {Math.Ceiling(budget)}W)",
            _ => $"Nhiều switch hoặc Switch PoE công suất cao ({totalPorts} cổng, ≥ {Math.Ceiling(budget)}W)"
        };

        // Worst-case single camera voltage drop (over 2 twisted pairs in parallel for Mode A/B -> R_eff = R_loop / 2)
        double worstLoadW = Math.Max(maxSinglePortWatts, 7.0);
        double currentA = worstLoadW / input.SupplyVoltage;
        double rEffective = (LoopResistancePerMeter(input.CableAwg) / 2.0) * input.CableLengthMeters;
        double vDrop = currentA * rEffective;
        double vAtCam = Math.Max(0, input.SupplyVoltage - vDrop);
        bool withinSpec = input.SupplyVoltage >= 40 ? vAtCam >= 37.0 : vAtCam >= input.SupplyVoltage * 0.90;

        if (input.CableLengthMeters > 100)
            warnings.Add("Chiều dài cáp vượt quá giới hạn chuẩn Ethernet 100m (cần bộ mở rộng PoE hoặc chuyển cáp quang).");
        if (!withinSpec)
            warnings.Add($"Điện áp tại camera ước tính còn {vAtCam:F1}V (sụt áp {vDrop:F1}V) — nên rút ngắn cáp hoặc tăng tiết diện dây.");

        return new PoeCalcResult(
            totalPorts,
            Math.Round(totalWatts, 2),
            Math.Round(budget, 2),
            needsAt,
            needsBt,
            switchRec,
            Math.Round(vDrop, 2),
            Math.Round(vAtCam, 2),
            withinSpec,
            warnings
        );
    }

    /// <summary>
    /// Ước lượng tổng chiều dài dây cáp từ mặt bằng (tính theo khoảng cách Manhattan tường + chiều dài thả trần/cột).
    /// </summary>
    public static double EstimateFloorCableMeters(FloorPlan floor, IEnumerable<CameraPin> floorPins)
    {
        if (floor.PlanWidthMeters <= 0 || floor.PlanHeightMeters <= 0) return 0;
        double rx = floor.RecorderDx ?? 0.1;
        double ry = floor.RecorderDy ?? 0.1;
        double drop = Math.Max(0, floor.CableDropMeters);
        double total = 0;

        foreach (var pin in floorPins)
        {
            double dx = Math.Abs(pin.NormX - rx) * floor.PlanWidthMeters;
            double dy = Math.Abs(pin.NormY - ry) * floor.PlanHeightMeters;
            total += dx + dy + drop;
        }
        return Math.Round(total, 1);
    }
}
