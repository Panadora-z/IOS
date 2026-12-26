namespace ThoCam.Core.Services.Storage;

public interface ISecretStore
{
    void SetSecret(string key, string value);
    string? GetSecret(string key);
    void RemoveSecret(string key);
}
