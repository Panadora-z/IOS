using ThoCam.Core.Models;
using ThoCam.Core.Services.Catalog;
using ThoCam.Core.Services.Network;
using ThoCam.Core.Services.Protocols;
using ThoCam.Core.Services.Storage;

namespace ThoCam.Mobile.Services;

public sealed class MauiSecureSecretStore : ISecretStore
{
    public void SetSecret(string key, string value) =>
        SecureStorage.Default.SetAsync(key, value).GetAwaiter().GetResult();

    public string? GetSecret(string key) =>
        SecureStorage.Default.GetAsync(key).GetAwaiter().GetResult();

    public void RemoveSecret(string key) =>
        SecureStorage.Default.Remove(key);
}

public sealed class MobileServices
{
    public ProjectRepository Repository { get; }
    public DiagnosticLogService Logger { get; }
    public ISecretStore SecretStore { get; }
    public NetworkInterfaceService NicService { get; }
    public ArpAndOuiService ArpOui { get; }
    public VendorFingerprintService Fingerprinter { get; }
    public LanDiscoveryService Discovery { get; }
    public NetworkDiagnosticService Diagnostics { get; }
    public OnvifClientService Onvif { get; }
    public CameraHttpProtocolService CameraHttp { get; }
    public OfflineCatalogService Catalog { get; }
    public BackupMergeService BackupMerge { get; }

    public ProjectDocument ActiveProject { get; set; }
    public event Action? ActiveProjectChanged;

    public MobileServices()
    {
        string dataRoot = Path.Combine(FileSystem.AppDataDirectory, "Panadora");
        Repository = new ProjectRepository(dataRoot);
        Logger = new DiagnosticLogService(dataRoot);
        SecretStore = new MauiSecureSecretStore();
        NicService = new NetworkInterfaceService();
        ArpOui = new ArpAndOuiService();
        Fingerprinter = new VendorFingerprintService();
        Discovery = new LanDiscoveryService(ArpOui, Fingerprinter);
        Diagnostics = new NetworkDiagnosticService();
        Onvif = new OnvifClientService();
        CameraHttp = new CameraHttpProtocolService();
        Catalog = new OfflineCatalogService();
        BackupMerge = new BackupMergeService();

        ActiveProject = Repository.EnsureAtLeastOneProject();
    }

    public void SaveActiveProject()
    {
        Repository.SaveProject(ActiveProject);
        Repository.SetActiveProjectId(ActiveProject.Id);
        ActiveProjectChanged?.Invoke();
    }

    public void SwitchProject(ProjectDocument doc)
    {
        ActiveProject = doc;
        Repository.SetActiveProjectId(doc.Id);
        ActiveProjectChanged?.Invoke();
    }
}
