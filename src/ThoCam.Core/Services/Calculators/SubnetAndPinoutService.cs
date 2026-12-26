using System.Net;
using System.Net.Sockets;
using ThoCam.Core.Models;

namespace ThoCam.Core.Services.Calculators;

public static class SubnetAndPinoutService
{
    public static SubnetCalcResult CalculateSubnet(string ipOrCidr, int? overridePrefix = null)
    {
        if (string.IsNullOrWhiteSpace(ipOrCidr))
            return Invalid("Địa chỉ IP/CIDR không được để trống.");

        string ipPart = ipOrCidr.Trim();
        int prefix = overridePrefix ?? 24;

        if (ipPart.Contains('/'))
        {
            var parts = ipPart.Split('/', 2);
            ipPart = parts[0].Trim();
            if (!int.TryParse(parts[1].Trim(), out prefix))
                return Invalid("Tiền tố CIDR không hợp lệ.");
        }

        if (prefix < 0 || prefix > 32)
            return Invalid("Tiền tố CIDR phải trong khoảng /0 đến /32.");

        if (!IPAddress.TryParse(ipPart, out var ip) || ip.AddressFamily != AddressFamily.InterNetwork)
            return Invalid($"Địa chỉ IPv4 không hợp lệ: '{ipPart}'.");

        uint ipInt = ToUInt32(ip);
        uint maskInt = prefix == 0 ? 0u : ~((1u << (32 - prefix)) - 1u);
        uint wildcardInt = ~maskInt;
        uint networkInt = ipInt & maskInt;
        uint broadcastInt = networkInt | wildcardInt;

        long usableHosts;
        uint firstHost;
        uint lastHost;
        if (prefix == 32)
        {
            usableHosts = 1;
            firstHost = networkInt;
            lastHost = networkInt;
        }
        else if (prefix == 31)
        {
            usableHosts = 2;
            firstHost = networkInt;
            lastHost = broadcastInt;
        }
        else
        {
            usableHosts = (long)(broadcastInt - networkInt) - 1;
            firstHost = networkInt + 1;
            lastHost = broadcastInt - 1;
        }

        return new SubnetCalcResult(
            true,
            "",
            ip.ToString(),
            prefix,
            FromUInt32(maskInt).ToString(),
            FromUInt32(wildcardInt).ToString(),
            FromUInt32(networkInt).ToString(),
            FromUInt32(broadcastInt).ToString(),
            FromUInt32(firstHost).ToString(),
            FromUInt32(lastHost).ToString(),
            usableHosts,
            $"{FromUInt32(networkInt)}/{prefix}"
        );
    }

    public static int? MaskToPrefix(string maskText)
    {
        if (!IPAddress.TryParse(maskText?.Trim(), out var ip) || ip.AddressFamily != AddressFamily.InterNetwork)
            return null;
        uint m = ToUInt32(ip);
        // Validate contiguous 1-bits followed by 0-bits
        uint inv = ~m;
        if ((inv & (inv + 1)) != 0) return null;
        int count = 0;
        while (m != 0) { count += (int)(m & 1); m >>= 1; }
        return count;
    }

    public static bool IsInSameSubnet(string ipA, string ipB, string subnetMask)
    {
        var prefix = MaskToPrefix(subnetMask);
        if (prefix is null) return false;
        if (!IPAddress.TryParse(ipA, out var a) || a.AddressFamily != AddressFamily.InterNetwork) return false;
        if (!IPAddress.TryParse(ipB, out var b) || b.AddressFamily != AddressFamily.InterNetwork) return false;
        uint mask = prefix.Value == 0 ? 0u : ~((1u << (32 - prefix.Value)) - 1u);
        return (ToUInt32(a) & mask) == (ToUInt32(b) & mask);
    }

    public static bool IsPrivateOrLinkLocalIp(IPAddress ip)
    {
        if (ip.AddressFamily != AddressFamily.InterNetwork) return false;
        var b = ip.GetAddressBytes();
        return b[0] == 10
               || (b[0] == 172 && b[1] >= 16 && b[1] <= 31)
               || (b[0] == 192 && b[1] == 168)
               || (b[0] == 169 && b[1] == 254)
               || b[0] == 127;
    }

    public static bool IsCgnatIp(string ipText)
    {
        if (!IPAddress.TryParse(ipText?.Trim(), out var ip) || ip.AddressFamily != AddressFamily.InterNetwork)
            return false;
        var b = ip.GetAddressBytes();
        // RFC 6598: 100.64.0.0/10
        return b[0] == 100 && b[1] >= 64 && b[1] <= 127;
    }

    public static IReadOnlyList<string> ExpandIpTargets(string expression, int maxHosts = 1024)
    {
        var result = new List<string>();
        if (string.IsNullOrWhiteSpace(expression)) return result;

        foreach (var rawToken in expression.Split([',', ';', ' '], StringSplitOptions.RemoveEmptyEntries))
        {
            var token = rawToken.Trim();
            if (token.Contains('/'))
            {
                var sub = CalculateSubnet(token);
                if (!sub.IsValid) continue;
                uint start = ToUInt32(IPAddress.Parse(sub.FirstUsableHost));
                uint end = ToUInt32(IPAddress.Parse(sub.LastUsableHost));
                for (uint cur = start; cur <= end && result.Count < maxHosts; cur++)
                {
                    result.Add(FromUInt32(cur).ToString());
                    if (cur == uint.MaxValue) break;
                }
            }
            else if (token.Contains('-'))
            {
                var parts = token.Split('-', 2);
                if (!IPAddress.TryParse(parts[0].Trim(), out var startIp)) continue;
                uint start = ToUInt32(startIp);
                uint end;
                if (IPAddress.TryParse(parts[1].Trim(), out var endIp))
                {
                    end = ToUInt32(endIp);
                }
                else if (byte.TryParse(parts[1].Trim(), out var lastOctet))
                {
                    var bytes = startIp.GetAddressBytes();
                    bytes[3] = lastOctet;
                    end = ToUInt32(new IPAddress(bytes));
                }
                else continue;

                if (end < start) (start, end) = (end, start);
                for (uint cur = start; cur <= end && result.Count < maxHosts; cur++)
                {
                    result.Add(FromUInt32(cur).ToString());
                    if (cur == uint.MaxValue) break;
                }
            }
            else if (IPAddress.TryParse(token, out var single) && single.AddressFamily == AddressFamily.InterNetwork)
            {
                if (result.Count < maxHosts) result.Add(single.ToString());
            }
        }
        return result.Distinct().ToList();
    }

    public static IReadOnlyList<PinoutWire> GetRj45PoePinout() =>
    [
        new(1, "Trắng - Xanh lá", "Trắng - Cam", "TX+ (BI_DA+)", "DC+ (Mode A)", "Data only"),
        new(2, "Xanh lá", "Cam", "TX- (BI_DA-)", "DC+ (Mode A)", "Data only"),
        new(3, "Trắng - Cam", "Trắng - Xanh lá", "RX+ (BI_DB+)", "DC- (Mode A)", "Data only"),
        new(4, "Xanh dương", "Xanh dương", "BI_DC+ (Gigabit)", "Unused", "DC+ (Mode B)"),
        new(5, "Trắng - Xanh dương", "Trắng - Xanh dương", "BI_DC- (Gigabit)", "Unused", "DC+ (Mode B)"),
        new(6, "Cam", "Xanh lá", "RX- (BI_DB-)", "DC- (Mode A)", "Data only"),
        new(7, "Trắng - Nâu", "Trắng - Nâu", "BI_DD+ (Gigabit)", "Unused", "DC- (Mode B)"),
        new(8, "Nâu", "Nâu", "BI_DD- (Gigabit)", "Unused", "DC- (Mode B)")
    ];

    public static uint ToUInt32(IPAddress ip)
    {
        var b = ip.GetAddressBytes();
        return ((uint)b[0] << 24) | ((uint)b[1] << 16) | ((uint)b[2] << 8) | b[3];
    }

    public static IPAddress FromUInt32(uint value) =>
        new([(byte)(value >> 24), (byte)(value >> 16), (byte)(value >> 8), (byte)value]);

    private static SubnetCalcResult Invalid(string err) =>
        new(false, err, "", 0, "", "", "", "", "", "", 0, "");
}
