using System.Globalization;
using System.Text;
using ThoCam.Core.Models;

namespace ThoCam.Core.Services.Documents;

/// <summary>
/// Pure managed PDF 1.4 report generator (no outdated native PDFium dependency).
/// Keeps results tables and signature blocks together when fitting on a single page.
/// </summary>
public static class PdfReportGenerator
{
    public static byte[] GenerateAcceptancePdf(ProjectDocument project)
    {
        var totals = QuoteService.ComputeTotals(project.Quote);
        var lines = new List<PdfLine>
        {
            new("BIEN BAN NGHIEM THU VA BAN GIAO (ACCEPTANCE & HANDOVER)", 14, true),
            new($"Du an: {ToAscii(project.Name)} | So BB: {ToAscii(project.Acceptance.DocNumber)} | Ngay: {(project.Acceptance.Date ?? DateTime.Today):dd/MM/yyyy}", 10, false),
            new($"Ben A (Khach hang): {ToAscii(project.Acceptance.PartyA.Company)} - Dai dien: {ToAscii(project.Acceptance.PartyA.Representative)} - DT: {ToAscii(project.Acceptance.PartyA.Phone)}", 9, false),
            new($"Dia chi lap dat: {ToAscii(project.Acceptance.PartyA.InstallAddress)}", 9, false),
            new($"Ben B (Nha thau): {ToAscii(project.Contractor.CompanyName)} - Hotline: {ToAscii(project.Contractor.Hotline)}", 9, false),
            new("------------------------------------------------------------------------------------", 9, false),
            new("1. HANG MUC KIEM TRA NGHIEM THU:", 11, true)
        };

        int idx = 1;
        foreach (var item in project.Acceptance.Items)
        {
            string st = item.State switch { "pass" => "[DAT]", "fail" => "[KHONG DAT]", "na" => "[N/A]", _ => "[CHO]" };
            string note = string.IsNullOrWhiteSpace(item.Note) ? "" : $" ({ToAscii(item.Note)})";
            lines.Add(new($"  {idx++}. {st} {ToAscii(item.Label)}{note}", 9, false));
        }

        if (project.StreamChecks.Count > 0)
        {
            lines.Add(new("2. KET QUA KIEM TRA LUONG CAMERA (STREAM CHECK):", 11, true));
            foreach (var sc in project.StreamChecks.Take(20))
            {
                string st = sc.Passed ? "DAT" : "LOI";
                lines.Add(new($"  - {sc.DeviceIp} | {st} | {sc.DetectedCodec} | {sc.LatencyMs} ms | {ToAscii(sc.Message)}", 8.5, false));
            }
        }

        var activeQuote = project.Quote.Lines.Where(l => !l.IsDeleted).ToList();
        if (activeQuote.Count > 0)
        {
            lines.Add(new("3. BANG VAT TU & BAO GIA:", 11, true));
            foreach (var l in activeQuote)
            {
                lines.Add(new($"  - {ToAscii(l.Name)} | SL: {l.Quantity} {ToAscii(l.Unit)} | DG: {l.UnitPrice:N0} | TT: {l.LineTotal:N0} VND | BH: {l.WarrantyMonths}T", 8.5, false));
            }
            lines.Add(new($"  Tam tinh: {totals.Subtotal:N0} | Giam gia: {totals.DiscountTotal:N0} | VAT: {totals.VatAmount:N0} | TONG CONG: {totals.GrandTotal:N0} VND", 9.5, true));
            if (totals.DepositAmount > 0)
                lines.Add(new($"  Tien coc: {totals.DepositAmount:N0} VND | Con lai: {totals.BalanceDue:N0} VND", 9, false));
        }

        lines.Add(new($"Tai khoan ban giao: {ToAscii(project.Acceptance.AccountUser)} | Da huong dan su dung: {(project.Acceptance.UserGuided ? "Co" : "Chua")}", 9, false));
        lines.Add(new("Bien ban duoc lap thanh 02 ban co gia tri ngang nhau, moi ben giu 01 ban.", 9, false));

        return RenderPdfDocument(lines, project.Acceptance.CustomerSignature, project.Acceptance.TechnicianSignature,
            ToAscii(project.Acceptance.PartyA.Representative), ToAscii(project.Contractor.CompanyName));
    }

    public static byte[] GenerateQuotePdf(ProjectDocument project, string? vietQrPayload = null)
    {
        var totals = QuoteService.ComputeTotals(project.Quote);
        var lines = new List<PdfLine>
        {
            new("BAO GIA LAP DAT HE THONG (ESTIMATED QUOTE)", 14, true),
            new($"So bao gia: {ToAscii(project.Quote.QuoteNumber)} | Du an: {ToAscii(project.Name)} | Ngay: {DateTime.Today:dd/MM/yyyy}", 10, false),
            new($"Khach hang: {ToAscii(project.ClientName)} | DT: {ToAscii(project.Phone)}", 9.5, false),
            new($"Nha thau: {ToAscii(project.Contractor.CompanyName)} | Hotline: {ToAscii(project.Contractor.Hotline)}", 9.5, false),
            new("------------------------------------------------------------------------------------", 9, false)
        };

        int i = 1;
        foreach (var l in project.Quote.Lines.Where(x => !x.IsDeleted))
        {
            lines.Add(new($"{i++}. {ToAscii(l.Name)} | {l.Quantity} {ToAscii(l.Unit)} x {l.UnitPrice:N0} = {l.LineTotal:N0} VND (BH {l.WarrantyMonths}T)", 9, false));
        }

        lines.Add(new("------------------------------------------------------------------------------------", 9, false));
        lines.Add(new($"Tam tinh: {totals.Subtotal:N0} VND", 9.5, false));
        if (totals.DiscountTotal > 0) lines.Add(new($"Chiet khau: -{totals.DiscountTotal:N0} VND", 9.5, false));
        if (totals.VatAmount > 0) lines.Add(new($"Thue GTGT ({project.Quote.VatPercent}%): {totals.VatAmount:N0} VND", 9.5, false));
        lines.Add(new($"TONG CONG: {totals.GrandTotal:N0} VND", 11, true));
        if (totals.DepositAmount > 0)
            lines.Add(new($"Tien coc: {totals.DepositAmount:N0} VND | Con lai: {totals.BalanceDue:N0} VND", 10, true));
        if (!string.IsNullOrWhiteSpace(vietQrPayload))
            lines.Add(new($"VietQR EMVCo Payload (BIN {project.Contractor.BankBin} / STK {project.Contractor.BankAccountNumber}): {vietQrPayload}", 7.5, false));
        lines.Add(new($"Dieu khoan: {ToAscii(project.Quote.Terms)}", 8.5, false));

        return RenderPdfDocument(lines, [], [], ToAscii(project.ClientName), ToAscii(project.Contractor.CompanyName));
    }

    private sealed record PdfLine(string Text, double FontSize, bool Bold);

    private static byte[] RenderPdfDocument(
        List<PdfLine> lines,
        List<SignatureStroke> customerSig,
        List<SignatureStroke> techSig,
        string customerName,
        string techName)
    {
        const double pageW = 595.0;
        const double pageH = 842.0;
        const double marginX = 42.0;
        const double startY = 795.0;
        const double bottomLimit = 140.0; // reserve space so signatures stay with content on same page

        var pages = new List<StringBuilder>();
        StringBuilder current = new();
        double y = startY;

        void FlushPage()
        {
            pages.Add(current);
            current = new StringBuilder();
            y = startY;
        }

        foreach (var line in lines)
        {
            double step = line.FontSize + 5.5;
            if (y - step < bottomLimit) FlushPage();

            string font = line.Bold ? "/F2" : "/F1";
            current.AppendLine(CultureInfo.InvariantCulture,
                $"BT {font} {line.FontSize:F1} Tf {marginX:F1} {y:F1} Td ({EscapePdf(line.Text)}) Tj ET");
            y -= step;
        }

        // Keep signature block together on current page (or cleanly move whole block to next page)
        if (y < 130) FlushPage();
        double sigTop = Math.Min(y - 16, 130);
        current.AppendLine(CultureInfo.InvariantCulture,
            $"BT /F2 9.5 Tf 65 {sigTop:F1} Td (DAI DIEN BEN A - KHACH HANG) Tj ET");
        current.AppendLine(CultureInfo.InvariantCulture,
            $"BT /F2 9.5 Tf 350 {sigTop:F1} Td (DAI DIEN BEN B - KY THUAT) Tj ET");

        DrawSignatureVectors(current, customerSig, 65, sigTop - 65, 160, 55);
        DrawSignatureVectors(current, techSig, 350, sigTop - 65, 160, 55);

        current.AppendLine(CultureInfo.InvariantCulture,
            $"BT /F1 9 Tf 65 {(sigTop - 80):F1} Td ({EscapePdf(customerName)}) Tj ET");
        current.AppendLine(CultureInfo.InvariantCulture,
            $"BT /F1 9 Tf 350 {(sigTop - 80):F1} Td ({EscapePdf(techName)}) Tj ET");
        current.AppendLine("BT /F1 7.5 Tf 42 22 Td (Created with Panadora - Copyright (C) 2026 Panadora) Tj ET");
        pages.Add(current);

        // Assemble valid PDF 1.4 byte stream with accurate xref offsets
        var objects = new List<byte[]>();
        objects.Add(Encoding.ASCII.GetBytes("<< /Type /Catalog /Pages 2 0 R >>"));
        // Placeholder for object 2 (Pages)
        objects.Add([]);
        // Object 3 & 4: Standard Helvetica & Helvetica-Bold fonts
        objects.Add(Encoding.ASCII.GetBytes("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"));
        objects.Add(Encoding.ASCII.GetBytes("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>"));

        var pageObjIds = new List<int>();
        foreach (var pg in pages)
        {
            byte[] streamBytes = Encoding.ASCII.GetBytes(pg.ToString());
            int contentId = objects.Count + 1;
            objects.Add(Encoding.ASCII.GetBytes($"<< /Length {streamBytes.Length} >>\nstream\n{pg}endstream"));

            int pageId = objects.Count + 1;
            pageObjIds.Add(pageId);
            objects.Add(Encoding.ASCII.GetBytes(
                $"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {pageW:F0} {pageH:F0}] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents {contentId} 0 R >>"));
        }

        string kids = string.Join(" ", pageObjIds.Select(id => $"{id} 0 R"));
        objects[1] = Encoding.ASCII.GetBytes($"<< /Type /Pages /Kids [{kids}] /Count {pageObjIds.Count} >>");

        using var ms = new MemoryStream();
        void WriteAscii(string s) => ms.Write(Encoding.ASCII.GetBytes(s));

        WriteAscii("%PDF-1.4\n");
        var offsets = new List<long>();
        for (int i = 0; i < objects.Count; i++)
        {
            offsets.Add(ms.Position);
            WriteAscii($"{i + 1} 0 obj\n");
            ms.Write(objects[i]);
            WriteAscii("\nendobj\n");
        }

        long xrefPos = ms.Position;
        WriteAscii($"xref\n0 {objects.Count + 1}\n");
        WriteAscii("0000000000 65535 f \n");
        foreach (long off in offsets)
            WriteAscii($"{off:D10} 00000 n \n");

        WriteAscii($"trailer\n<< /Size {objects.Count + 1} /Root 1 0 R >>\nstartxref\n{xrefPos}\n%%EOF\n");
        return ms.ToArray();
    }

    private static void DrawSignatureVectors(StringBuilder sb, List<SignatureStroke> strokes, double x, double y, double w, double h)
    {
        if (strokes.Count == 0) return;
        sb.AppendLine("q 0.1 0.2 0.6 RG 1.2 w");
        foreach (var stroke in strokes)
        {
            if (stroke.Points.Count < 2) continue;
            var p0 = stroke.Points[0];
            sb.AppendLine(CultureInfo.InvariantCulture, $"{(x + p0.X * w):F1} {(y + (1.0 - p0.Y) * h):F1} m");
            for (int i = 1; i < stroke.Points.Count; i++)
            {
                var p = stroke.Points[i];
                sb.AppendLine(CultureInfo.InvariantCulture, $"{(x + p.X * w):F1} {(y + (1.0 - p.Y) * h):F1} l");
            }
            sb.AppendLine("S");
        }
        sb.AppendLine("Q");
    }

    private static string EscapePdf(string s) =>
        s.Replace("\\", "\\\\").Replace("(", "\\(").Replace(")", "\\)");

    public static string ToAscii(string input)
    {
        if (string.IsNullOrEmpty(input)) return "";
        string norm = input.Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder(norm.Length);
        foreach (char c in norm)
        {
            if (c == 'đ') sb.Append('d');
            else if (c == 'Đ') sb.Append('D');
            else if (c >= 32 && c <= 126) sb.Append(c);
        }
        return sb.ToString();
    }
}
