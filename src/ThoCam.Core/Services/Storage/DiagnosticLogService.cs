using System.Text.RegularExpressions;

namespace ThoCam.Core.Services.Storage;

public sealed partial class DiagnosticLogService
{
    public string LogFilePath { get; }

    public DiagnosticLogService(string rootDirectory)
    {
        Directory.CreateDirectory(rootDirectory);
        LogFilePath = Path.Combine(rootDirectory, "panadora-nhat-ky-loi.txt");
    }

    public void Log(string level, string category, string message)
    {
        string safe = RedactSensitiveText(message);
        string line = $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] [{level}] [{category}] {safe}{Environment.NewLine}";
        File.AppendAllText(LogFilePath, line);
    }

    public string ReadAll() => File.Exists(LogFilePath) ? File.ReadAllText(LogFilePath) : "(Chưa có nhật ký lỗi)";

    public void Clear()
    {
        if (File.Exists(LogFilePath)) File.Delete(LogFilePath);
    }

    public static string RedactSensitiveText(string input)
    {
        if (string.IsNullOrEmpty(input)) return "";
        string s = UrlCredsRegex().Replace(input, "$1***$3");
        s = AuthHeaderRegex().Replace(s, "$1 ***");
        s = QueryPassRegex().Replace(s, "$1***");
        return s;
    }

    [GeneratedRegex(@"((?:rtsps?|https?)://[^:/@\s]+:)([^\s/]+)(@[^/\s]+)", RegexOptions.IgnoreCase)]
    private static partial Regex UrlCredsRegex();

    [GeneratedRegex(@"(Authorization:\s*(?:Basic|Bearer|Digest))\s+[^\r\n]+", RegexOptions.IgnoreCase)]
    private static partial Regex AuthHeaderRegex();

    [GeneratedRegex(@"((?:password|passwd|pass|pwd|secret|token)=)([^&\s]+)", RegexOptions.IgnoreCase)]
    private static partial Regex QueryPassRegex();
}
