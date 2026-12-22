import Foundation
import UIKit

enum DocumentExportService {
    /// Xuất file Microsoft Word chuẩn OOXML (.docx thật, đặt [Content_Types].xml ngay tại root ZIP).
    static func exportWordDOCX(title: String, pages: [(text: String, image: UIImage?)]) throws -> URL {
        var entries: [ZipHelper.Entry] = []

        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          <Default Extension="jpg" ContentType="image/jpeg"/>
          <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
        </Types>
        """
        entries.append(.init(path: "[Content_Types].xml", data: Data(contentTypes.utf8)))

        let rootRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
        </Relationships>
        """
        entries.append(.init(path: "_rels/.rels", data: Data(rootRels.utf8)))

        var wordRelsEntries = ""
        var bodyXML = ""
        var relCounter = 1
        var docPrId = 1

        bodyXML += paragraphXML(text: title, bold: true, sizeHalfPoints: 32)

        for (idx, page) in pages.enumerated() {
            bodyXML += paragraphXML(text: "— Trang \(idx + 1) —", bold: true, sizeHalfPoints: 22)

            let lines = page.text.components(separatedBy: .newlines)
            if lines.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                for line in lines {
                    bodyXML += paragraphXML(text: line, bold: false, sizeHalfPoints: 22)
                }
            }

            if let img = page.image, let jpg = img.jpegData(compressionQuality: 0.78) {
                let imgFilename = "page_\(idx + 1).jpg"
                entries.append(.init(path: "word/media/\(imgFilename)", data: jpg))
                let rId = "rId\(relCounter)"
                relCounter += 1
                wordRelsEntries += "  <Relationship Id=\"\(rId)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/image\" Target=\"media/\(imgFilename)\"/>\n"

                let maxWidthEMU: Int64 = 5_400_000
                let aspect = img.size.height / max(1, img.size.width)
                let heightEMU = Int64(Double(maxWidthEMU) * Double(aspect))
                bodyXML += imageParagraphXML(rId: rId, docPrId: docPrId, cx: maxWidthEMU, cy: heightEMU)
                docPrId += 1
            }

            if idx < pages.count - 1 {
                bodyXML += "<w:p><w:r><w:br w:type=\"page\"/></w:r></w:p>"
            }
        }

        let wordRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        \(wordRelsEntries)</Relationships>
        """
        entries.append(.init(path: "word/_rels/document.xml.rels", data: Data(wordRels.utf8)))

        let docXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
                    xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"
                    xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"
                    xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"
                    xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">
          <w:body>
            \(bodyXML)
            <w:sectPr/>
          </w:body>
        </w:document>
        """
        entries.append(.init(path: "word/document.xml", data: Data(docXML.utf8)))

        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(sanitize(title)).docx")
        try ZipHelper.createZip(entries: entries, to: outURL)
        return outURL
    }

    /// Xuất file Microsoft Excel chuẩn OOXML (.xlsx thật, đặt [Content_Types].xml ngay tại root ZIP).
    static func exportExcelXLSX(title: String, rows: [[String]]) throws -> URL {
        var entries: [ZipHelper.Entry] = []

        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
          <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
        </Types>
        """
        entries.append(.init(path: "[Content_Types].xml", data: Data(contentTypes.utf8)))

        let rootRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
        </Relationships>
        """
        entries.append(.init(path: "_rels/.rels", data: Data(rootRels.utf8)))

        let workbook = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
                  xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <sheets>
            <sheet name="PanadoraScan" sheetId="1" r:id="rId1"/>
          </sheets>
        </workbook>
        """
        entries.append(.init(path: "xl/workbook.xml", data: Data(workbook.utf8)))

        let xlRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
        </Relationships>
        """
        entries.append(.init(path: "xl/_rels/workbook.xml.rels", data: Data(xlRels.utf8)))

        var sheetDataXML = ""
        for (rIdx, row) in rows.enumerated() {
            let rNum = rIdx + 1
            var cellsXML = ""
            for (cIdx, val) in row.enumerated() {
                let ref = "\(excelColName(cIdx))\(rNum)"
                cellsXML += "<c r=\"\(ref)\" t=\"inlineStr\"><is><t>\(xmlEscape(val))</t></is></c>"
            }
            sheetDataXML += "<row r=\"\(rNum)\">\(cellsXML)</row>\n"
        }

        let sheetXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <sheetData>
            \(sheetDataXML)
          </sheetData>
        </worksheet>
        """
        entries.append(.init(path: "xl/worksheets/sheet1.xml", data: Data(sheetXML.utf8)))

        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(sanitize(title)).xlsx")
        try ZipHelper.createZip(entries: entries, to: outURL)
        return outURL
    }

    static func exportMarkdown(title: String, pagesText: [String]) throws -> URL {
        var md = "# \(title)\n\n"
        for (idx, body) in pagesText.enumerated() {
            md += "## Trang \(idx + 1)\n\n\(body)\n\n"
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(PDFService.sanitizeFilename(title)).md")
        try md.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @MainActor
    static func exportPDFFromMarkdown(title: String, markdown: String) throws -> URL {
        let html = markdownToHTML(title: title, markdown: markdown)
        let formatter = UIMarkupTextPrintFormatter(markupText: html)
        let renderer = UIPrintPageRenderer()
        renderer.addPrintFormatter(formatter, startingAtPageAt: 0)

        let a4Rect = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        let printable = a4Rect.insetBy(dx: 42, dy: 48)
        renderer.setValue(NSValue(cgRect: a4Rect), forKey: "paperRect")
        renderer.setValue(NSValue(cgRect: printable), forKey: "printableRect")

        let pdfData = NSMutableData()
        UIGraphicsBeginPDFContextToData(pdfData, a4Rect, nil)
        let pageCount = max(1, renderer.numberOfPages)
        renderer.prepare(forDrawingPages: NSRange(location: 0, length: pageCount))
        for i in 0..<pageCount {
            UIGraphicsBeginPDFPage()
            renderer.drawPage(at: i, in: UIGraphicsGetPDFContextBounds())
        }
        UIGraphicsEndPDFContext()

        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(PDFService.sanitizeFilename(title)).pdf")
        try? FileManager.default.removeItem(at: outURL)
        try (pdfData as Data).write(to: outURL, options: [.atomic])
        return outURL
    }

    private static func markdownToHTML(title: String, markdown: String) -> String {
        var body = ""
        var inList = false
        var inCode = false

        func closeList() {
            if inList { body += "</ul>"; inList = false }
        }

        for rawLine in markdown.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                closeList()
                if inCode { body += "</pre>"; inCode = false }
                else { body += "<pre>"; inCode = true }
                continue
            }
            if inCode {
                body += htmlEscape(rawLine) + "\n"
                continue
            }
            if trimmed.isEmpty {
                closeList()
                continue
            }
            if trimmed.hasPrefix("### ") {
                closeList()
                body += "<h3>\(inlineMD(String(trimmed.dropFirst(4))))</h3>"
            } else if trimmed.hasPrefix("## ") {
                closeList()
                body += "<h2>\(inlineMD(String(trimmed.dropFirst(3))))</h2>"
            } else if trimmed.hasPrefix("# ") {
                closeList()
                body += "<h1>\(inlineMD(String(trimmed.dropFirst(2))))</h1>"
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                if !inList { body += "<ul>"; inList = true }
                body += "<li>\(inlineMD(String(trimmed.dropFirst(2))))</li>"
            } else if trimmed == "---" || trimmed == "***" {
                closeList()
                body += "<hr/>"
            } else {
                closeList()
                body += "<p>\(inlineMD(trimmed))</p>"
            }
        }
        closeList()
        if inCode { body += "</pre>" }

        return """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"><title>\(htmlEscape(title))</title>
        <style>
        body{font-family:-apple-system,Helvetica,Arial,sans-serif;font-size:13pt;line-height:1.55;color:#111;}
        h1{font-size:20pt;color:#0f766e;border-bottom:1.5px solid #cbd5e1;padding-bottom:6px;margin-top:0;}
        h2{font-size:16pt;color:#1e293b;margin-top:16px;}
        h3{font-size:13.5pt;color:#334155;margin-top:12px;}
        ul{padding-left:20px;} li{margin:4px 0;}
        pre{background:#f1f5f9;padding:10px;border-radius:6px;font-family:Menlo,monospace;font-size:10.5pt;white-space:pre-wrap;}
        code{background:#f1f5f9;padding:1px 4px;border-radius:3px;font-family:Menlo,monospace;}
        hr{border:none;border-top:1px solid #cbd5e1;margin:14px 0;}
        </style></head><body>\(body)</body></html>
        """
    }

    private static func inlineMD(_ text: String) -> String {
        var s = htmlEscape(text)
        s = s.replacingOccurrences(of: #"\*\*(.+?)\*\*"#, with: "<strong>$1</strong>", options: .regularExpression)
        s = s.replacingOccurrences(of: #"`([^`]+)`"#, with: "<code>$1</code>", options: .regularExpression)
        return s
    }

    private static func htmlEscape(_ str: String) -> String {
        str.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    @MainActor
    static func printPDF(url: URL, jobName: String) {
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = jobName
        controller.printInfo = info
        controller.printingItem = url
        controller.present(animated: true)
    }

    // MARK: - XML Helpers

    private static func paragraphXML(text: String, bold: Bool, sizeHalfPoints: Int) -> String {
        let bTag = bold ? "<w:b/>" : ""
        let escaped = xmlEscape(text)
        return """
        <w:p>
          <w:r>
            <w:rPr>\(bTag)<w:sz w:val="\(sizeHalfPoints)"/><w:szCs w:val="\(sizeHalfPoints)"/></w:rPr>
            <w:t xml:space="preserve">\(escaped)</w:t>
          </w:r>
        </w:p>
        """
    }

    private static func imageParagraphXML(rId: String, docPrId: Int, cx: Int64, cy: Int64) -> String {
        """
        <w:p>
          <w:r>
            <w:drawing>
              <wp:inline distT="0" distB="0" distL="0" distR="0">
                <wp:extent cx="\(cx)" cy="\(cy)"/>
                <wp:docPr id="\(docPrId)" name="PageImage\(docPrId)"/>
                <a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
                  <a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">
                    <pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">
                      <pic:nvPicPr>
                        <pic:cNvPr id="\(docPrId)" name="PageImage\(docPrId)"/>
                        <pic:cNvPicPr/>
                      </pic:nvPicPr>
                      <pic:blipFill>
                        <a:blip r:embed="\(rId)"/>
                        <a:stretch><a:fillRect/></a:stretch>
                      </pic:blipFill>
                      <pic:spPr>
                        <a:xfrm><a:off x="0" y="0"/><a:ext cx="\(cx)" cy="\(cy)"/></a:xfrm>
                        <a:prstGeom prst="rect"><a:avLst/></a:prstGeom>
                      </pic:spPr>
                    </pic:pic>
                  </a:graphicData>
                </a:graphic>
              </wp:inline>
            </w:drawing>
          </w:r>
        </w:p>
        """
    }

    private static func excelColName(_ index: Int) -> String {
        var idx = index
        var name = ""
        repeat {
            name = String(UnicodeScalar(65 + (idx % 26))!) + name
            idx = (idx / 26) - 1
        } while idx >= 0
        return name
    }

    private static func xmlEscape(_ str: String) -> String {
        str.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private static func sanitize(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let s = name.components(separatedBy: invalid).joined(separator: "_").trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? "PanadoraScan_Export" : s
    }
}
