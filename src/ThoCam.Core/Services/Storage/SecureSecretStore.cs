using System.Runtime.Versioning;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace ThoCam.Core.Services.Storage;

/// <summary>
/// Stores local device credentials protected with Windows DPAPI (CurrentUser scope).
/// Never exported into project JSON or backup archives.
/// </summary>
[SupportedOSPlatform("windows")]
public sealed class SecureSecretStore : ISecretStore
{
    private readonly string _filePath;
    private static readonly byte[] Entropy = "Panadora.DPAPI.v1"u8.ToArray();

    public SecureSecretStore(string rootDirectory)
    {
        Directory.CreateDirectory(rootDirectory);
        _filePath = Path.Combine(rootDirectory, "secrets.dpapi.dat");
    }

    public void SetSecret(string key, string value)
    {
        var map = LoadMap();
        map[key] = value;
        SaveMap(map);
    }

    public string? GetSecret(string key)
    {
        var map = LoadMap();
        return map.TryGetValue(key, out var v) ? v : null;
    }

    public void RemoveSecret(string key)
    {
        var map = LoadMap();
        if (map.Remove(key)) SaveMap(map);
    }

    private Dictionary<string, string> LoadMap()
    {
        if (!File.Exists(_filePath)) return new(StringComparer.OrdinalIgnoreCase);
        try
        {
            byte[] protectedBytes = File.ReadAllBytes(_filePath);
            byte[] plainBytes = ProtectedData.Unprotect(protectedBytes, Entropy, DataProtectionScope.CurrentUser);
            return JsonSerializer.Deserialize<Dictionary<string, string>>(plainBytes) ?? new(StringComparer.OrdinalIgnoreCase);
        }
        catch
        {
            return new(StringComparer.OrdinalIgnoreCase);
        }
    }

    private void SaveMap(Dictionary<string, string> map)
    {
        byte[] plainBytes = Encoding.UTF8.GetBytes(JsonSerializer.Serialize(map));
        try
        {
            byte[] protectedBytes = ProtectedData.Protect(plainBytes, Entropy, DataProtectionScope.CurrentUser);
            string tmp = _filePath + ".tmp";
            File.WriteAllBytes(tmp, protectedBytes);
            File.Move(tmp, _filePath, overwrite: true);
        }
        finally
        {
            CryptographicOperations.ZeroMemory(plainBytes);
        }
    }
}
