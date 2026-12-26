using System.Net;
using System.Net.Sockets;
using ThoCam.Core.Models;
using ThoCam.Core.Services.Calculators;

namespace ThoCam.Core.Services.Protocols;

public static class IpValidationService
{
    public static IpChangePlanItem ValidateSingle(
        string currentIp,
        string targetIp,
        string subnetMask,
        string gateway,
        string dnsPrimary,
        bool useDhcp,
        string route,
        string? localHostIp = null)
    {
        if (useDhcp)
        {
            if (string.Equals(route, "dvripXiongmai", StringComparison.OrdinalIgnoreCase))
                return new IpChangePlanItem(currentIp, targetIp, subnetMask, gateway, dnsPrimary, true, route, false, false,
                    "Tuyến Xiongmai (DVRIP) chưa hỗ trợ chuyển sang DHCP.");
            return new IpChangePlanItem(currentIp, "", "", "", "", true, route, true, false, "");
        }

        if (!IPAddress.TryParse(targetIp?.Trim(), out var ip) || ip.AddressFamily != AddressFamily.InterNetwork)
            return new IpChangePlanItem(currentIp, targetIp ?? "", subnetMask, gateway, dnsPrimary, false, route, false, false, "IP mới không hợp lệ.");

        int? prefix = SubnetAndPinoutService.MaskToPrefix(subnetMask);
        if (prefix is null)
            return new IpChangePlanItem(currentIp, targetIp!, subnetMask, gateway, dnsPrimary, false, route, false, false, "Subnet mask không hợp lệ.");

        var sub = SubnetAndPinoutService.CalculateSubnet(ip.ToString(), prefix.Value);
        if (prefix.Value < 31 && (ip.ToString() == sub.NetworkAddress || ip.ToString() == sub.BroadcastAddress))
            return new IpChangePlanItem(currentIp, ip.ToString(), subnetMask, gateway, dnsPrimary, false, route, false, false,
                $"'{ip}' là địa chỉ mạng hoặc broadcast của subnet {sub.CidrNotation}.");

        if (!string.IsNullOrWhiteSpace(gateway))
        {
            if (!IPAddress.TryParse(gateway.Trim(), out var gw) || gw.AddressFamily != AddressFamily.InterNetwork)
                return new IpChangePlanItem(currentIp, ip.ToString(), subnetMask, gateway, dnsPrimary, false, route, false, false, "Gateway không hợp lệ.");
            if (!SubnetAndPinoutService.IsInSameSubnet(ip.ToString(), gw.ToString(), subnetMask))
                return new IpChangePlanItem(currentIp, ip.ToString(), subnetMask, gateway, dnsPrimary, false, route, false, false,
                    $"Gateway '{gw}' nằm ngoài subnet của IP mới ({sub.CidrNotation}).");
            if (gw.ToString() == ip.ToString())
                return new IpChangePlanItem(currentIp, ip.ToString(), subnetMask, gateway, dnsPrimary, false, route, false, false,
                    "IP mới không được trùng với địa chỉ Gateway.");
        }

        bool crossSubnet = !string.IsNullOrWhiteSpace(localHostIp) &&
                           !SubnetAndPinoutService.IsInSameSubnet(localHostIp, ip.ToString(), subnetMask);

        return new IpChangePlanItem(currentIp, ip.ToString(), subnetMask, gateway.Trim(), dnsPrimary.Trim(), false, route, true, crossSubnet, "");
    }

    public static IReadOnlyList<IpChangePlanItem> BuildBatchPlan(
        IReadOnlyList<DiscoveredDevice> devices,
        string startIp,
        string subnetMask,
        string gateway,
        string dnsPrimary = "8.8.8.8",
        string? localHostIp = null)
    {
        var items = new List<IpChangePlanItem>();
        if (!IPAddress.TryParse(startIp?.Trim(), out var baseIp) || baseIp.AddressFamily != AddressFamily.InterNetwork)
            return items;

        uint cursor = SubnetAndPinoutService.ToUInt32(baseIp);
        var reserved = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        if (!string.IsNullOrWhiteSpace(gateway)) reserved.Add(gateway.Trim());
        if (!string.IsNullOrWhiteSpace(localHostIp)) reserved.Add(localHostIp.Trim());

        foreach (var dev in devices)
        {
            string candidate;
            int guard = 0;
            do
            {
                candidate = SubnetAndPinoutService.FromUInt32(cursor++).ToString();
                guard++;
            } while (reserved.Contains(candidate) && guard < 1000);

            reserved.Add(candidate);
            items.Add(ValidateSingle(dev.IpAddress, candidate, subnetMask, gateway, dnsPrimary, false, dev.IpRoute, localHostIp));
        }
        return items;
    }
}
