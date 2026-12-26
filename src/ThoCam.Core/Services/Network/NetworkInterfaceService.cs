using System.Net.NetworkInformation;
using System.Net.Sockets;
using ThoCam.Core.Models;
using ThoCam.Core.Services.Calculators;

namespace ThoCam.Core.Services.Network;

public sealed class NetworkInterfaceService
{
    public IReadOnlyList<NicInfo> GetActiveInterfaces()
    {
        var list = new List<NicInfo>();
        foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (nic.OperationalStatus != OperationalStatus.Up) continue;
            if (nic.NetworkInterfaceType is NetworkInterfaceType.Loopback or NetworkInterfaceType.Tunnel) continue;

            var props = nic.GetIPProperties();
            var ipv4 = props.UnicastAddresses.FirstOrDefault(u => u.Address.AddressFamily == AddressFamily.InterNetwork);
            if (ipv4 is null) continue;

            string ip = ipv4.Address.ToString();
            string mask = ipv4.IPv4Mask?.ToString() ?? "255.255.255.0";
            int prefix = SubnetAndPinoutService.MaskToPrefix(mask) ?? ipv4.PrefixLength;
            var sub = SubnetAndPinoutService.CalculateSubnet(ip, prefix);

            string gw = props.GatewayAddresses
                .Select(g => g.Address)
                .FirstOrDefault(a => a.AddressFamily == AddressFamily.InterNetwork)?.ToString()
                ?? sub.FirstUsableHost;

            string mac = string.Join(":", nic.GetPhysicalAddress().GetAddressBytes().Select(b => b.ToString("X2")));

            list.Add(new NicInfo(
                nic.Id,
                nic.Name,
                nic.Description,
                nic.NetworkInterfaceType.ToString(),
                ip,
                sub.SubnetMask,
                sub.PrefixLength,
                sub.CidrNotation,
                gw,
                (int)Math.Min(int.MaxValue, sub.UsableHostCount),
                mac,
                true
            ));
        }

        // Prefer interfaces with real gateway & Ethernet/Wi-Fi first
        return list
            .OrderByDescending(n => !string.IsNullOrEmpty(n.Gateway))
            .ThenByDescending(n => n.InterfaceType.Contains("Ethernet", StringComparison.OrdinalIgnoreCase) ||
                                    n.InterfaceType.Contains("Wireless", StringComparison.OrdinalIgnoreCase))
            .ToList();
    }

    public NicInfo? GetPrimaryInterface() => GetActiveInterfaces().FirstOrDefault();
}
