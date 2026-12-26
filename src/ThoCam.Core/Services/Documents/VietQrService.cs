using System.Text;
using QRCoder;

namespace ThoCam.Core.Services.Documents;

public sealed record BankBinInfo(string Bin, string ShortName, string FullName)
{
    public override string ToString() => $"{ShortName} — {FullName} ({Bin})";
}

public static class VietQrService
{
    public static readonly IReadOnlyList<BankBinInfo> NapasBanks =
    [
        new("970436", "VCB", "Vietcombank"),
        new("970418", "BIDV", "BIDV"),
        new("970415", "VietinBank", "VietinBank"),
        new("970405", "Agribank", "Agribank"),
        new("970407", "TCB", "Techcombank"),
        new("970422", "MB", "MB Bank"),
        new("970416", "ACB", "ACB"),
        new("970432", "VPB", "VPBank"),
        new("970423", "TPB", "TPBank"),
        new("970403", "STB", "Sacombank"),
        new("970437", "HDB", "HDBank"),
        new("970441", "VIB", "VIB"),
        new("970443", "SHB", "SHB"),
        new("970426", "MSB", "MSB"),
        new("970448", "OCB", "OCB"),
        new("970431", "EIB", "Eximbank"),
        new("970449", "LPB", "LPBank"),
        new("970428", "NAB", "Nam A Bank"),
        new("970414", "OceanBank", "OceanBank"),
        new("970412", "PVcomBank", "PVcomBank"),
        new("970429", "SCB", "SCB"),
        new("970440", "SeABank", "SeABank"),
        new("970427", "VAB", "VietABank"),
        new("970433", "VietBank", "VietBank"),
        new("970454", "BVBank", "BVBank"),
        new("970419", "NCB", "NCB"),
        new("970425", "ABB", "ABBank"),
        new("970409", "BAB", "Bac A Bank"),
        new("970400", "SGB", "SaigonBank"),
        new("970452", "KLB", "KienlongBank"),
        new("970430", "PGB", "PG Bank"),
        new("970424", "SHBVN", "Shinhan Bank"),
        new("970434", "IVB", "Indovina Bank"),
        new("970438", "BVB", "BaoViet Bank"),
        new("970444", "CBB", "CB Bank"),
        new("970446", "COOP", "Co-opBank"),
        new("970457", "WVN", "Woori Bank"),
        new("970462", "KBHN", "Kookmin HN"),
        new("970463", "KBHCM", "Kookmin HCM")
    ];

    /// <summary>
    /// Generates an EMVCo QR Code Specification compliant VietQR payload (NAPAS 247, AID A000000727, service QRIBFTTA).
    /// </summary>
    public static string BuildPayload(string bankBin, string accountNumber, decimal? amountVnd = null, string? description = null)
    {
        string bin = new((bankBin ?? "").Where(char.IsDigit).ToArray());
        string acct = (accountNumber ?? "").Trim();
        if (bin.Length != 6) throw new ArgumentException("Mã BIN ngân hàng phải gồm đúng 6 chữ số (vd: 970436).", nameof(bankBin));
        if (string.IsNullOrEmpty(acct) || acct.Length > 32) throw new ArgumentException("Số tài khoản không hợp lệ.", nameof(accountNumber));

        bool hasAmount = amountVnd.HasValue && amountVnd.Value > 0;
        var sb = new StringBuilder();
        sb.Append(Tlv("00", "01"));                               // Payload Format Indicator
        sb.Append(Tlv("01", hasAmount ? "12" : "11"));            // 11=Static, 12=Dynamic

        // Tag 38: NAPAS Merchant Account Information
        string beneficiary = Tlv("00", bin) + Tlv("01", acct);
        string merchantInfo = Tlv("00", "A000000727") + Tlv("01", beneficiary) + Tlv("02", "QRIBFTTA");
        sb.Append(Tlv("38", merchantInfo));

        sb.Append(Tlv("53", "704"));                              // VND (ISO 4217)
        if (hasAmount)
        {
            long vnd = (long)Math.Round(amountVnd!.Value, 0, MidpointRounding.AwayFromZero);
            sb.Append(Tlv("54", vnd.ToString()));
        }
        sb.Append(Tlv("58", "VN"));                               // Country Code

        string cleanDesc = SanitizeAscii(description ?? "");
        if (!string.IsNullOrEmpty(cleanDesc))
        {
            if (cleanDesc.Length > 50) cleanDesc = cleanDesc[..50];
            sb.Append(Tlv("62", Tlv("08", cleanDesc)));
        }

        string withoutCrc = sb.ToString() + "6304";
        ushort crc = ComputeCrc16CcittFalse(Encoding.ASCII.GetBytes(withoutCrc));
        return withoutCrc + crc.ToString("X4");
    }

    public static bool VerifyPayloadCrc(string payload)
    {
        if (string.IsNullOrWhiteSpace(payload) || payload.Length < 12) return false;
        string body = payload[..^4];
        string tail = payload[^4..];
        ushort expected = ComputeCrc16CcittFalse(Encoding.ASCII.GetBytes(body));
        return string.Equals(tail, expected.ToString("X4"), StringComparison.OrdinalIgnoreCase);
    }

    public static ushort ComputeCrc16CcittFalse(ReadOnlySpan<byte> bytes)
    {
        ushort crc = 0xFFFF;
        foreach (byte b in bytes)
        {
            crc ^= (ushort)(b << 8);
            for (int i = 0; i < 8; i++)
                crc = (crc & 0x8000) != 0 ? (ushort)((crc << 1) ^ 0x1021) : (ushort)(crc << 1);
        }
        return crc;
    }

    public static byte[] RenderQrPng(string payload, int pixelsPerModule = 6)
    {
        using var gen = new QRCodeGenerator();
        using var data = gen.CreateQrCode(payload, QRCodeGenerator.ECCLevel.M);
        var png = new PngByteQRCode(data);
        return png.GetGraphic(pixelsPerModule);
    }

    private static string Tlv(string tag, string value) => $"{tag}{value.Length:D2}{value}";

    private static string SanitizeAscii(string input)
    {
        if (string.IsNullOrWhiteSpace(input)) return "";
        string norm = input.Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder();
        foreach (char c in norm)
        {
            if (c == 'đ') sb.Append('d');
            else if (c == 'Đ') sb.Append('D');
            else if (c >= 32 && c <= 126) sb.Append(c);
        }
        return sb.ToString().Trim();
    }
}
