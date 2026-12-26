using System.Text.Json;
using ThoCam.Core.Models;

namespace ThoCam.Core.Services.Storage;

public sealed class ProjectRepository
{
    public static readonly JsonSerializerOptions JsonOpts = new()
    {
        WriteIndented = true,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        PropertyNameCaseInsensitive = true
    };

    public string RootDirectory { get; }
    public string ProjectsDirectory => Path.Combine(RootDirectory, "projects");
    public string SettingsFilePath => Path.Combine(RootDirectory, "settings.json");
    public string MaterialsFilePath => Path.Combine(RootDirectory, "materials.json");
    public string CombosFilePath => Path.Combine(RootDirectory, "combos.json");
    public string IndexFilePath => Path.Combine(ProjectsDirectory, "_index.json");
    public string ActiveFilePath => Path.Combine(ProjectsDirectory, "_active.json");

    public ProjectRepository(string? rootDirectory = null)
    {
        RootDirectory = rootDirectory ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
            "Panadora");
        Directory.CreateDirectory(RootDirectory);
        Directory.CreateDirectory(ProjectsDirectory);
    }

    public AppSettings LoadSettings() => ReadWithBackupFallback<AppSettings>(SettingsFilePath) ?? new AppSettings();
    public void SaveSettings(AppSettings settings) => WriteAtomicWithBackup(SettingsFilePath, settings);

    public List<MaterialItem> LoadMaterials() => ReadWithBackupFallback<List<MaterialItem>>(MaterialsFilePath) ?? DefaultMaterials();
    public void SaveMaterials(List<MaterialItem> items) => WriteAtomicWithBackup(MaterialsFilePath, items);

    public List<MaterialCombo> LoadCombos() => ReadWithBackupFallback<List<MaterialCombo>>(CombosFilePath) ?? DefaultCombos();
    public void SaveCombos(List<MaterialCombo> combos) => WriteAtomicWithBackup(CombosFilePath, combos);

    public string? GetActiveProjectId()
    {
        var active = ReadWithBackupFallback<Dictionary<string, string>>(ActiveFilePath);
        return active is not null && active.TryGetValue("id", out var id) ? id : null;
    }

    public void SetActiveProjectId(string projectId) =>
        WriteAtomicWithBackup(ActiveFilePath, new Dictionary<string, string> { ["id"] = projectId });

    public List<ProjectIndexItem> LoadProjectIndex() => ReadWithBackupFallback<List<ProjectIndexItem>>(IndexFilePath) ?? [];

    public ProjectDocument? LoadProject(string projectId)
    {
        string safeId = SanitizeId(projectId);
        string path = Path.Combine(ProjectsDirectory, $"{safeId}.json");
        return ReadWithBackupFallback<ProjectDocument>(path);
    }

    public List<ProjectDocument> LoadAllProjects()
    {
        var list = new List<ProjectDocument>();
        foreach (var file in Directory.EnumerateFiles(ProjectsDirectory, "*.json"))
        {
            string name = Path.GetFileName(file);
            if (name.StartsWith('_')) continue;
            var doc = ReadWithBackupFallback<ProjectDocument>(file);
            if (doc is not null) list.Add(doc);
        }
        return list.OrderByDescending(p => p.UpdatedAt).ToList();
    }

    public void SaveProject(ProjectDocument project)
    {
        project.Id = SanitizeId(string.IsNullOrWhiteSpace(project.Id)
            ? DateTimeOffset.UtcNow.ToUnixTimeMilliseconds().ToString()
            : project.Id);
        project.UpdatedAt = DateTime.UtcNow;

        string path = Path.Combine(ProjectsDirectory, $"{project.Id}.json");
        WriteAtomicWithBackup(path, project);

        // Refresh _index.json
        var index = LoadProjectIndex();
        index.RemoveAll(x => x.Id == project.Id);
        index.Insert(0, new ProjectIndexItem
        {
            Id = project.Id,
            Name = project.Name,
            ClientName = project.ClientName,
            Phone = project.Phone,
            JobKind = project.JobKind,
            JobStatus = project.JobStatus,
            DeviceCount = project.Devices.Count,
            CameraCount = project.Pins.Count,
            CreatedAt = project.CreatedAt,
            UpdatedAt = project.UpdatedAt,
            WarrantyEnds = project.Warranties.Select(w => w.WarrantyEndsAt).ToList()
        });
        WriteAtomicWithBackup(IndexFilePath, index);
    }

    public void DeleteProject(string projectId)
    {
        string safeId = SanitizeId(projectId);
        string path = Path.Combine(ProjectsDirectory, $"{safeId}.json");
        if (File.Exists(path)) File.Delete(path);
        if (File.Exists(path + ".bak")) File.Delete(path + ".bak");

        var index = LoadProjectIndex();
        index.RemoveAll(x => x.Id == safeId);
        WriteAtomicWithBackup(IndexFilePath, index);
    }

    public ProjectDocument EnsureAtLeastOneProject()
    {
        var existing = LoadAllProjects();
        if (existing.Count > 0)
        {
            string? activeId = GetActiveProjectId();
            var match = existing.FirstOrDefault(p => p.Id == activeId) ?? existing[0];
            SetActiveProjectId(match.Id);
            return match;
        }

        var settings = LoadSettings();
        var fresh = new ProjectDocument
        {
            Name = "Dự án mẫu mới",
            Contractor = settings.DefaultContractor
        };
        SaveProject(fresh);
        SetActiveProjectId(fresh.Id);
        return fresh;
    }

    public static void WriteAtomicWithBackup<T>(string path, T value)
    {
        string? dir = Path.GetDirectoryName(path);
        if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);

        string json = JsonSerializer.Serialize(value, JsonOpts);
        string tmp = path + ".tmp";
        File.WriteAllText(tmp, json);

        if (File.Exists(path))
            File.Copy(path, path + ".bak", overwrite: true);

        File.Move(tmp, path, overwrite: true);
    }

    public static T? ReadWithBackupFallback<T>(string path)
    {
        foreach (var candidate in new[] { path, path + ".bak" })
        {
            if (!File.Exists(candidate)) continue;
            try
            {
                string json = File.ReadAllText(candidate);
                var obj = JsonSerializer.Deserialize<T>(json, JsonOpts);
                if (obj is not null) return obj;
            }
            catch
            {
                // Corrupt file; fall back to .bak
            }
        }
        return default;
    }

    private static readonly HashSet<string> WindowsReservedNames = new(StringComparer.OrdinalIgnoreCase)
    {
        "CON", "PRN", "AUX", "NUL",
        "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9",
        "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9"
    };

    public static string SanitizeId(string id)
    {
        string cleaned = new((id ?? "").Where(c => char.IsLetterOrDigit(c) || c is '-' or '_').ToArray());
        cleaned = cleaned.TrimStart('_');
        if (cleaned.Length > 64) cleaned = cleaned[..64];
        if (string.IsNullOrEmpty(cleaned))
            return DateTimeOffset.UtcNow.ToUnixTimeMilliseconds().ToString();
        if (WindowsReservedNames.Contains(cleaned))
            cleaned = "p_" + cleaned;
        return cleaned;
    }

    private static List<MaterialItem> DefaultMaterials() =>
    [
        new() { Sku = "CAM-2MP-IP", Name = "Camera IP 2MP hồng ngoại 30m PoE", Unit = "Cái", UnitPrice = 950_000, DefaultWarrantyMonths = 24, Category = "Camera" },
        new() { Sku = "CAM-4MP-IP", Name = "Camera IP 4MP ColorVu/FullColor PoE", Unit = "Cái", UnitPrice = 1_450_000, DefaultWarrantyMonths = 24, Category = "Camera" },
        new() { Sku = "NVR-8CH", Name = "Đầu ghi hình NVR 8 kênh 4K", Unit = "Cái", UnitPrice = 2_100_000, DefaultWarrantyMonths = 24, Category = "Đầu ghi" },
        new() { Sku = "HDD-2TB", Name = "Ổ cứng chuyên dụng camera 2TB", Unit = "Ổ", UnitPrice = 1_650_000, DefaultWarrantyMonths = 36, Category = "Lưu trữ" },
        new() { Sku = "SW-POE-8P", Name = "Switch PoE 8 cổng 802.3af/at", Unit = "Cái", UnitPrice = 1_150_000, DefaultWarrantyMonths = 24, Category = "Mạng" },
        new() { Sku = "CAB-CAT6", Name = "Dây mạng Cat6 đồng nguyên chất", Unit = "Mét", UnitPrice = 12_000, DefaultWarrantyMonths = 12, Category = "Phụ kiện" },
        new() { Sku = "LAB-INST", Name = "Nhân công lắp đặt & cấu hình 1 điểm camera", Unit = "Điểm", UnitPrice = 250_000, DefaultWarrantyMonths = 12, Category = "Nhân công" }
    ];

    private static List<MaterialCombo> DefaultCombos() =>
    [
        new()
        {
            Name = "Combo 4 Camera IP 2MP trọn gói",
            Items =
            [
                new() { Name = "Camera IP 2MP hồng ngoại 30m PoE", Unit = "Cái", Quantity = 4, UnitPrice = 950_000, WarrantyMonths = 24 },
                new() { Name = "Đầu ghi hình NVR 8 kênh 4K", Unit = "Cái", Quantity = 1, UnitPrice = 2_100_000, WarrantyMonths = 24 },
                new() { Name = "Ổ cứng chuyên dụng camera 2TB", Unit = "Ổ", Quantity = 1, UnitPrice = 1_650_000, WarrantyMonths = 36 },
                new() { Name = "Switch PoE 8 cổng 802.3af/at", Unit = "Cái", Quantity = 1, UnitPrice = 1_150_000, WarrantyMonths = 24 },
                new() { Name = "Nhân công lắp đặt & cấu hình 1 điểm camera", Unit = "Điểm", Quantity = 4, UnitPrice = 250_000, WarrantyMonths = 12 }
            ]
        }
    ];
}
