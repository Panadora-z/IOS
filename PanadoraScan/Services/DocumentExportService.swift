import Foundation
import UIKit

enum DocumentExportService {
    /// Xuất file Word (.rtf tương thích Microsoft Word / Pages / WPS, hỗ trợ đầy đủ dấu Tiếng Việt)
    static func exportWordDocument(title: String, pagesText: [String]) throws -> URL {
        let joined = pagesText.enumerated().map { idx, text in
            "--- Trang \(idx + 1) ---\n\n\(text)"
        }.joined(separator: "\n\n")

        let attr = NSMutableAttributedString()
        let titleAttr = NSAttributedString(
            string: "\(title)\n\n",
            attributes: [
                .font: UIFont.boldSystemFont(ofSize: 18),
                .foregroundColor: UIColor.black
            ]
        )
        let bodyAttr = NSAttributedString(
            string: joined,
            attributes: [
                .font: UIFont.systemFont(ofSize: 12),
                .foregroundColor: UIColor.black
            ]
        )
        attr.append(titleAttr)
        attr.append(bodyAttr)

        let data = try attr.data(
            from: NSRange(location: 0, length: attr.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
        let clean = sanitize(title)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(clean).rtf")
        try data.write(to: url, options: [.atomic])
        return url
    }

    /// Xuất file bảng tính Excel (.csv có UTF-8 BOM để Excel mở không lỗi tiếng Việt)
    static func exportExcelCSV(title: String, rows: [[String]]) throws -> URL {
        var csv = "\u{FEFF}" // UTF-8 BOM
        for row in rows {
            let escaped = row.map { cell -> String in
                let c = cell.replacingOccurrences(of: "\"", with: "\"\"")
                return "\"\(c)\""
            }
            csv += escaped.joined(separator: ",") + "\r\n"
        }

        let clean = sanitize(title)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(clean).csv")
        try csv.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Xuất file Markdown (.md)
    static func exportMarkdown(title: String, pagesText: [String]) throws -> URL {
        var md = "# \(title)\n\n"
        for (idx, body) in pagesText.enumerated() {
            md += "## Trang \(idx + 1)\n\n\(body)\n\n"
        }
        let clean = sanitize(title)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(clean).md")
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

    private static func sanitize(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let s = name.components(separatedBy: invalid).joined(separator: "_").trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? "PanadoraScan_Export" : s
    }
}
