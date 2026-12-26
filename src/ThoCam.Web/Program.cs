using System.Collections.Concurrent;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Microsoft.AspNetCore.Http.Features;
using ThoCam.Core.Models;
using ThoCam.Core.Services.Calculators;
using ThoCam.Core.Services.Catalog;
using ThoCam.Core.Services.Documents;
using ThoCam.Core.Services.Network;
using ThoCam.Core.Services.Protocols;
using ThoCam.Core.Services.Storage;

namespace ThoCam.Web;

public sealed class Program
{
    public static void Main(string[] args)
    {
        var builder = WebApplication.CreateBuilder(args);

        int port = ParsePort(args);
        string pin = ParsePin(args);
        string? customDataDir = ParseArg(args, "--data-dir") ?? Environment.GetEnvironmentVariable("PANADORA_DATA_DIR");

        builder.WebHost.UseUrls($"http://0.0.0.0:{port}");
        builder.Services.Configure<FormOptions>(o =>
        {
            o.MultipartBodyLengthLimit = BackupMergeService.MaxArchiveBytes;
        });

        builder.Services.AddSingleton(_ => new ProjectRepository(customDataDir));
        builder.Services.AddSingleton(sp => new DiagnosticLogService(sp.GetRequiredService<ProjectRepository>().RootDirectory));
        builder.Services.AddSingleton<NetworkInterfaceService>();
        builder.Services.AddSingleton<ArpAndOuiService>();
        builder.Services.AddSingleton<VendorFingerprintService>();
        builder.Services.AddSingleton<LanDiscoveryService>();
        builder.Services.AddSingleton<NetworkDiagnosticService>();
        builder.Services.AddSingleton<OnvifClientService>();
        builder.Services.AddSingleton<CameraHttpProtocolService>();
        builder.Services.AddSingleton<OfflineCatalogService>();
        builder.Services.AddSingleton<BackupMergeService>();

        var app = builder.Build();

        // In-memory session tokens (valid for lifetime of this server run)
        var validTokens = new ConcurrentDictionary<string, DateTime>(StringComparer.Ordinal);
        byte[] expectedPinBytes = Encoding.UTF8.GetBytes(pin);

        // Ensure at least one project exists on startup
        var repoInit = app.Services.GetRequiredService<ProjectRepository>();
        repoInit.EnsureAtLeastOneProject();

        // Auth middleware for /api/*
        app.Use(async (ctx, next) =>
        {
            string path = ctx.Request.Path.Value ?? "";
            if (!path.StartsWith("/api/", StringComparison.OrdinalIgnoreCase)
                || path.Equals("/api/health", StringComparison.OrdinalIgnoreCase)
                || path.Equals("/api/auth/login", StringComparison.OrdinalIgnoreCase)
                || path.Equals("/api/connect-qr", StringComparison.OrdinalIgnoreCase))
            {
                await next();
                return;
            }

            string? token = null;
            string authHeader = ctx.Request.Headers.Authorization.ToString();
            if (authHeader.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase))
                token = authHeader["Bearer ".Length..].Trim();
            else if (ctx.Request.Query.TryGetValue("token", out var qTok))
                token = qTok.ToString().Trim();

            if (string.IsNullOrEmpty(token) || !validTokens.ContainsKey(token))
            {
                ctx.Response.StatusCode = StatusCodes.Status401Unauthorized;
                await ctx.Response.WriteAsJsonAsync(new { error = "Chưa đăng nhập PIN hoặc phiên đã hết hạn." });
                return;
            }

            ctx.Response.Headers.CacheControl = "no-store";
            await next();
        });

        // Serve embedded PWA static assets directly (allows true 1-file standalone PanadoraWeb.exe)
        var asm = typeof(Program).Assembly;
        var staticMap = new Dictionary<string, (string Resource, string ContentType)>(StringComparer.OrdinalIgnoreCase)
        {
            ["/"] = ("ThoCam.Web.wwwroot.index.html", "text/html; charset=utf-8"),
            ["/index.html"] = ("ThoCam.Web.wwwroot.index.html", "text/html; charset=utf-8"),
            ["/styles.css"] = ("ThoCam.Web.wwwroot.styles.css", "text/css; charset=utf-8"),
            ["/app.js"] = ("ThoCam.Web.wwwroot.app.js", "application/javascript; charset=utf-8"),
            ["/sw.js"] = ("ThoCam.Web.wwwroot.sw.js", "application/javascript; charset=utf-8"),
            ["/manifest.webmanifest"] = ("ThoCam.Web.wwwroot.manifest.webmanifest", "application/manifest+json; charset=utf-8"),
            ["/icon.svg"] = ("ThoCam.Web.wwwroot.icon.svg", "image/svg+xml")
        };
        foreach (var (route, info) in staticMap)
        {
            app.MapGet(route, () =>
            {
                using var stream = asm.GetManifestResourceStream(info.Resource);
                if (stream is null) return Results.NotFound();
                using var ms = new MemoryStream();
                stream.CopyTo(ms);
                return Results.Bytes(ms.ToArray(), info.ContentType);
            });
        }

        // --- Public Health & Auth ---
        app.MapGet("/api/health", () => Results.Ok(new { app = "Panadora Web & PWA", version = "1.0.0", status = "ok" }));

        app.MapGet("/api/connect-qr", (NetworkInterfaceService nics) =>
        {
            string ip = nics.GetPrimaryInterface()?.IpAddress ?? "127.0.0.1";
            string url = $"http://{ip}:{port}/";
            byte[] png = VietQrService.RenderQrPng(url, pixelsPerModule: 6);
            return Results.File(png, "image/png");
        });

        app.MapPost("/api/auth/login", (LoginRequest req) =>
        {
            byte[] supplied = Encoding.UTF8.GetBytes((req.Pin ?? "").Trim());
            if (supplied.Length != expectedPinBytes.Length || !CryptographicOperations.FixedTimeEquals(supplied, expectedPinBytes))
                return Results.Json(new { error = "Mã PIN không đúng." }, statusCode: 401);

            string token = Convert.ToHexString(RandomNumberGenerator.GetBytes(32)).ToLowerInvariant();
            validTokens[token] = DateTime.UtcNow;
            return Results.Ok(new { token, app = "Panadora" });
        });

        // --- Surface 1: LAN Scan & Device Protocols ---
        app.MapGet("/api/nics", (NetworkInterfaceService nics) => Results.Ok(nics.GetActiveInterfaces()));

        app.MapPost("/api/scan", async (ScanRequest req, NetworkInterfaceService nics, LanDiscoveryService discovery, ProjectRepository repo, CancellationToken ct) =>
        {
            var nic = string.IsNullOrWhiteSpace(req.NicId)
                ? nics.GetPrimaryInterface()
                : nics.GetActiveInterfaces().FirstOrDefault(n => n.Id == req.NicId) ?? nics.GetPrimaryInterface();
            var preset = Enum.TryParse<ScanPreset>(req.Preset, true, out var p) ? p : ScanPreset.Cctv;
            var settings = repo.LoadSettings().Discovery;
            var found = await discovery.ScanAsync(nic, preset, req.CustomRange, settings, null, ct);
            return Results.Ok(found);
        });

        app.MapPost("/api/device/onvif", async (DeviceAuthRequest req, OnvifClientService onvif, CancellationToken ct) =>
        {
            var res = await onvif.GetDeviceInformationAsync(req.Host, req.Port, req.Username ?? "admin", req.Password ?? "", ct);
            return Results.Ok(res);
        });

        app.MapPost("/api/device/isapi", async (DeviceAuthRequest req, CameraHttpProtocolService camHttp, CancellationToken ct) =>
        {
            var policy = req.AllowCleartextBasic ? new BasicAuthPolicy(true) : null;
            var res = await camHttp.ReadHikvisionIsapiDeviceInfoAsync(req.Host, req.Port, req.Username ?? "admin", req.Password ?? "", policy, ct);
            return Results.Ok(res);
        });

        app.MapPost("/api/device/dahua", async (DeviceAuthRequest req, CameraHttpProtocolService camHttp, CancellationToken ct) =>
        {
            var policy = req.AllowCleartextBasic ? new BasicAuthPolicy(true) : null;
            var res = await camHttp.ReadDahuaSystemInfoAsync(req.Host, req.Port, req.Username ?? "admin", req.Password ?? "", policy, ct);
            return Results.Ok(res);
        });

        app.MapPost("/api/device/rtsp", async (RtspCheckRequest req, ProjectRepository repo, CancellationToken ct) =>
        {
            string url = !string.IsNullOrWhiteSpace(req.RawUrl)
                ? req.RawUrl.Trim()
                : RtspService.BuildRtspUrl(req.FamilyId ?? "hikvision", req.Host ?? "", req.Port, req.Username ?? "admin", req.Password ?? "", req.Channel ?? 1, req.MainStream ?? true);
            var check = await RtspService.CheckStreamAsync(url, 3000, ct);
            if (req.SaveToProject)
            {
                var proj = repo.EnsureAtLeastOneProject();
                proj.StreamChecks.Insert(0, check);
                repo.SaveProject(proj);
            }
            return Results.Ok(check);
        });

        // --- Diagnostics & Calculators ---
        app.MapPost("/api/diag/ping", async (PingRequest req, NetworkDiagnosticService diag, CancellationToken ct) =>
            Results.Ok(await diag.TcpPingAsync(req.Host ?? "", req.Port is > 0 and <= 65535 ? req.Port : 80, Math.Clamp(req.Count, 1, 10), 1500, ct)));

        app.MapPost("/api/diag/ports", async (PortsRequest req, NetworkDiagnosticService diag, CancellationToken ct) =>
        {
            var ports = NetworkDiagnosticService.ParsePortExpression(req.Ports ?? "80,554,8000,37777");
            return Results.Ok(await diag.CheckPortsAsync(req.Host ?? "", ports, 800, ct));
        });

        app.MapPost("/api/diag/cgnat", async (CgnatRequest req, NetworkDiagnosticService diag, CancellationToken ct) =>
        {
            var hopsTask = diag.TracerouteAsync(string.IsNullOrWhiteSpace(req.Target) ? "1.1.1.1" : req.Target.Trim(), 12, 1200, ct);
            var pubTask = diag.GetPublicIpAsync(ct);
            await Task.WhenAll(hopsTask, pubTask);
            return Results.Ok(NetworkDiagnosticService.EvaluateCgnat(pubTask.Result, req.RouterWanIp, hopsTask.Result));
        });

        app.MapPost("/api/diag/doh", async (DohRequest req, NetworkDiagnosticService diag, CancellationToken ct) =>
            Results.Ok(await diag.QueryDohAsync(req.Domain ?? "cloudflare.com", req.RecordType ?? "A", ct)));

        app.MapGet("/api/diag/wifi", async (NetworkDiagnosticService diag, CancellationToken ct) =>
            Results.Ok(await diag.ScanWindowsWifiAsync("Khảo sát Web/PWA", ct)));

        app.MapPost("/api/calc/storage", (StorageCalcInput input) =>
        {
            try { return Results.Ok(StorageCalculator.Calculate(input)); }
            catch (Exception ex) { return Results.BadRequest(new { error = ex.Message }); }
        });

        app.MapPost("/api/calc/poe", (PoeCalcInput input) =>
        {
            try { return Results.Ok(PoeAndCableCalculator.Calculate(input)); }
            catch (Exception ex) { return Results.BadRequest(new { error = ex.Message }); }
        });

        app.MapPost("/api/calc/dori", (LensDoriInput input) =>
        {
            try { return Results.Ok(LensDoriCalculator.Calculate(input)); }
            catch (Exception ex) { return Results.BadRequest(new { error = ex.Message }); }
        });

        app.MapPost("/api/calc/subnet", (SubnetRequest req) =>
            Results.Ok(SubnetAndPinoutService.CalculateSubnet(req.Cidr ?? "")));

        app.MapGet("/api/catalog/cameras", (string? q, OfflineCatalogService cat) =>
            Results.Ok(cat.SearchCameras(q ?? "", null, 100)));

        app.MapGet("/api/catalog/reset-guides", (OfflineCatalogService cat) => Results.Ok(cat.ResetGuides));

        app.MapGet("/api/oui/{mac}", (string mac, ArpAndOuiService arp) =>
            Results.Ok(new { mac, vendor = arp.LookupOui(mac) }));

        app.MapGet("/api/rtsp/templates", () => Results.Ok(RtspService.Templates));
        app.MapGet("/api/banks", () => Results.Ok(VietQrService.NapasBanks));

        // --- Projects, Materials, Warranties ---
        app.MapGet("/api/projects", (ProjectRepository repo) => Results.Ok(repo.LoadProjectIndex()));
        app.MapGet("/api/projects/active", (ProjectRepository repo) =>
        {
            var proj = repo.EnsureAtLeastOneProject();
            var totals = QuoteService.ComputeTotals(proj.Quote);
            return Results.Ok(new { project = proj, totals });
        });

        app.MapPost("/api/projects", (CreateProjectRequest req, ProjectRepository repo) =>
        {
            var settings = repo.LoadSettings();
            var doc = new ProjectDocument
            {
                Name = string.IsNullOrWhiteSpace(req.Name) ? $"Công trình {DateTime.Now:dd/MM HH:mm}" : req.Name.Trim(),
                ClientName = req.ClientName?.Trim() ?? "",
                Phone = req.Phone?.Trim() ?? "",
                Contractor = settings.DefaultContractor
            };
            repo.SaveProject(doc);
            repo.SetActiveProjectId(doc.Id);
            return Results.Ok(doc);
        });

        app.MapPost("/api/projects/{id}/activate", (string id, ProjectRepository repo) =>
        {
            var doc = repo.LoadProject(id);
            if (doc is null) return Results.NotFound(new { error = "Không tìm thấy dự án." });
            repo.SetActiveProjectId(doc.Id);
            return Results.Ok(new { project = doc, totals = QuoteService.ComputeTotals(doc.Quote) });
        });

        app.MapPut("/api/projects/active", (UpdateProjectRequest req, ProjectRepository repo) =>
        {
            var p = repo.EnsureAtLeastOneProject();
            if (!string.IsNullOrWhiteSpace(req.Name)) p.Name = req.Name.Trim();
            if (req.ClientName is not null) p.ClientName = req.ClientName.Trim();
            if (req.Phone is not null) p.Phone = req.Phone.Trim();
            if (!string.IsNullOrWhiteSpace(req.JobKind)) p.JobKind = req.JobKind.Trim();
            if (!string.IsNullOrWhiteSpace(req.JobStatus)) p.JobStatus = req.JobStatus.Trim();
            if (req.BankBin is not null) p.Contractor.BankBin = req.BankBin.Trim();
            if (req.BankAccountNumber is not null) p.Contractor.BankAccountNumber = req.BankAccountNumber.Trim();
            if (req.CompanyName is not null) p.Contractor.CompanyName = req.CompanyName.Trim();
            if (req.Hotline is not null) p.Contractor.Hotline = req.Hotline.Trim();
            repo.SaveProject(p);
            return Results.Ok(new { project = p, totals = QuoteService.ComputeTotals(p.Quote) });
        });

        app.MapDelete("/api/projects/{id}", (string id, ProjectRepository repo) =>
        {
            repo.DeleteProject(id);
            var next = repo.EnsureAtLeastOneProject();
            return Results.Ok(new { activeId = next.Id });
        });

        app.MapGet("/api/materials", (ProjectRepository repo) => Results.Ok(repo.LoadMaterials()));
        app.MapPost("/api/materials", (MaterialItem item, ProjectRepository repo) =>
        {
            var list = repo.LoadMaterials();
            if (string.IsNullOrWhiteSpace(item.Sku)) item.Sku = $"VT-{list.Count + 1:D3}";
            list.Add(item);
            repo.SaveMaterials(list);
            return Results.Ok(item);
        });

        app.MapGet("/api/materials/csv", (ProjectRepository repo) =>
        {
            string csv = SpreadsheetExportService.ExportMaterialsCsv(repo.LoadMaterials());
            return Results.File(Encoding.UTF8.GetBytes(csv), "text/csv; charset=utf-8", "VatTu_Panadora.csv");
        });

        app.MapGet("/api/warranties", (ProjectRepository repo) =>
            Results.Ok(WarrantyTrackerService.EvaluateAll(repo.LoadAllProjects())));

        // --- Quote, VietQR, PDF/XLSX Export ---
        app.MapPost("/api/quote/line", (AddQuoteLineRequest req, ProjectRepository repo) =>
        {
            var p = repo.EnsureAtLeastOneProject();
            p.Quote.Lines.Add(new QuoteLineItem
            {
                Name = req.Name?.Trim() ?? "Hạng mục",
                Unit = string.IsNullOrWhiteSpace(req.Unit) ? "Cái" : req.Unit.Trim(),
                Quantity = req.Quantity > 0 ? req.Quantity : 1m,
                UnitPrice = Math.Max(0, req.UnitPrice),
                WarrantyMonths = Math.Max(0, req.WarrantyMonths)
            });
            repo.SaveProject(p);
            return Results.Ok(new { project = p, totals = QuoteService.ComputeTotals(p.Quote) });
        });

        app.MapDelete("/api/quote/line/{lineId}", (string lineId, ProjectRepository repo) =>
        {
            var p = repo.EnsureAtLeastOneProject();
            QuoteService.SoftDeleteLine(p.Quote, lineId);
            repo.SaveProject(p);
            return Results.Ok(new { project = p, totals = QuoteService.ComputeTotals(p.Quote) });
        });

        app.MapPut("/api/quote/settings", (QuoteSettingsRequest req, ProjectRepository repo) =>
        {
            var p = repo.EnsureAtLeastOneProject();
            p.Quote.DiscountPercent = Math.Clamp(req.DiscountPercent, 0, 100);
            p.Quote.DiscountCleared = p.Quote.DiscountPercent == 0;
            p.Quote.VatEnabled = req.VatEnabled;
            p.Quote.VatPercent = Math.Clamp(req.VatPercent, 0, 30);
            p.Quote.VatCleared = !req.VatEnabled;
            p.Quote.DepositAmount = Math.Max(0, req.DepositAmount);
            p.Quote.DepositCleared = p.Quote.DepositAmount == 0;
            if (!string.IsNullOrWhiteSpace(req.BankBin)) p.Contractor.BankBin = req.BankBin.Trim();
            if (req.BankAccountNumber is not null) p.Contractor.BankAccountNumber = req.BankAccountNumber.Trim();
            repo.SaveProject(p);
            return Results.Ok(new { project = p, totals = QuoteService.ComputeTotals(p.Quote) });
        });

        app.MapGet("/api/quote/vietqr", (ProjectRepository repo) =>
        {
            var p = repo.EnsureAtLeastOneProject();
            if (string.IsNullOrWhiteSpace(p.Contractor.BankAccountNumber))
                return Results.BadRequest(new { error = "Chưa nhập số tài khoản ngân hàng." });
            var t = QuoteService.ComputeTotals(p.Quote);
            decimal amt = t.DepositAmount > 0 ? t.DepositAmount : t.GrandTotal;
            try
            {
                string payload = VietQrService.BuildPayload(p.Contractor.BankBin, p.Contractor.BankAccountNumber, amt > 0 ? amt : null, $"COC {p.Name}");
                byte[] png = VietQrService.RenderQrPng(payload, pixelsPerModule: 6);
                return Results.File(png, "image/png");
            }
            catch (Exception ex) { return Results.BadRequest(new { error = ex.Message }); }
        });

        app.MapGet("/api/export/quote-pdf", (ProjectRepository repo) =>
        {
            var p = repo.EnsureAtLeastOneProject();
            string? qr = null;
            if (!string.IsNullOrWhiteSpace(p.Contractor.BankAccountNumber))
            {
                var t = QuoteService.ComputeTotals(p.Quote);
                decimal amt = t.DepositAmount > 0 ? t.DepositAmount : t.GrandTotal;
                try { qr = VietQrService.BuildPayload(p.Contractor.BankBin, p.Contractor.BankAccountNumber, amt > 0 ? amt : null, $"COC {p.Name}"); } catch { }
            }
            return Results.File(PdfReportGenerator.GenerateQuotePdf(p, qr), "application/pdf", "BaoGia_Panadora.pdf");
        });

        app.MapGet("/api/export/acceptance-pdf", (ProjectRepository repo) =>
        {
            var p = repo.EnsureAtLeastOneProject();
            return Results.File(PdfReportGenerator.GenerateAcceptancePdf(p), "application/pdf", "BienBan_Panadora.pdf");
        });

        app.MapGet("/api/export/quote-xlsx", (ProjectRepository repo) =>
        {
            var p = repo.EnsureAtLeastOneProject();
            return Results.File(SpreadsheetExportService.ExportQuoteXlsx(p),
                "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "BaoGia_Panadora.xlsx");
        });

        // --- Backup & Logs ---
        app.MapPost("/api/backup/export", (BackupExportRequest req, ProjectRepository repo, BackupMergeService backup) =>
        {
            string tmp = Path.Combine(Path.GetTempPath(), $"panadora_web_{Guid.NewGuid():N}.panabak");
            try
            {
                backup.ExportBackup(repo, tmp, string.IsNullOrEmpty(req.Passphrase) ? null : req.Passphrase);
                byte[] bytes = File.ReadAllBytes(tmp);
                return Results.File(bytes, "application/octet-stream", $"Panadora-backup-{DateTime.Now:yyyyMMdd}.panabak");
            }
            finally { if (File.Exists(tmp)) File.Delete(tmp); }
        });

        app.MapPost("/api/backup/import", async (HttpRequest httpReq, ProjectRepository repo, BackupMergeService backup) =>
        {
            if (!httpReq.HasFormContentType) return Results.BadRequest(new { error = "Cần tải lên tệp .panabak." });
            var form = await httpReq.ReadFormAsync();
            var file = form.Files.GetFile("file");
            if (file is null || file.Length == 0) return Results.BadRequest(new { error = "Tệp sao lưu rỗng." });
            if (file.Length > BackupMergeService.MaxArchiveBytes) return Results.BadRequest(new { error = "Tệp vượt quá 50 MB." });

            string? passphrase = form["passphrase"].ToString();
            string tmp = Path.Combine(Path.GetTempPath(), $"panadora_imp_{Guid.NewGuid():N}.panabak");
            try
            {
                await using (var fs = File.Create(tmp)) await file.CopyToAsync(fs);
                var summary = backup.ImportAndMergeBackup(repo, tmp, string.IsNullOrEmpty(passphrase) ? null : passphrase);
                return Results.Ok(summary);
            }
            catch (Exception ex) { return Results.BadRequest(new { error = ex.Message }); }
            finally { if (File.Exists(tmp)) File.Delete(tmp); }
        });

        app.MapGet("/api/logs", (DiagnosticLogService log) => Results.Ok(new { text = log.ReadAll() }));
        app.MapDelete("/api/logs", (DiagnosticLogService log) => { log.Clear(); return Results.Ok(new { cleared = true }); });

        // Print connection info for technician's iPhone/phone
        var nicSvc = app.Services.GetRequiredService<NetworkInterfaceService>();
        var primary = nicSvc.GetPrimaryInterface();
        Console.WriteLine("============================================================");
        Console.WriteLine("  PANADORA WEB & PWA (iPhone / Android / Desktop)");
        Console.WriteLine($"  Local URL : http://localhost:{port}/");
        if (primary is not null)
            Console.WriteLine($"  Wi-Fi URL : http://{primary.IpAddress}:{port}/");
        Console.WriteLine($"  Ma PIN    : {pin}");
        Console.WriteLine("  Mo link Wi-Fi tren Safari iPhone -> Chia se -> Them vao MH chinh");
        Console.WriteLine("============================================================");

        app.Run();
    }

    private static string? ParseArg(string[] args, string flag)
    {
        for (int i = 0; i < args.Length - 1; i++)
            if (string.Equals(args[i], flag, StringComparison.OrdinalIgnoreCase))
                return args[i + 1];
        return null;
    }

    private static int ParsePort(string[] args)
    {
        string? raw = ParseArg(args, "--port") ?? Environment.GetEnvironmentVariable("PANADORA_PORT");
        return int.TryParse(raw, out int p) && p is >= 1024 and <= 65535 ? p : 5080;
    }

    private static string ParsePin(string[] args)
    {
        string? raw = ParseArg(args, "--pin") ?? Environment.GetEnvironmentVariable("PANADORA_PIN");
        if (!string.IsNullOrWhiteSpace(raw) && raw.Trim().Length >= 4) return raw.Trim();
        return RandomNumberGenerator.GetInt32(100000, 1000000).ToString();
    }

    public sealed record LoginRequest(string? Pin);
    public sealed record ScanRequest(string? NicId, string? Preset, string? CustomRange);
    public sealed record DeviceAuthRequest(string Host, int Port, string? Username, string? Password, bool AllowCleartextBasic = false);
    public sealed record RtspCheckRequest(string? FamilyId, string? Host, int? Port, string? Username, string? Password, int? Channel, bool? MainStream, string? RawUrl, bool SaveToProject = false);
    public sealed record PingRequest(string? Host, int Port = 80, int Count = 4);
    public sealed record PortsRequest(string? Host, string? Ports);
    public sealed record CgnatRequest(string? Target, string? RouterWanIp);
    public sealed record DohRequest(string? Domain, string? RecordType);
    public sealed record SubnetRequest(string? Cidr);
    public sealed record CreateProjectRequest(string? Name, string? ClientName, string? Phone);
    public sealed record UpdateProjectRequest(string? Name, string? ClientName, string? Phone, string? JobKind, string? JobStatus, string? BankBin, string? BankAccountNumber, string? CompanyName, string? Hotline);
    public sealed record AddQuoteLineRequest(string? Name, string? Unit, decimal Quantity, decimal UnitPrice, int WarrantyMonths);
    public sealed record QuoteSettingsRequest(decimal DiscountPercent, bool VatEnabled, decimal VatPercent, decimal DepositAmount, string? BankBin, string? BankAccountNumber);
    public sealed record BackupExportRequest(string? Passphrase);
}
