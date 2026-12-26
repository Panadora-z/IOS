using System.Globalization;
using System.IO.Compression;
using System.Text;
using System.Xml;
using ThoCam.Core.Models;

namespace ThoCam.Core.Services.Documents;

public static class SpreadsheetExportService
{
    private static readonly char[] FormulaTriggerChars = ['=', '+', '-', '@', '\t', '\r', '\n'];

    public static string ExportMaterialsCsv(IEnumerable<MaterialItem> items)
    {
        var sb = new StringBuilder();
        sb.AppendLine("SKU,TenVatTu,DonVi,DonGiaVND,BaoHanhThang,DanhMuc");
        foreach (var m in items)
        {
            sb.AppendLine(string.Join(",",
                EscapeCsvCell(m.Sku),
                EscapeCsvCell(m.Name),
                EscapeCsvCell(m.Unit),
                m.UnitPrice.ToString("0", CultureInfo.InvariantCulture),
                m.DefaultWarrantyMonths.ToString(CultureInfo.InvariantCulture),
                EscapeCsvCell(m.Category)));
        }
        return sb.ToString();
    }

    public static List<MaterialItem> ImportMaterialsCsv(string csvContent)
    {
        var result = new List<MaterialItem>();
        if (string.IsNullOrWhiteSpace(csvContent)) return result;

        var lines = csvContent.Replace("\r\n", "\n").Split('\n', StringSplitOptions.RemoveEmptyEntries);
        for (int i = 0; i < lines.Length; i++)
        {
            var cols = ParseCsvRow(lines[i]);
            if (cols.Count < 4) continue;
            if (i == 0 && (cols[0].Equals("SKU", StringComparison.OrdinalIgnoreCase) || cols[1].Contains("Ten", StringComparison.OrdinalIgnoreCase)))
                continue;

            decimal price = QuoteService.ParseMoneyVnd(cols[3]);
            int warranty = cols.Count > 4 && int.TryParse(cols[4], out var w) ? Math.Max(0, w) : 24;
            string cat = cols.Count > 5 ? cols[5] : "Khác";
            result.Add(new MaterialItem
            {
                Sku = cols[0].TrimStart('\''),
                Name = cols[1].TrimStart('\''),
                Unit = string.IsNullOrWhiteSpace(cols[2]) ? "Cái" : cols[2].TrimStart('\''),
                UnitPrice = price,
                DefaultWarrantyMonths = warranty,
                Category = cat.TrimStart('\'')
            });
        }
        return result;
    }

    /// <summary>
    /// Creates a valid OOXML .xlsx spreadsheet archive using pure BCL ZipArchive (root-level entries).
    /// </summary>
    public static byte[] ExportQuoteXlsx(ProjectDocument project)
    {
        var totals = QuoteService.ComputeTotals(project.Quote);
        var rows = new List<string[]>
        {
            new[] { "STT", "Hạng mục / Vật tư", "ĐVT", "Số lượng", "Đơn giá (VND)", "Thành tiền (VND)", "BH (tháng)" }
        };

        int idx = 1;
        foreach (var l in project.Quote.Lines.Where(x => !x.IsDeleted))
        {
            rows.Add([
                idx++.ToString(),
                l.Name,
                l.Unit,
                l.Quantity.ToString(CultureInfo.InvariantCulture),
                l.UnitPrice.ToString("0", CultureInfo.InvariantCulture),
                l.LineTotal.ToString("0", CultureInfo.InvariantCulture),
                l.WarrantyMonths.ToString()
            ]);
        }

        rows.Add(["", "Tạm tính", "", "", "", totals.Subtotal.ToString("0", CultureInfo.InvariantCulture), ""]);
        if (totals.DiscountTotal > 0) rows.Add(["", "Chiết khấu", "", "", "", (-totals.DiscountTotal).ToString("0", CultureInfo.InvariantCulture), ""]);
        if (totals.VatAmount > 0) rows.Add(["", $"VAT ({project.Quote.VatPercent}%)", "", "", "", totals.VatAmount.ToString("0", CultureInfo.InvariantCulture), ""]);
        rows.Add(["", "TỔNG CỘNG", "", "", "", totals.GrandTotal.ToString("0", CultureInfo.InvariantCulture), ""]);

        using var ms = new MemoryStream();
        using (var zip = new ZipArchive(ms, ZipArchiveMode.Create, leaveOpen: true))
        {
            WriteZipEntry(zip, "[Content_Types].xml",
                """<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>""");

            WriteZipEntry(zip, "_rels/.rels",
                """<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>""");

            WriteZipEntry(zip, "xl/workbook.xml",
                """<?xml version="1.0" encoding="UTF-8"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="BaoGia" sheetId="1" r:id="rId1"/></sheets></workbook>""");

            WriteZipEntry(zip, "xl/_rels/workbook.xml.rels",
                """<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>""");

            var sheet = new StringBuilder();
            sheet.Append("""<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>""");
            for (int r = 0; r < rows.Count; r++)
            {
                sheet.Append($"<row r=\"{r + 1}\">");
                for (int c = 0; c < rows[r].Length; c++)
                {
                    string colRef = $"{(char)('A' + c)}{r + 1}";
                    string val = rows[r][c] ?? "";
                    if (r > 0 && c is 0 or 3 or 4 or 5 or 6 && decimal.TryParse(val, NumberStyles.Any, CultureInfo.InvariantCulture, out _))
                        sheet.Append($"<c r=\"{colRef}\"><v>{val}</v></c>");
                    else
                        sheet.Append($"<c r=\"{colRef}\" t=\"inlineStr\"><is><t>{XmlEscape(val)}</t></is></c>");
                }
                sheet.Append("</row>");
            }
            sheet.Append("</sheetData></worksheet>");
            WriteZipEntry(zip, "xl/worksheets/sheet1.xml", sheet.ToString());
        }
        return ms.ToArray();
    }

    public static string EscapeCsvCell(string raw)
    {
        string val = raw ?? "";
        // Guard against spreadsheet formula injection
        if (val.Length > 0 && FormulaTriggerChars.Contains(val[0]))
            val = "'" + val;
        if (val.Contains(',') || val.Contains('"') || val.Contains('\n') || val.Contains('\r'))
            return "\"" + val.Replace("\"", "\"\"") + "\"";
        return val;
    }

    private static List<string> ParseCsvRow(string line)
    {
        var cols = new List<string>();
        var sb = new StringBuilder();
        bool inQuotes = false;
        for (int i = 0; i < line.Length; i++)
        {
            char c = line[i];
            if (inQuotes)
            {
                if (c == '"' && i + 1 < line.Length && line[i + 1] == '"') { sb.Append('"'); i++; }
                else if (c == '"') inQuotes = false;
                else sb.Append(c);
            }
            else
            {
                if (c == '"') inQuotes = true;
                else if (c == ',') { cols.Add(sb.ToString()); sb.Clear(); }
                else sb.Append(c);
            }
        }
        cols.Add(sb.ToString());
        return cols;
    }

    private static void WriteZipEntry(ZipArchive zip, string path, string content)
    {
        var entry = zip.CreateEntry(path, CompressionLevel.Fastest);
        using var sw = new StreamWriter(entry.Open(), new UTF8Encoding(false));
        sw.Write(content);
    }

    private static string XmlEscape(string s) =>
        s.Replace("&", "&amp;").Replace("<", "&lt;").Replace(">", "&gt;").Replace("\"", "&quot;").Replace("'", "&apos;");
}
