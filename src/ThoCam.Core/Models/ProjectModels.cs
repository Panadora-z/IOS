namespace ThoCam.Core.Models;

public sealed class ContractorProfile
{
    public string CompanyName { get; set; } = "";
    public string Hotline { get; set; } = "";
    public string Address { get; set; } = "";
    public string? LogoPath { get; set; }
    public string BankBin { get; set; } = "970436";
    public string BankAccountNumber { get; set; } = "";
    public string BankAccountName { get; set; } = "";
}

public sealed class PartyInfo
{
    public string Company { get; set; } = "";
    public string Address { get; set; } = "";
    public string InstallAddress { get; set; } = "";
    public string Representative { get; set; } = "";
    public string Title { get; set; } = "";
    public string Phone { get; set; } = "";
}

public sealed class AcceptanceChecklistItem
{
    public string Id { get; set; } = "";
    public string Label { get; set; } = "";
    public string State { get; set; } = "pending"; // pending | pass | fail | na
    public string Note { get; set; } = "";
}

public sealed class SignatureStroke
{
    public List<Point2D> Points { get; set; } = [];
}

public sealed record Point2D(double X, double Y);

public sealed class AcceptanceSection
{
    public string DocNumber { get; set; } = "";
    public DateTime? Date { get; set; }
    public PartyInfo PartyA { get; set; } = new();
    public PartyInfo PartyB { get; set; } = new();
    public List<QuoteLineItem> Lines { get; set; } = [];
    public string AccountUser { get; set; } = "";
    public bool UserGuided { get; set; }
    public List<AcceptanceChecklistItem> Items { get; set; } = DefaultChecklist();
    public List<string> Photos { get; set; } = [];
    public List<SignatureStroke> CustomerSignature { get; set; } = [];
    public List<SignatureStroke> TechnicianSignature { get; set; } = [];

    public static List<AcceptanceChecklistItem> DefaultChecklist() =>
    [
        new() { Id = "ir_cut", Label = "Hồng ngoại ban đêm (IR-cut)", State = "pending" },
        new() { Id = "fov", Label = "Góc nhìn đúng vị trí thống nhất", State = "pending" },
        new() { Id = "poe", Label = "Nguồn PoE ổn định", State = "pending" },
        new() { Id = "recording", Label = "Ghi hình vào ổ cứng", State = "pending" },
        new() { Id = "remote", Label = "Xem từ xa trên app khách", State = "pending" },
        new() { Id = "cabling", Label = "Dây gọn / hộp kỹ thuật", State = "pending" }
    ];
}

public sealed class SketchSegment
{
    public double X1 { get; set; }
    public double Y1 { get; set; }
    public double X2 { get; set; }
    public double Y2 { get; set; }
}

public sealed class CameraPin
{
    public string Id { get; set; } = Guid.NewGuid().ToString("N")[..8];
    public string FloorId { get; set; } = "f1";
    public string Label { get; set; } = "CAM-01";
    public double NormX { get; set; } = 0.5;
    public double NormY { get; set; } = 0.5;
    public double AngleDeg { get; set; } = 0;
    public double FovDeg { get; set; } = 90;
    public double RangeMeters { get; set; } = 10;
    public string LinkedDeviceIp { get; set; } = "";
    public string Model { get; set; } = "";
}

public sealed class FloorPlan
{
    public string Id { get; set; } = "f1";
    public string Name { get; set; } = "Tầng 1";
    public string? ImagePath { get; set; }
    public double PlanWidthMeters { get; set; } = 30.0;
    public double PlanHeightMeters { get; set; } = 20.0;
    public List<SketchSegment> Sketch { get; set; } = [];
    public string? Code { get; set; }
    public int LastSeq { get; set; }
    public double? RecorderDx { get; set; } = 0.1;
    public double? RecorderDy { get; set; } = 0.1;
    public double CableDropMeters { get; set; } = 3.0;

    public override string ToString() => Name;
}

public sealed class MaterialItem
{
    public string Id { get; set; } = Guid.NewGuid().ToString("N")[..8];
    public string Sku { get; set; } = "";
    public string Name { get; set; } = "";
    public string Unit { get; set; } = "Cái";
    public decimal UnitPrice { get; set; }
    public int DefaultWarrantyMonths { get; set; } = 24;
    public string Category { get; set; } = "Camera";
}

public sealed class MaterialCombo
{
    public string Id { get; set; } = Guid.NewGuid().ToString("N")[..8];
    public string Name { get; set; } = "";
    public List<QuoteLineItem> Items { get; set; } = [];
}

public sealed class QuoteLineItem
{
    public string Id { get; set; } = Guid.NewGuid().ToString("N")[..8];
    public string Name { get; set; } = "";
    public string Unit { get; set; } = "Cái";
    public decimal Quantity { get; set; } = 1;
    public decimal UnitPrice { get; set; }
    public int WarrantyMonths { get; set; } = 24;
    public string Note { get; set; } = "";
    public bool IsDeleted { get; set; } // Tombstone for multi-device merge
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;

    public decimal LineTotal => IsDeleted ? 0m : Math.Round(Quantity * UnitPrice, 0, MidpointRounding.AwayFromZero);
}

public sealed class QuoteSection
{
    public string QuoteNumber { get; set; } = "";
    public decimal DiscountPercent { get; set; }
    public decimal DiscountAmount { get; set; }
    public bool DiscountCleared { get; set; }
    public decimal VatPercent { get; set; } = 8m;
    public bool VatEnabled { get; set; }
    public bool VatCleared { get; set; }
    public decimal DepositAmount { get; set; }
    public bool DepositCleared { get; set; }
    public int ValidDays { get; set; } = 15;
    public string Terms { get; set; } = "Báo giá chưa phải hóa đơn thuế GTGT. Bảo hành miễn phí lỗi kỹ thuật trong thời hạn ghi trên phiếu.";
    public List<QuoteLineItem> Lines { get; set; } = [];
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;
}

public sealed class WarrantyItem
{
    public string Id { get; set; } = Guid.NewGuid().ToString("N")[..8];
    public string ProjectId { get; set; } = "";
    public string ProjectName { get; set; } = "";
    public string ItemName { get; set; } = "";
    public string SerialNumber { get; set; } = "";
    public DateTime InstalledAt { get; set; } = DateTime.Today;
    public int WarrantyMonths { get; set; } = 24;
    public DateTime? NextMaintenanceAt { get; set; }
    public DateTime WarrantyEndsAt => InstalledAt.AddMonths(Math.Max(0, WarrantyMonths));
}

public sealed class ProjectDocument
{
    public int SchemaVersion { get; set; } = 1;
    public string Id { get; set; } = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds().ToString();
    public string Name { get; set; } = "Dự án mới";
    public string ClientName { get; set; } = "";
    public string Phone { get; set; } = "";
    public ContractorProfile Contractor { get; set; } = new();
    public List<DiscoveredDevice> Devices { get; set; } = [];
    public List<CameraPin> Pins { get; set; } = [];
    public List<FloorPlan> Floors { get; set; } = [new FloorPlan()];
    public QuoteSection Quote { get; set; } = new();
    public AcceptanceSection Acceptance { get; set; } = new();
    public List<WarrantyItem> Warranties { get; set; } = [];
    public List<StreamCheckRecord> StreamChecks { get; set; } = [];
    public List<IpChangeRecord> IpChanges { get; set; } = [];
    public List<WifiSpot> WifiSpots { get; set; } = [];
    public string JobKind { get; set; } = "install"; // install | maintenance | repair_pc_printer
    public string JobStatus { get; set; } = "scheduled"; // scheduled | in_progress | handed_over | warranty
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;
    public DateTime? ScheduledAt { get; set; }
    public bool MergeTotalMismatchWarning { get; set; }
    public string MergeWarningDetail { get; set; } = "";
}

public sealed class ProjectIndexItem
{
    public string Id { get; set; } = "";
    public string Name { get; set; } = "";
    public string ClientName { get; set; } = "";
    public string Phone { get; set; } = "";
    public string JobKind { get; set; } = "install";
    public string JobStatus { get; set; } = "scheduled";
    public int DeviceCount { get; set; }
    public int CameraCount { get; set; }
    public DateTime CreatedAt { get; set; }
    public DateTime UpdatedAt { get; set; }
    public List<DateTime> WarrantyEnds { get; set; } = [];
}
