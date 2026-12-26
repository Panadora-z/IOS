namespace ThoCam.Core.Models;

public sealed class DiscoverySettings
{
    public bool EnableOnvifWsDiscovery { get; set; } = true;
    public bool EnableHikSadp { get; set; } = true;
    public bool EnableUniviewWs { get; set; } = true;
    public bool EnableTcpPortScan { get; set; } = true;
    public int ListenTimeoutMs { get; set; } = 1500;
    public List<int> ExtraPorts { get; set; } = [];
}

public sealed class AppSettings
{
    public string Locale { get; set; } = "vi"; // vi | en
    public bool IsDarkTheme { get; set; } = true;
    public bool EnablePcPrinterRepairTrade { get; set; } = false;
    public bool KeepScreenOnLiveView { get; set; } = true;
    public string CurrencyCode { get; set; } = "VND";
    public int QuoteSequenceNumber { get; set; } = 1;
    public ContractorProfile DefaultContractor { get; set; } = new();
    public DiscoverySettings Discovery { get; set; } = new();
    public DateTime? LastBackupAt { get; set; }
}

public sealed class BackupManifest
{
    public int SchemaVersion { get; set; } = 1;
    public string AppName { get; set; } = "Panadora";
    public string InstallId { get; set; } = "";
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public bool ContainsCameraPasswords { get; set; } = false;
    public Dictionary<string, string> FileSha256 { get; set; } = [];
}

public sealed record MergeSummary(
    int ProjectsAdded,
    int ProjectsMerged,
    int MaterialsMerged,
    int CombosMerged,
    bool HasTotalMismatchWarning,
    IReadOnlyList<string> Warnings
);
