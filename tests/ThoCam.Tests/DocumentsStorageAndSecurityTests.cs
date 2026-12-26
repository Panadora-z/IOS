using System.IO.Compression;
using System.Text;
using ThoCam.Core.Models;
using ThoCam.Core.Services.Calculators;
using ThoCam.Core.Services.Documents;
using ThoCam.Core.Services.Storage;
using Xunit;

namespace ThoCam.Tests;

public sealed class DocumentsStorageAndSecurityTests
{
    [Fact]
    public void TC_C01_VietQrPayload_AndCrc16_AndQrPng()
    {
        Assert.Equal(39, VietQrService.NapasBanks.Count);
        string payload = VietQrService.BuildPayload("970436", "0123456789", 500_000m, "COC THOCAM");

        Assert.StartsWith("000201010212", payload);
        Assert.Contains("A000000727", payload);
        Assert.Contains("QRIBFTTA", payload);
        Assert.Contains("5303704", payload);
        Assert.Contains("5406500000", payload);
        Assert.Contains("5802VN", payload);
        Assert.True(VietQrService.VerifyPayloadCrc(payload));

        // Tampering any char invalidates CRC
        string tampered = payload[..^1] + (payload[^1] == '0' ? '1' : '0');
        Assert.False(VietQrService.VerifyPayloadCrc(tampered));

        byte[] png = VietQrService.RenderQrPng(payload);
        Assert.True(png.Length > 200);
        Assert.Equal(new byte[] { 0x89, 0x50, 0x4E, 0x47 }, png[..4]);
    }

    [Fact]
    public void TC_C02_QuoteTotals_MoneyParsing_AndTombstone()
    {
        // Regression test for price parsing (e.g. deleting one 0 from "150.000" -> "150.00" -> 15000)
        Assert.Equal(150_000m, QuoteService.ParseMoneyVnd("150.000"));
        Assert.Equal(15_000m, QuoteService.ParseMoneyVnd("150.00"));

        var q = new QuoteSection
        {
            DiscountPercent = 10m,
            VatEnabled = true,
            VatPercent = 8m,
            DepositAmount = 500_000m,
            Lines =
            [
                new() { Id = "L1", Name = "Cam 2MP", Quantity = 2, UnitPrice = 1_000_000m },
                new() { Id = "L2", Name = "NVR", Quantity = 1, UnitPrice = 2_000_000m },
                new() { Id = "L3", Name = "Deleted Item", Quantity = 1, UnitPrice = 500_000m }
            ]
        };
        QuoteService.SoftDeleteLine(q, "L3");
        var t = QuoteService.ComputeTotals(q);
        Assert.Equal(2, t.ActiveLineCount);
        Assert.Equal(4_000_000m, t.Subtotal);
        Assert.Equal(400_000m, t.DiscountTotal);
        Assert.Equal(3_600_000m, t.TaxableBase);
        Assert.Equal(288_000m, t.VatAmount);
        Assert.Equal(3_888_000m, t.GrandTotal);
        Assert.Equal(500_000m, t.DepositAmount);
        Assert.Equal(3_388_000m, t.BalanceDue);
    }

    [Fact]
    public void TC_C03_PdfCsvXlsx_GenerationAndCsvInjectionGuard()
    {
        var proj = new ProjectDocument
        {
            Name = "Công trình Nhà A",
            ClientName = "Nguyễn Văn A",
            Contractor = new ContractorProfile { CompanyName = "Camera Pro", Hotline = "0909123456" }
        };
        proj.Quote.Lines.Add(new QuoteLineItem { Name = "Camera IP 4MP", Quantity = 4, UnitPrice = 1_200_000m });
        proj.Acceptance.CustomerSignature.Add(new SignatureStroke { Points = [new(0.1, 0.5), new(0.8, 0.4)] });

        byte[] pdf = PdfReportGenerator.GenerateAcceptancePdf(proj);
        string pdfText = Encoding.ASCII.GetString(pdf);
        Assert.StartsWith("%PDF-1.4", pdfText);
        Assert.Contains("%%EOF", pdfText);
        Assert.Contains("BIEN BAN NGHIEM THU", pdfText);

        // CSV injection guard
        string csv = SpreadsheetExportService.ExportMaterialsCsv([
            new MaterialItem { Sku = "=CMD|' /C calc'!A0", Name = "Cam 2MP", Unit = "Cái", UnitPrice = 950_000 }
        ]);
        Assert.Contains("'=CMD", csv);
        var reimported = SpreadsheetExportService.ImportMaterialsCsv(csv);
        Assert.Single(reimported);
        Assert.Equal(950_000m, reimported[0].UnitPrice);

        // Valid OOXML .xlsx
        byte[] xlsx = SpreadsheetExportService.ExportQuoteXlsx(proj);
        using var zip = new ZipArchive(new MemoryStream(xlsx), ZipArchiveMode.Read);
        Assert.NotNull(zip.GetEntry("[Content_Types].xml"));
        Assert.NotNull(zip.GetEntry("xl/workbook.xml"));
        Assert.NotNull(zip.GetEntry("xl/worksheets/sheet1.xml"));
    }

    [Fact]
    public void TC_C04_FloorplanCableEstimate()
    {
        var floor = new FloorPlan { PlanWidthMeters = 30, PlanHeightMeters = 20, RecorderDx = 0.1, RecorderDy = 0.1, CableDropMeters = 3.0 };
        var pins = new List<CameraPin>
        {
            new() { NormX = 0.6, NormY = 0.1 }, // dx=15, dy=0, +3 = 18
            new() { NormX = 0.6, NormY = 0.6 }  // dx=15, dy=10, +3 = 28
        };
        Assert.Equal(46.0, PoeAndCableCalculator.EstimateFloorCableMeters(floor, pins));
    }

    [Fact]
    public void TC_C05_RepositoryRestart_AndCorruptFileRecoveryFromBak()
    {
        string dir = Path.Combine(Path.GetTempPath(), $"thocam_repo_{Guid.NewGuid():N}");
        try
        {
            var repo = new ProjectRepository(dir);
            var p = new ProjectDocument { Id = "proj1", Name = "Bản 1" };
            repo.SaveProject(p);
            p.Name = "Bản 2";
            repo.SaveProject(p); // creates proj1.json.bak containing Bản 1

            // Corrupt main JSON file
            File.WriteAllText(Path.Combine(repo.ProjectsDirectory, "proj1.json"), "{ BROKEN JSON !!!");

            // Restart repository instance
            var repo2 = new ProjectRepository(dir);
            var recovered = repo2.LoadProject("proj1");
            Assert.NotNull(recovered);
            Assert.Equal("Bản 1", recovered!.Name);
        }
        finally
        {
            if (Directory.Exists(dir)) Directory.Delete(dir, true);
        }
    }

    [Fact]
    public void TC_C06_BackupEncryption_TombstoneMerge_AndPathTraversalBlocked()
    {
        string dirA = Path.Combine(Path.GetTempPath(), $"thocam_a_{Guid.NewGuid():N}");
        string dirB = Path.Combine(Path.GetTempPath(), $"thocam_b_{Guid.NewGuid():N}");
        string bakFile = Path.Combine(Path.GetTempPath(), $"thocam_bak_{Guid.NewGuid():N}.thocambak");
        string evilZip = Path.Combine(Path.GetTempPath(), $"thocam_evil_{Guid.NewGuid():N}.thocambak");

        try
        {
            var repoA = new ProjectRepository(dirA);
            var repoB = new ProjectRepository(dirB);
            var mergeSvc = new BackupMergeService();

            var pA = new ProjectDocument { Id = "shared1", Name = "Công trình chung" };
            pA.Quote.Lines.Add(new QuoteLineItem { Id = "L1", Name = "Cam A", Quantity = 1, UnitPrice = 1_000_000m, UpdatedAt = DateTime.UtcNow.AddMinutes(-5) });
            pA.Quote.Lines.Add(new QuoteLineItem { Id = "L2", Name = "Cam B", Quantity = 1, UnitPrice = 2_000_000m, UpdatedAt = DateTime.UtcNow.AddMinutes(-5) });
            repoA.SaveProject(pA);

            // Device B deleted L2 (tombstone) and added L3
            var pB = new ProjectDocument { Id = "shared1", Name = "Công trình chung" };
            pB.Quote.Lines.Add(new QuoteLineItem { Id = "L1", Name = "Cam A", Quantity = 1, UnitPrice = 1_000_000m, UpdatedAt = DateTime.UtcNow.AddMinutes(-5) });
            pB.Quote.Lines.Add(new QuoteLineItem { Id = "L2", Name = "Cam B", Quantity = 1, UnitPrice = 2_000_000m, IsDeleted = true, UpdatedAt = DateTime.UtcNow });
            pB.Quote.Lines.Add(new QuoteLineItem { Id = "L3", Name = "Switch", Quantity = 1, UnitPrice = 500_000m, UpdatedAt = DateTime.UtcNow });
            repoB.SaveProject(pB);

            // Export encrypted from B
            mergeSvc.ExportBackup(repoB, bakFile, passphrase: "StrongPassword!2026");

            // Wrong password rejected
            Assert.Throws<UnauthorizedAccessException>(() => mergeSvc.ImportAndMergeBackup(repoA, bakFile, passphrase: "WrongPassword"));

            // Correct password merges cleanly and preserves tombstone on L2
            var summary = mergeSvc.ImportAndMergeBackup(repoA, bakFile, passphrase: "StrongPassword!2026");
            Assert.Equal(1, summary.ProjectsMerged);
            var merged = repoA.LoadProject("shared1")!;
            Assert.True(merged.Quote.Lines.Single(l => l.Id == "L2").IsDeleted);
            Assert.Equal(1_500_000m, QuoteService.ComputeTotals(merged.Quote).GrandTotal);

            // Path traversal zip must be rejected
            using (var z = ZipFile.Open(evilZip, ZipArchiveMode.Create))
            {
                var e = z.CreateEntry("../../evil.txt");
                using var sw = new StreamWriter(e.Open());
                sw.Write("malicious");
            }
            Assert.Throws<InvalidDataException>(() => mergeSvc.ImportAndMergeBackup(repoA, evilZip));
        }
        finally
        {
            if (Directory.Exists(dirA)) Directory.Delete(dirA, true);
            if (Directory.Exists(dirB)) Directory.Delete(dirB, true);
            if (File.Exists(bakFile)) File.Delete(bakFile);
            if (File.Exists(evilZip)) File.Delete(evilZip);
        }
    }

    [Fact]
    public void TC_C07_WarrantyTracker_LogRedaction_AndDpapiSecretStore()
    {
        var refDate = new DateTime(2026, 12, 26);
        var p = new ProjectDocument
        {
            Id = "p1",
            Name = "Site X",
            Warranties =
            [
                new() { ItemName = "Cam Old", InstalledAt = new DateTime(2024, 1, 1), WarrantyMonths = 12 },   // Expired
                new() { ItemName = "Cam Soon", InstalledAt = new DateTime(2025, 1, 10), WarrantyMonths = 24 }, // Expiring in 15d
                new() { ItemName = "Cam New", InstalledAt = new DateTime(2026, 6, 1), WarrantyMonths = 24 }    // Active
            ]
        };

        var alerts = WarrantyTrackerService.EvaluateAll([p], refDate, warningWindowDays: 30);
        Assert.Equal(WarrantyStatusKind.Expired, alerts[0].Status);
        Assert.Equal(WarrantyStatusKind.ExpiringSoon, alerts[1].Status);
        Assert.Equal(WarrantyStatusKind.Active, alerts[2].Status);

        string dir = Path.Combine(Path.GetTempPath(), $"thocam_sec_{Guid.NewGuid():N}");
        try
        {
            var logger = new DiagnosticLogService(dir);
            logger.Log("ERROR", "RTSP", "Failed rtsp://admin:SuperSecret99@192.168.1.10/live Authorization: Basic YWRtaW46MTIz password=TopSecret");
            string logText = logger.ReadAll();
            Assert.DoesNotContain("SuperSecret99", logText);
            Assert.DoesNotContain("YWRtaW46MTIz", logText);
            Assert.DoesNotContain("TopSecret", logText);

            if (OperatingSystem.IsWindows())
            {
                var store = new SecureSecretStore(dir);
                store.SetSecret("cam_192.168.1.10", "MyCamPass!23");
                Assert.Equal("MyCamPass!23", store.GetSecret("cam_192.168.1.10"));
                // On-disk file must not contain plaintext password
                string rawDisk = Encoding.UTF8.GetString(File.ReadAllBytes(Path.Combine(dir, "secrets.dpapi.dat")));
                Assert.DoesNotContain("MyCamPass!23", rawDisk);
            }
        }
        finally
        {
            if (Directory.Exists(dir)) Directory.Delete(dir, true);
        }
    }
}
