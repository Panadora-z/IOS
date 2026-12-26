using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using ThoCam.Core.Models;
using ThoCam.Core.Services.Documents;

namespace ThoCam.Core.Services.Storage;

public sealed class BackupMergeService
{
    private static readonly byte[] EncryptedMagic = "THOCAMENC1"u8.ToArray();
    public const long MaxArchiveBytes = 50L * 1024 * 1024;
    public const int MaxZipEntries = 500;
    public const long MaxEntryBytes = 20L * 1024 * 1024;
    public const long MaxTotalDecompressedBytes = 50L * 1024 * 1024;

    public static bool IsSafeLocalFilePath(string? path)
    {
        if (string.IsNullOrWhiteSpace(path)) return false;
        string p = path.Trim();
        if (p.StartsWith(@"\\", StringComparison.Ordinal) || p.StartsWith("//", StringComparison.Ordinal))
            return false;
        if (!Path.IsPathFullyQualified(p)) return false;
        if (!Uri.TryCreate(p, UriKind.Absolute, out var uri)) return false;
        return uri.IsFile && !uri.IsUnc;
    }

    public void ExportBackup(ProjectRepository repo, string destinationPath, string? passphrase = null)
    {
        using var zipStream = new MemoryStream();
        var manifest = new BackupManifest
        {
            InstallId = Environment.MachineName,
            CreatedAt = DateTime.UtcNow,
            ContainsCameraPasswords = false
        };

        using (var zip = new ZipArchive(zipStream, ZipArchiveMode.Create, leaveOpen: true))
        {
            void AddJson(string entryName, object data)
            {
                byte[] bytes = Encoding.UTF8.GetBytes(JsonSerializer.Serialize(data, ProjectRepository.JsonOpts));
                manifest.FileSha256[entryName] = Convert.ToHexString(SHA256.HashData(bytes)).ToLowerInvariant();
                var entry = zip.CreateEntry(entryName, CompressionLevel.Optimal);
                using var s = entry.Open();
                s.Write(bytes, 0, bytes.Length);
            }

            AddJson("settings.json", repo.LoadSettings());
            AddJson("materials.json", repo.LoadMaterials());
            AddJson("combos.json", repo.LoadCombos());

            foreach (var proj in repo.LoadAllProjects())
            {
                AddJson($"projects/{proj.Id}.json", proj);
            }

            byte[] manifestBytes = Encoding.UTF8.GetBytes(JsonSerializer.Serialize(manifest, ProjectRepository.JsonOpts));
            var mEntry = zip.CreateEntry("manifest.json", CompressionLevel.Optimal);
            using var ms = mEntry.Open();
            ms.Write(manifestBytes, 0, manifestBytes.Length);
        }

        byte[] rawBytes = zipStream.ToArray();
        if (!string.IsNullOrEmpty(passphrase))
            rawBytes = EncryptPayload(rawBytes, passphrase);

        string? dir = Path.GetDirectoryName(destinationPath);
        if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
        File.WriteAllBytes(destinationPath, rawBytes);
    }

    public MergeSummary ImportAndMergeBackup(ProjectRepository repo, string archivePath, string? passphrase = null)
    {
        if (!File.Exists(archivePath))
            throw new FileNotFoundException("Không tìm thấy tệp sao lưu.", archivePath);

        var fileInfo = new FileInfo(archivePath);
        if (fileInfo.Length > MaxArchiveBytes)
            throw new InvalidDataException($"Tệp sao lưu vượt quá giới hạn dung lượng cho phép ({MaxArchiveBytes / (1024 * 1024)} MB).");

        byte[] raw = File.ReadAllBytes(archivePath);
        if (raw.Length >= EncryptedMagic.Length && raw.AsSpan(0, EncryptedMagic.Length).SequenceEqual(EncryptedMagic))
        {
            if (string.IsNullOrEmpty(passphrase))
                throw new InvalidOperationException("Tệp sao lưu này được mã hóa — vui lòng nhập mật khẩu.");
            raw = DecryptPayload(raw, passphrase);
        }

        var warnings = new List<string>();
        int projectsAdded = 0, projectsMerged = 0, materialsMerged = 0, combosMerged = 0;
        bool anyTotalMismatch = false;

        using var ms = new MemoryStream(raw);
        using var zip = new ZipArchive(ms, ZipArchiveMode.Read);

        if (zip.Entries.Count > MaxZipEntries)
            throw new InvalidDataException($"Tệp sao lưu chứa quá nhiều mục ({zip.Entries.Count} > {MaxZipEntries}).");

        // Validate every entry path against directory traversal before reading anything
        foreach (var entry in zip.Entries)
        {
            string norm = entry.FullName.Replace('\\', '/');
            if (norm.StartsWith('/') || norm.Contains("..") || Path.IsPathRooted(norm))
                throw new InvalidDataException($"Đường dẫn không hợp lệ trong tệp sao lưu: '{entry.FullName}'.");
        }

        long totalReadBytes = 0;
        var manifestEntry = zip.GetEntry("manifest.json")
            ?? throw new InvalidDataException("Tệp sao lưu không hợp lệ (thiếu manifest.json).");
        var manifest = JsonSerializer.Deserialize<BackupManifest>(ReadEntryString(manifestEntry, ref totalReadBytes), ProjectRepository.JsonOpts)
            ?? throw new InvalidDataException("manifest.json bị hỏng.");

        // Ensure every non-directory entry (except manifest.json) is declared in manifest.FileSha256
        foreach (var entry in zip.Entries)
        {
            string norm = entry.FullName.Replace('\\', '/');
            if (norm.EndsWith('/') || string.Equals(norm, "manifest.json", StringComparison.OrdinalIgnoreCase))
                continue;
            if (!manifest.FileSha256.ContainsKey(entry.FullName) && !manifest.FileSha256.ContainsKey(norm))
                throw new InvalidDataException($"Tệp '{entry.FullName}' không được khai báo trong manifest.json.");
        }

        // Verify SHA-256 integrity of every declared file (with bounded decompression)
        var verifiedEntries = new Dictionary<string, byte[]>(StringComparer.OrdinalIgnoreCase);
        foreach (var (path, expectedHash) in manifest.FileSha256)
        {
            var e = zip.GetEntry(path) ?? throw new InvalidDataException($"Thiếu tệp '{path}' trong bản sao lưu.");
            byte[] data = ReadEntryBytes(e, ref totalReadBytes);
            string actual = Convert.ToHexString(SHA256.HashData(data)).ToLowerInvariant();
            if (!string.Equals(actual, expectedHash, StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException($"Kiểm tra toàn vẹn SHA-256 thất bại tại '{path}'.");
            verifiedEntries[path.Replace('\\', '/')] = data;
        }

        // Merge materials
        if (verifiedEntries.TryGetValue("materials.json", out var matBytes))
        {
            var incoming = JsonSerializer.Deserialize<List<MaterialItem>>(Encoding.UTF8.GetString(matBytes), ProjectRepository.JsonOpts) ?? [];
            var current = repo.LoadMaterials();
            var existingIds = current.Select(m => m.Id).ToHashSet();
            foreach (var m in incoming.Where(m => !existingIds.Contains(m.Id)))
            {
                current.Add(m);
                materialsMerged++;
            }
            if (materialsMerged > 0) repo.SaveMaterials(current);
        }

        // Merge combos
        if (verifiedEntries.TryGetValue("combos.json", out var comboBytes))
        {
            var incoming = JsonSerializer.Deserialize<List<MaterialCombo>>(Encoding.UTF8.GetString(comboBytes), ProjectRepository.JsonOpts) ?? [];
            var current = repo.LoadCombos();
            var existingIds = current.Select(c => c.Id).ToHashSet();
            foreach (var c in incoming.Where(c => !existingIds.Contains(c.Id)))
            {
                current.Add(c);
                combosMerged++;
            }
            if (combosMerged > 0) repo.SaveCombos(current);
        }

        // Merge projects (preserving deleted quote line tombstones & flagging total mismatch)
        foreach (var (entryPath, projBytes) in verifiedEntries.Where(kv => kv.Key.StartsWith("projects/", StringComparison.OrdinalIgnoreCase) && kv.Key.EndsWith(".json", StringComparison.OrdinalIgnoreCase)))
        {
            var incoming = JsonSerializer.Deserialize<ProjectDocument>(Encoding.UTF8.GetString(projBytes), ProjectRepository.JsonOpts);
            if (incoming is null) continue;

            // Strip unsafe/UNC floorplan image paths to prevent SMB/NTLM leakage
            foreach (var fl in incoming.Floors)
            {
                if (!string.IsNullOrWhiteSpace(fl.ImagePath) && !IsSafeLocalFilePath(fl.ImagePath))
                    fl.ImagePath = null;
            }

            var local = repo.LoadProject(incoming.Id);
            if (local is null)
            {
                repo.SaveProject(incoming);
                projectsAdded++;
            }
            else
            {
                var (merged, mismatch, warnMsg) = MergeProject(local, incoming);
                if (mismatch)
                {
                    anyTotalMismatch = true;
                    warnings.Add(warnMsg);
                }
                repo.SaveProject(merged);
                projectsMerged++;
            }
        }

        return new MergeSummary(projectsAdded, projectsMerged, materialsMerged, combosMerged, anyTotalMismatch, warnings);
    }

    public static (ProjectDocument Merged, bool TotalMismatch, string Warning) MergeProject(ProjectDocument local, ProjectDocument remote)
    {
        decimal localTotal = QuoteService.ComputeTotals(local.Quote).GrandTotal;
        decimal remoteTotal = QuoteService.ComputeTotals(remote.Quote).GrandTotal;

        var merged = local.UpdatedAt >= remote.UpdatedAt ? local : remote;
        var other = ReferenceEquals(merged, local) ? remote : local;

        // Merge quote lines by ID keeping latest UpdatedAt and preserving tombstones (IsDeleted = true wins if newer or cleared)
        var byId = new Dictionary<string, QuoteLineItem>(StringComparer.OrdinalIgnoreCase);
        foreach (var line in local.Quote.Lines.Concat(remote.Quote.Lines))
        {
            if (!byId.TryGetValue(line.Id, out var existing))
            {
                byId[line.Id] = line;
            }
            else if (line.IsDeleted && !existing.IsDeleted && line.UpdatedAt >= existing.UpdatedAt)
            {
                byId[line.Id] = line;
            }
            else if (!existing.IsDeleted && line.UpdatedAt > existing.UpdatedAt)
            {
                byId[line.Id] = line;
            }
        }
        merged.Quote.Lines = byId.Values.ToList();

        // Preserve explicit clear flags for discount / VAT / deposit
        if (local.Quote.DiscountCleared || remote.Quote.DiscountCleared)
        {
            merged.Quote.DiscountCleared = true;
            merged.Quote.DiscountAmount = 0;
            merged.Quote.DiscountPercent = 0;
        }
        if (local.Quote.VatCleared || remote.Quote.VatCleared)
        {
            merged.Quote.VatCleared = true;
            merged.Quote.VatEnabled = false;
        }
        if (local.Quote.DepositCleared || remote.Quote.DepositCleared)
        {
            merged.Quote.DepositCleared = true;
            merged.Quote.DepositAmount = 0;
        }

        // Union streamChecks, ipChanges, wifiSpots, devices by ID/IP
        var knownDevIps = merged.Devices.Select(d => d.IpAddress).ToHashSet(StringComparer.OrdinalIgnoreCase);
        foreach (var d in other.Devices.Where(d => !knownDevIps.Contains(d.IpAddress))) merged.Devices.Add(d);

        var knownChecks = merged.StreamChecks.Select(s => s.Id).ToHashSet();
        foreach (var s in other.StreamChecks.Where(s => !knownChecks.Contains(s.Id))) merged.StreamChecks.Add(s);

        var knownIpLogs = merged.IpChanges.Select(x => x.Id).ToHashSet();
        foreach (var x in other.IpChanges.Where(x => !knownIpLogs.Contains(x.Id))) merged.IpChanges.Add(x);

        var knownWifi = merged.WifiSpots.Select(w => w.Id).ToHashSet();
        foreach (var w in other.WifiSpots.Where(w => !knownWifi.Contains(w.Id))) merged.WifiSpots.Add(w);

        decimal mergedTotal = QuoteService.ComputeTotals(merged.Quote).GrandTotal;

        // Preserve local payment/bank details if already set locally (prevent silent VietQR hijack via backup merge)
        bool bankConflict = !string.IsNullOrWhiteSpace(local.Contractor.BankAccountNumber) &&
                            !string.IsNullOrWhiteSpace(remote.Contractor.BankAccountNumber) &&
                            (!string.Equals(local.Contractor.BankAccountNumber, remote.Contractor.BankAccountNumber, StringComparison.OrdinalIgnoreCase) ||
                             !string.Equals(local.Contractor.BankBin, remote.Contractor.BankBin, StringComparison.OrdinalIgnoreCase));
        if (!string.IsNullOrWhiteSpace(local.Contractor.BankAccountNumber))
        {
            merged.Contractor.BankBin = local.Contractor.BankBin;
            merged.Contractor.BankAccountNumber = local.Contractor.BankAccountNumber;
            merged.Contractor.BankAccountName = local.Contractor.BankAccountName;
        }

        bool totalChanged = mergedTotal != localTotal;
        bool mismatch = totalChanged || bankConflict;
        string warning = "";
        if (mismatch)
        {
            var notes = new List<string>();
            if (totalChanged)
                notes.Add($"Tổng tiền dự án '{merged.Name}' đã thay đổi sau khi gộp ({localTotal:N0} → {mergedTotal:N0} VND; bản nhập: {remoteTotal:N0} VND).");
            if (bankConflict)
                notes.Add($"Phát hiện khác biệt số tài khoản ngân hàng VietQR trong bản sao lưu (đã giữ nguyên STK cục bộ '{local.Contractor.BankAccountNumber}').");
            warning = string.Join(" ", notes) + " Vui lòng kiểm tra lại báo giá.";
            merged.MergeTotalMismatchWarning = true;
            merged.MergeWarningDetail = warning;
        }

        return (merged, mismatch, warning);
    }

    private static byte[] EncryptPayload(byte[] plaintext, string passphrase)
    {
        byte[] salt = RandomNumberGenerator.GetBytes(16);
        byte[] nonce = RandomNumberGenerator.GetBytes(12);
        byte[] key = Rfc2898DeriveBytes.Pbkdf2(passphrase, salt, 100_000, HashAlgorithmName.SHA256, 32);
        byte[] cipher = new byte[plaintext.Length];
        byte[] tag = new byte[16];

        try
        {
            using var aes = new AesGcm(key, 16);
            aes.Encrypt(nonce, plaintext, cipher, tag);
        }
        finally
        {
            CryptographicOperations.ZeroMemory(key);
        }

        using var ms = new MemoryStream();
        ms.Write(EncryptedMagic);
        ms.Write(salt);
        ms.Write(nonce);
        ms.Write(tag);
        ms.Write(cipher);
        return ms.ToArray();
    }

    private static byte[] DecryptPayload(byte[] blob, string passphrase)
    {
        int headerLen = EncryptedMagic.Length + 16 + 12 + 16;
        if (blob.Length < headerLen)
            throw new InvalidDataException("Tệp sao lưu mã hóa bị cắt cụt.");

        var span = blob.AsSpan();
        int offset = EncryptedMagic.Length;
        byte[] salt = span.Slice(offset, 16).ToArray(); offset += 16;
        byte[] nonce = span.Slice(offset, 12).ToArray(); offset += 12;
        byte[] tag = span.Slice(offset, 16).ToArray(); offset += 16;
        byte[] cipher = span.Slice(offset).ToArray();

        byte[] key = Rfc2898DeriveBytes.Pbkdf2(passphrase, salt, 100_000, HashAlgorithmName.SHA256, 32);
        byte[] plain = new byte[cipher.Length];
        try
        {
            using var aes = new AesGcm(key, 16);
            aes.Decrypt(nonce, cipher, tag, plain);
            return plain;
        }
        catch (CryptographicException)
        {
            CryptographicOperations.ZeroMemory(plain);
            throw new UnauthorizedAccessException("Mật khẩu giải mã bản sao lưu không đúng hoặc tệp đã bị thay đổi.");
        }
        finally
        {
            CryptographicOperations.ZeroMemory(key);
        }
    }

    private static byte[] ReadEntryBytes(ZipArchiveEntry entry, ref long totalReadBytes)
    {
        using var s = entry.Open();
        using var ms = new MemoryStream();
        byte[] buf = new byte[8192];
        long entryBytes = 0;
        int n;
        while ((n = s.Read(buf, 0, buf.Length)) > 0)
        {
            entryBytes += n;
            totalReadBytes += n;
            if (entryBytes > MaxEntryBytes || totalReadBytes > MaxTotalDecompressedBytes)
                throw new InvalidDataException($"Dữ liệu giải nén trong tệp sao lưu vượt quá giới hạn an toàn ({MaxTotalDecompressedBytes / (1024 * 1024)} MB).");
            ms.Write(buf, 0, n);
        }
        return ms.ToArray();
    }

    private static string ReadEntryString(ZipArchiveEntry entry, ref long totalReadBytes) =>
        Encoding.UTF8.GetString(ReadEntryBytes(entry, ref totalReadBytes));
}
