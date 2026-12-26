using ThoCam.Core.Models;
using ThoCam.Core.Services.Catalog;
using ThoCam.Core.Services.Network;
using ThoCam.Core.Services.Protocols;
using ThoCam.Core.Services.Storage;

namespace ThoCam.App;

public sealed class AppServices
{
    public ProjectRepository Repository { get; }
    public DiagnosticLogService Logger { get; }
    public SecureSecretStore SecretStore { get; }
    public NetworkInterfaceService NicService { get; }
    public ArpAndOuiService ArpOui { get; }
    public VendorFingerprintService Fingerprinter { get; }
    public LanDiscoveryService Discovery { get; }
    public NetworkDiagnosticService Diagnostics { get; }
    public OnvifClientService Onvif { get; }
    public CameraHttpProtocolService CameraHttp { get; }
    public OfflineCatalogService Catalog { get; }
    public BackupMergeService BackupMerge { get; }

    public AppSettings Settings { get; set; }
    public ProjectDocument ActiveProject { get; set; }
    public List<DiscoveredDevice> LastScannedDevices { get; set; } = [];

    public event Action? ActiveProjectChanged;
    public event Action? SettingsChanged;

    public AppServices()
    {
        Repository = new ProjectRepository();
        Logger = new DiagnosticLogService(Repository.RootDirectory);
        SecretStore = new SecureSecretStore(Repository.RootDirectory);
        NicService = new NetworkInterfaceService();
        ArpOui = new ArpAndOuiService();
        Fingerprinter = new VendorFingerprintService();
        Discovery = new LanDiscoveryService(ArpOui, Fingerprinter);
        Diagnostics = new NetworkDiagnosticService();
        Onvif = new OnvifClientService();
        CameraHttp = new CameraHttpProtocolService();
        Catalog = new OfflineCatalogService();
        BackupMerge = new BackupMergeService();

        Settings = Repository.LoadSettings();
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

    public void SaveSettings()
    {
        Repository.SaveSettings(Settings);
        SettingsChanged?.Invoke();
    }
}
