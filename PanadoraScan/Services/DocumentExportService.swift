import Foundation
import UIKit

enum DocumentExportService {
    /// Xuất file Microsoft Word chuẩn OOXML (.docx thật, nhúng cả chữ OCR và ảnh từng trang).
    static func exportWordDOCX(title: String, pages: [(text: String, image: UIImage?)]) throws -> URL {
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("DOCX_\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: workDir) }

        let relsDir = workDir.appendingPathComponent("_rels", isDirectory: true)
        let wordDir = workDir.appendingPathComponent("word", isDirectory: true)
        let wordRelsDir = wordDir.appendingPathComponent("_rels", isDirectory: true)
        let mediaDir = wordDir.appendingPathComponent("media", isDirectory: true)

        try fm.createDirectory(at: relsDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: wordRelsDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: mediaDir, withIntermediateDirectories: true)

        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          <Default Extension="jpg" ContentType="image/jpeg"/>
          <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
        </Types>
        """
        try contentTypes.write(to: workDir.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)

        let rootRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
        </Relationships>
        """
        try rootRels.write(to: relsDir.appendingPathComponent(".rels"), atomically: true, encoding: .utf8)

        var wordRelsEntries = ""
        var bodyXML = ""
        var relCounter = 1
        var docPrId = 1

        bodyXML += paragraphXML(text: title, bold: true, sizeHalfPoints: 32)

        for (idx, page) in pages.enumerated() {
            bodyXML += paragraphXML(text: "— Trang \(idx + 1) —", bold: true, sizeHalfPoints: 22)

            let lines = page.text.components(separatedBy: .newlines)
            let hasText = lines.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            if hasText {
                for line in lines {
                    bodyXML += paragraphXML(text: line, bold: false, sizeHalfPoints: 22)
                }
            }

            if let img = page.image, let jpg = img.jpegData(compressionQuality: 0.78) {
                let imgFilename = "page_\(idx + 1).jpg"
                try jpg.write(to: mediaDir.appendingPathComponent(imgFilename), options: [.atomic])
                let rId = "rId\(relCounter)"
                relCounter += 1
                wordRelsEntries += """
                  <Relationship Id="\(rId)" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/\(imgFilename)"/>\n
                """
                let maxWidthEMU: Int64 = 5_400_000 // ~15 cm vừa khổ A4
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
        try wordRels.write(to: wordRelsDir.appendingPathComponent("document.xml.rels"), atomically: true, encoding: .utf8)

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
        try docXML.write(to: wordDir.appendingPathComponent("document.xml"), atomically: true, encoding: .utf8)

        let outURL = fm.temporaryDirectory.appendingPathComponent("\(sanitize(title)).docx")
        try ZipHelper.zipDirectory(workDir, to: outURL)
        return outURL
    }

    /// Xuất file Microsoft Excel chuẩn OOXML (.xlsx thật với từng ô hàng/cột).
    static func exportExcelXLSX(title: String, rows: [[String]]) throws -> URL {
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("XLSX_\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: workDir) }

        let relsDir = workDir.appendingPathComponent("_rels", isDirectory: true)
        let xlDir = workDir.appendingPathComponent("xl", isDirectory: true)
        let xlRelsDir = xlDir.appendingPathComponent("_rels", isDirectory: true)
        let sheetsDir = xlDir.appendingPathComponent("worksheets", isDirectory: true)

        try fm.createDirectory(at: relsDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: xlRelsDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: sheetsDir, withIntermediateDirectories: true)

        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
          <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
        </Types>
        """
        try contentTypes.write(to: workDir.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)

        let rootRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
        </Relationships>
        """
        try rootRels.write(to: relsDir.appendingPathComponent(".rels"), atomically: true, encoding: .utf8)

        let workbook = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
                  xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <sheets>
            <sheet name="PanadoraScan" sheetId="1" r:id="rId1"/>
          </sheets>
        </workbook>
        """
        try workbook.write(to: xlDir.appendingPathComponent("workbook.xml"), atomically: true, encoding: .utf8)

        let xlRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
        </Relationships>
        """
        try xlRels.write(to: xlRelsDir.appendingPathComponent("workbook.xml.rels"), atomically: true, encoding: .utf8)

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
        try sheetXML.write(to: sheetsDir.appendingPathComponent("sheet1.xml"), atomically: true, encoding: .utf8)

        let outURL = fm.temporaryDirectory.appendingPathComponent("\(sanitize(title)).xlsx")
        try ZipHelper.zipDirectory(workDir, to: outURL)
        return outURL
    }

    /// Xuất file Markdown (.md)
    static func exportMarkdown(title: String, pagesText: [String]) throws -> URL {
        var md = "# \(title)\n\n"
        for (idx, body) in pagesText.enumerated() {
            md += "## Trang \(idx + 1)\n\n\(body)\n\n"
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(sanitize(title)).md")
        try md.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// In không dây qua AirPrint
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
