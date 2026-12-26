using ThoCam.Core.Models;

namespace ThoCam.Core.Services.Network;

public sealed class VendorFingerprintService
{
    public void ClassifyDevice(
        DiscoveredDevice device,
        string? localIp = null,
        string? gatewayIp = null)
    {
        device.IsGatewayConflict = !string.IsNullOrWhiteSpace(gatewayIp) &&
                                   string.Equals(device.IpAddress, gatewayIp, StringComparison.OrdinalIgnoreCase);
        device.IsLocalHostConflict = !string.IsNullOrWhiteSpace(localIp) &&
                                     string.Equals(device.IpAddress, localIp, StringComparison.OrdinalIgnoreCase);

        string haystack = $"{device.Model} {device.HttpBanner} {device.OuiVendor}".ToLowerInvariant();
        bool hasCameraPortEvidence = device.OpenPorts.Any(p => p is 554 or 8000 or 37777 or 34567 or 2020 or 8899);

        // 1. Keyword rules (mirroring verified vendor_profiles.json priority)
        string vendor = MatchKeywords(haystack);

        // 2. OUI rules if still unknown
        if (vendor == "unknown" && !string.IsNullOrWhiteSpace(device.OuiVendor))
            vendor = MatchOui(device.OuiVendor.ToLowerInvariant(), hasCameraPortEvidence);

        // 3. Port hints
        if (vendor == "unknown" && device.OpenPorts.Contains(2020))
            vendor = "tplink";

        // 4. Discovery source hints
        if (vendor == "unknown")
        {
            if (device.DiscoverySources.Contains("sadp")) vendor = "hikvision";
            else if (device.DiscoverySources.Contains("uniview")) vendor = "uniview";
            else if (device.DiscoverySources.Contains("seetong")) vendor = "seetong";
            else if (device.DiscoverySources.Contains("onvif")) vendor = "onvif";
        }

        device.DetectedVendor = vendor;

        // Determine apiFamily (with OEM SDK port evidence: 34567 -> xm, 37777 -> dahua, 8000 -> hik)
        string apiFamily = vendor switch
        {
            "hikvision" or "ezviz" => "hik",
            "dahua" or "imou" => "dahua",
            "tplink" or "onvif" or "seetong" or "tiandy" or "yoosee" or "jovision" => "onvifOnly",
            "xiongmai" => "xm",
            _ => "unknown"
        };

        if (device.OpenPorts.Contains(34567)) apiFamily = "xm";
        else if (apiFamily == "unknown" || vendor is "kbvision" or "imou")
        {
            if (device.OpenPorts.Contains(37777)) apiFamily = "dahua";
            else if (device.OpenPorts.Contains(8000)) apiFamily = "hik";
        }

        device.ApiFamily = apiFamily;

        // Determine IP provisioning route (bySource -> byVendor -> byApiFamily)
        if (device.DiscoverySources.Contains("seetong") || vendor == "seetong")
            device.IpRoute = "seetongUdp";
        else if (device.DiscoverySources.Contains("uniview"))
            device.IpRoute = "univiewWs";
        else if (device.DiscoverySources.Contains("sadp") && apiFamily != "hik")
            device.IpRoute = "hikSadp";
        else
            device.IpRoute = apiFamily switch
            {
                "hik" => "isapi",
                "dahua" => "dahuaCgi",
                "onvifOnly" => "onvif",
                "xm" => "dvripXiongmai",
                _ => "isapiThenDahua"
            };
    }

    private static string MatchKeywords(string text)
    {
        if (string.IsNullOrWhiteSpace(text)) return "unknown";
        if (text.Contains("hikvision") || text.Contains("/doc/page") || (text.Contains("webs") && text.Contains("isapi")) ||
            text.Contains("hilook") || text.Contains("hiwatch")) return "hikvision";
        if (text.Contains("ezviz")) return "ezviz";
        if (text.Contains("dahua") || (text.Contains("/cgi-bin/") && text.Contains("realmonitor"))) return "dahua";
        if (text.Contains("kbvision") || text.Contains("kb-") || text.Contains("kbone")) return "kbvision";
        if (text.Contains("imou")) return "imou";
        if (text.Contains("seetong") || text.Contains("topsee") || text.Contains("tianshitong")) return "seetong";
        if (text.Contains("uniview") || text.Contains(" unv") || text.StartsWith("unv")) return "uniview";
        if (text.Contains("tp-link") || text.Contains("tplink") || text.Contains("tapo") || text.Contains("vigi")) return "tplink";
        if (text.Contains("axis")) return "axis";
        if (text.Contains("hanwha") || text.Contains("wisenet") || text.Contains("samsung techwin")) return "hanwha";
        if (text.Contains("reolink")) return "reolink";
        if (text.Contains("foscam")) return "foscam";
        if (text.Contains("xiongmai") || text.Contains("xmeye")) return "xiongmai";
        if (text.Contains("onvif") || text.Contains("ipcam") || text.Contains("ip camera") ||
            text.Contains("yoosee") || text.Contains("tiandy")) return "onvif";
        return "unknown";
    }

    private static string MatchOui(string org, bool hasCameraEvidence)
    {
        if (org.Contains("hikvision")) return "hikvision";
        if (org.Contains("ezviz")) return "ezviz";
        if (org.Contains("dahua technology")) return "dahua";
        if (org.Contains("kbvision")) return "kbvision";
        if (org.Contains("uniview")) return "uniview";
        if (org.StartsWith("axis communications")) return "axis";
        if (org.StartsWith("hanwha vision") || org.StartsWith("hanwha techwin") || org.StartsWith("samsung techwin")) return "hanwha";
        if (org.StartsWith("reolink")) return "reolink";
        if (org.StartsWith("tiandy technologies")) return "tiandy";
        if (org.Contains("gwelltimes")) return "yoosee";
        if (org.Contains("jovision")) return "jovision";
        if (org.Contains("dahua zhilian") && hasCameraEvidence) return "imou";
        if (org.StartsWith("tp-link") && hasCameraEvidence) return "tplink";
        return "unknown";
    }
}
