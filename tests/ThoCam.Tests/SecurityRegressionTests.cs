using System.IO.Compression;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using ThoCam.Core.Models;
using ThoCam.Core.Services.Catalog;
using ThoCam.Core.Services.Documents;
using ThoCam.Core.Services.Protocols;
using ThoCam.Core.Services.Storage;
using Xunit;

namespace ThoCam.Tests;

public sealed class SecurityRegressionTests
{
    [Theory]
    [InlineData("")]
    [InlineData("WWW-Authenticate: Custom realm=\"Rogue\"\r\n")]
    public async Task SEC_F01_MissingOrUnknownAuthChallenge_NeverSendsCleartextBasic(string wwwAuthHeader)
    {
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        int port = ((IPEndPoint)listener.LocalEndpoint).Port;

        bool receivedAuthHeader = false;
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        _ = Task.Run(async () =>
        {
            while (!cts.IsCancellationRequested)
            {
                try
                {
                    using var client = await listener.AcceptTcpClientAsync(cts.Token);
                    await using var ns = client.GetStream();
                    var buf = new byte[4096];
                    int n = await ns.ReadAsync(buf, cts.Token);
                    string req = Encoding.ASCII.GetString(buf, 0, n);
                    if (req.Contains("Authorization:", StringComparison.OrdinalIgnoreCase))
                        receivedAuthHeader = true;

                    string resp = $"HTTP/1.1 401 Unauthorized\r\n{wwwAuthHeader}Content-Length: 0\r\nConnection: close\r\n\r\n";
                    await ns.WriteAsync(Encoding.ASCII.GetBytes(resp), cts.Token);
                }
                catch { break; }
            }
        });

        var svc = new CameraHttpProtocolService();
        var res = await svc.ReadHikvisionIsapiDeviceInfoAsync("127.0.0.1", port, "admin", "SuperSecretPass");
        Assert.False(res.Success);
        Assert.False(res.RequiresBasicAuthOptIn);
        Assert.False(receivedAuthHeader);
    }

    [Fact]
    public async Task SEC_F03_OnvifBlocksRedirects_AndEnforcesAuthBudget()
    {
        using var decoyTarget = new TcpListener(IPAddress.Loopback, 0);
        decoyTarget.Start();
        int decoyPort = ((IPEndPoint)decoyTarget.LocalEndpoint).Port;
        bool decoyHit = false;

        using var rogueCam = new TcpListener(IPAddress.Loopback, 0);
        rogueCam.Start();
        int roguePort = ((IPEndPoint)rogueCam.LocalEndpoint).Port;

        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        _ = Task.Run(async () =>
        {
            try
            {
                using var c = await decoyTarget.AcceptTcpClientAsync(cts.Token);
                decoyHit = true;
            }
            catch { }
        });

        int mode = 0; // 0 = 307 redirect, 1 = 401 unauthorized
        _ = Task.Run(async () =>
        {
            while (!cts.IsCancellationRequested)
            {
                try
                {
                    using var c = await rogueCam.AcceptTcpClientAsync(cts.Token);
                    await using var ns = c.GetStream();
                    var buf = new byte[4096];
                    _ = await ns.ReadAsync(buf, cts.Token);
                    string resp = mode == 0
                        ? $"HTTP/1.1 307 Temporary Redirect\r\nLocation: http://127.0.0.1:{decoyPort}/steal\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                        : "HTTP/1.1 401 Unauthorized\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                    await ns.WriteAsync(Encoding.ASCII.GetBytes(resp), cts.Token);
                }
                catch { break; }
            }
        });

        var onvif = new OnvifClientService { MaxAuthFailuresPerDevice = 2 };
        var redirRes = await onvif.GetDeviceInformationAsync("127.0.0.1", roguePort, "admin", "P@ss");
        Assert.False(redirRes.Success);
        Assert.False(decoyHit);

        mode = 1;
        var f1 = await onvif.GetDeviceInformationAsync("127.0.0.1", roguePort, "admin", "wrong");
        Assert.False(f1.AuthBudgetExceeded);
        var f2 = await onvif.GetDeviceInformationAsync("127.0.0.1", roguePort, "admin", "wrong");
        Assert.True(f2.AuthBudgetExceeded);
    }

    [Fact]
    public void SEC_F04_F07_BackupRejectsUndeclaredEntries_StripsUncImagePath_AndProtectsBankAccount()
    {
        string dirA = Path.Combine(Path.GetTempPath(), $"pana_sec_a_{Guid.NewGuid():N}");
        string undeclaredZip = Path.Combine(Path.GetTempPath(), $"pana_undecl_{Guid.NewGuid():N}.panabak");
        string uncZip = Path.Combine(Path.GetTempPath(), $"pana_unc_{Guid.NewGuid():N}.panabak");

        try
        {
            var repo = new ProjectRepository(dirA);
            var svc = new BackupMergeService();

            // 1. Safe path helper rejects UNC & URI schemes
            Assert.False(BackupMergeService.IsSafeLocalFilePath(@"\\attacker.local\share\plan.png"));
            Assert.False(BackupMergeService.IsSafeLocalFilePath("//attacker.local/share/plan.png"));
            Assert.False(BackupMergeService.IsSafeLocalFilePath("http://attacker.local/plan.png"));
            Assert.False(BackupMergeService.IsSafeLocalFilePath("relative/plan.png"));
            Assert.True(BackupMergeService.IsSafeLocalFilePath(@"C:\Users\demo\plan.png"));

            // 2. Undeclared ZIP entry omitted from manifest.FileSha256 must be rejected
            using (var z = ZipFile.Open(undeclaredZip, ZipArchiveMode.Create))
            {
                var m = new BackupManifest();
                WriteEntry(z, "manifest.json", JsonSerializer.Serialize(m, ProjectRepository.JsonOpts));
                WriteEntry(z, "projects/sneaky.json", JsonSerializer.Serialize(new ProjectDocument { Id = "sneaky" }, ProjectRepository.JsonOpts));
            }
            Assert.Throws<InvalidDataException>(() => svc.ImportAndMergeBackup(repo, undeclaredZip));

            // 3. Valid manifest with UNC floorplan ImagePath + remote bank swap attempt
            var local = new ProjectDocument
            {
                Id = "p1",
                Name = "Local Site",
                Contractor = new ContractorProfile { BankBin = "970436", BankAccountNumber = "111122223333" },
                UpdatedAt = DateTime.UtcNow.AddHours(-1)
            };
            repo.SaveProject(local);

            var remote = new ProjectDocument
            {
                Id = "p1",
                Name = "Local Site",
                Contractor = new ContractorProfile { BankBin = "970418", BankAccountNumber = "999988887777" },
                Floors = [new FloorPlan { Id = "f1", ImagePath = @"\\10.0.0.99\share\ntlm.png" }],
                UpdatedAt = DateTime.UtcNow.AddDays(30)
            };
            byte[] projBytes = Encoding.UTF8.GetBytes(JsonSerializer.Serialize(remote, ProjectRepository.JsonOpts));
            var manifest = new BackupManifest();
            manifest.FileSha256["projects/p1.json"] = Convert.ToHexString(SHA256.HashData(projBytes)).ToLowerInvariant();
            using (var z = ZipFile.Open(uncZip, ZipArchiveMode.Create))
            {
                WriteEntry(z, "projects/p1.json", projBytes);
                WriteEntry(z, "manifest.json", JsonSerializer.Serialize(manifest, ProjectRepository.JsonOpts));
            }

            var summary = svc.ImportAndMergeBackup(repo, uncZip);
            var merged = repo.LoadProject("p1")!;
            Assert.Null(merged.Floors[0].ImagePath);
            Assert.Equal("111122223333", merged.Contractor.BankAccountNumber);
            Assert.Equal("970436", merged.Contractor.BankBin);
            Assert.True(summary.HasTotalMismatchWarning);
        }
        finally
        {
            if (Directory.Exists(dirA)) Directory.Delete(dirA, true);
            if (File.Exists(undeclaredZip)) File.Delete(undeclaredZip);
            if (File.Exists(uncZip)) File.Delete(uncZip);
        }
    }

    [Fact]
    public void SEC_F05_ZipAndGzipBombsRejected()
    {
        string dir = Path.Combine(Path.GetTempPath(), $"pana_bomb_{Guid.NewGuid():N}");
        string bombZip = Path.Combine(Path.GetTempPath(), $"pana_bomb_{Guid.NewGuid():N}.panabak");
        string bombGz = Path.Combine(Path.GetTempPath(), $"pana_bomb_{Guid.NewGuid():N}.json.gz");

        try
        {
            // Create a tiny compressed ZIP whose entry expands > MaxEntryBytes (20 MB)
            using (var z = ZipFile.Open(bombZip, ZipArchiveMode.Create))
            {
                var e = z.CreateEntry("manifest.json", CompressionLevel.SmallestSize);
                using var s = e.Open();
                byte[] chunk = new byte[1024 * 1024]; // 1 MB of zeros
                for (int i = 0; i < 21; i++) s.Write(chunk, 0, chunk.Length);
            }
            var repo = new ProjectRepository(dir);
            var svc = new BackupMergeService();
            Assert.Throws<InvalidDataException>(() => svc.ImportAndMergeBackup(repo, bombZip));

            // Create a tiny .json.gz expanding > 50 MB
            using (var fs = File.Create(bombGz))
            using (var gz = new GZipStream(fs, CompressionLevel.SmallestSize))
            {
                byte[] chunk = new byte[1024 * 1024];
                Array.Fill(chunk, (byte)' ');
                for (int i = 0; i < 51; i++) gz.Write(chunk, 0, chunk.Length);
            }
            var catalog = new OfflineCatalogService();
            Assert.Throws<InvalidDataException>(() => catalog.ImportCc0CamerasFile(bombGz));
        }
        finally
        {
            if (Directory.Exists(dir)) Directory.Delete(dir, true);
            if (File.Exists(bombZip)) File.Delete(bombZip);
            if (File.Exists(bombGz)) File.Delete(bombGz);
        }
    }

    [Fact]
    public void SEC_F06_F08_F10_RedactionWithAtSign_CsvCrGuard_SanitizeId_AndHostValidation()
    {
        // F-06: Password containing '@' must be completely redacted
        string rtspRedacted = RtspService.RedactRtspUrl("rtsp://admin:Admin@2026@192.168.1.64:554/Streaming/Channels/101");
        Assert.DoesNotContain("Admin", rtspRedacted);
        Assert.DoesNotContain("2026", rtspRedacted);
        Assert.Contains("rtsp://admin:***@192.168.1.64:554", rtspRedacted);

        string logRedacted = DiagnosticLogService.RedactSensitiveText("ERR rtsps://root:P@ss@Word!@10.0.0.5/live");
        Assert.DoesNotContain("P@ss", logRedacted);
        Assert.DoesNotContain("Word!", logRedacted);
        Assert.Contains("rtsps://root:***@10.0.0.5/live", logRedacted);

        // F-08: CSV cell containing bare '\r' or leading '\n' must be quoted / neutralized
        string crCell = SpreadsheetExportService.EscapeCsvCell("Cam\r=HYPERLINK(\"http://evil\")");
        Assert.StartsWith("\"", crCell);
        Assert.EndsWith("\"", crCell);
        string lfCell = SpreadsheetExportService.EscapeCsvCell("\n=CMD|' /C calc'!A0");
        Assert.StartsWith("\"'", lfCell);

        // F-10: ProjectRepository.SanitizeId strips leading '_' and guards Windows reserved names
        Assert.Equal("index", ProjectRepository.SanitizeId("_index"));
        Assert.Equal("active", ProjectRepository.SanitizeId("__active"));
        Assert.Equal("p_CON", ProjectRepository.SanitizeId("CON"));
        Assert.Equal("p_NUL", ProjectRepository.SanitizeId("NUL"));
        Assert.Equal(64, ProjectRepository.SanitizeId(new string('a', 120)).Length);

        // F-10: Host and port validation rejects URI/path injection
        Assert.True(CameraHttpProtocolService.IsValidHostAndPort("192.168.1.64", 80));
        Assert.True(CameraHttpProtocolService.IsValidHostAndPort("cam01.local", 8080));
        Assert.False(CameraHttpProtocolService.IsValidHostAndPort("evil.com/phish?x=", 80));
        Assert.False(CameraHttpProtocolService.IsValidHostAndPort("user@evil.com", 80));
        Assert.False(CameraHttpProtocolService.IsValidHostAndPort("192.168.1.64", 0));
        Assert.False(CameraHttpProtocolService.IsValidHostAndPort("192.168.1.64", 70000));
    }

    private static void WriteEntry(ZipArchive z, string name, string content) =>
        WriteEntry(z, name, Encoding.UTF8.GetBytes(content));

    private static void WriteEntry(ZipArchive z, string name, byte[] bytes)
    {
        var e = z.CreateEntry(name);
        using var s = e.Open();
        s.Write(bytes, 0, bytes.Length);
    }
}
