import Foundation
import PDFKit
import UIKit

enum PDFImportError: LocalizedError {
    case passwordRequired
    case wrongPassword
    case unreadable
    case empty

    var errorDescription: String? {
        switch self {
        case .passwordRequired:
            return "File PDF này đang được bảo vệ bằng mật khẩu."
        case .wrongPassword:
            return "Mật khẩu PDF không đúng. Hãy thử lại."
        case .unreadable:
            return "Không đọc được file PDF này (tệp hỏng hoặc định dạng không hỗ trợ)."
        case .empty:
            return "File PDF không có trang nào."
        }
    }
}

enum PDFService {
    static func generatePDF(
        images: [UIImage],
        paperSize: PDFPaperSize,
        quality: PDFQuality,
        watermarkText: String? = nil,
        password: String? = nil,
        filename: String
    ) throws -> URL {
        guard !images.isEmpty else {
            throw NSError(domain: "PanadoraScan", code: 2001, userInfo: [NSLocalizedDescriptionKey: "Không có trang nào để xuất PDF."])
        }

        let cleanName = sanitizeFilename(filename)
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(cleanName).pdf")
        try? FileManager.default.removeItem(at: outputURL)

        let compressedImages: [UIImage] = images.compactMap { img in
            let norm = ImageProcessor.normalizeOrientation(img)
            guard let data = norm.jpegData(compressionQuality: quality.jpegQuality),
                  let rehydrated = UIImage(data: data) else {
                return norm
            }
            return rehydrated
        }

        let firstSize = paperSize.pageSizePoints ?? compressedImages[0].size
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: firstSize))
        let pdfData = renderer.pdfData { ctx in
            for img in compressedImages {
                let pageBounds: CGRect
                if let fixed = paperSize.pageSizePoints {
                    let isLandscape = img.size.width > img.size.height
                    let oriented = isLandscape
                        ? CGSize(width: fixed.height, height: fixed.width)
                        : fixed
                    pageBounds = CGRect(origin: .zero, size: oriented)
                } else {
                    pageBounds = CGRect(origin: .zero, size: img.size)
                }

                ctx.beginPage(withBounds: pageBounds, pageInfo: [:])
                drawAspectFit(image: img, in: pageBounds)

                if let wm = watermarkText?.trimmingCharacters(in: .whitespacesAndNewlines), !wm.isEmpty {
                    drawWatermark(text: wm, in: pageBounds, cgContext: ctx.cgContext)
                }
            }
        }

        let cleanPassword = password?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !cleanPassword.isEmpty, let pdfDoc = PDFDocument(data: pdfData) {
            let options: [PDFDocumentWriteOption: Any] = [
                .userPasswordOption: cleanPassword,
                .ownerPasswordOption: cleanPassword
            ]
            if pdfDoc.write(to: outputURL, withOptions: options) {
                return outputURL
            }
        }

        try pdfData.write(to: outputURL, options: [.atomic])
        return outputURL
    }

    static func importPDF(from url: URL, password: String? = nil, renderScale: CGFloat = 2.0) throws -> [UIImage] {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }

        let pdfData = try Data(contentsOf: url)
        guard let pdfDoc = PDFDocument(data: pdfData) else {
            throw PDFImportError.unreadable
        }

        if pdfDoc.isLocked {
            if let password, !password.isEmpty {
                if !pdfDoc.unlock(withPassword: password) {
                    throw PDFImportError.wrongPassword
                }
            } else {
                throw PDFImportError.passwordRequired
            }
        }

        guard pdfDoc.pageCount > 0 else {
            throw PDFImportError.empty
        }

        let maxSide: CGFloat = 2000
        var pages: [UIImage] = []
        pages.reserveCapacity(pdfDoc.pageCount)

        for idx in 0..<pdfDoc.pageCount {
            autoreleasepool {
                guard let page = pdfDoc.page(at: idx) else { return }
                let rawBox = page.bounds(for: .cropBox)
                let rot = ((page.rotation % 360) + 360) % 360
                let orientedBoxSize = (rot == 90 || rot == 270)
                    ? CGSize(width: rawBox.height, height: rawBox.width)
                    : rawBox.size
                guard orientedBoxSize.width > 0, orientedBoxSize.height > 0 else { return }

                let desiredW = orientedBoxSize.width * renderScale
                let desiredH = orientedBoxSize.height * renderScale
                let capRatio = min(1.0, maxSide / max(desiredW, desiredH))
                let targetSize = CGSize(
                    width: round(desiredW * capRatio),
                    height: round(desiredH * capRatio)
                )

                // page.thumbnail tự xử lý /Rotate (90/180/270) và /CropBox chuẩn theo PDFKit
                let thumb = page.thumbnail(of: targetSize, for: .cropBox)
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                let flattened = UIGraphicsImageRenderer(size: thumb.size, format: format).image { ctx in
                    UIColor.white.setFill()
                    ctx.fill(CGRect(origin: .zero, size: thumb.size))
                    thumb.draw(in: CGRect(origin: .zero, size: thumb.size))
                }
                pages.append(flattened)
            }
        }
        return pages
    }

    static func importFileAsync(from url: URL, password: String? = nil) async throws -> (title: String, images: [UIImage]) {
        try await Task.detached(priority: .userInitiated) {
            let ext = url.pathExtension.lowercased()
            let title = url.deletingPathExtension().lastPathComponent
            if ext == "pdf" {
                let pages = try importPDF(from: url, password: password)
                return (title: title, images: pages)
            } else {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url)
                if let img = UIImage(data: data) {
                    return (title: title, images: [img])
                }
                let pages = try importPDF(from: url, password: password)
                return (title: title, images: pages)
            }
        }.value
    }

    private static func drawAspectFit(image: UIImage, in bounds: CGRect) {
        guard image.size.width > 0, image.size.height > 0 else { return }
        let ratio = min(bounds.width / image.size.width, bounds.height / image.size.height)
        let target = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        let rect = CGRect(
            x: bounds.midX - target.width / 2,
            y: bounds.midY - target.height / 2,
            width: target.width,
            height: target.height
        )
        image.draw(in: rect)
    }

    private static func drawWatermark(text: String, in bounds: CGRect, cgContext: CGContext) {
        cgContext.saveGState()
        cgContext.translateBy(x: bounds.midX, y: bounds.midY)
        cgContext.rotate(by: -.pi / 5)

        let fontSize = max(18, min(bounds.width, bounds.height) * 0.06)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: UIColor.systemGray.withAlphaComponent(0.28)
        ]
        let nsText = text as NSString
        let textSize = nsText.size(withAttributes: attrs)
        nsText.draw(at: CGPoint(x: -textSize.width / 2, y: -textSize.height / 2), withAttributes: attrs)
        cgContext.restoreGState()
    }

    static func sanitizeFilename(_ raw: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let cleaned = raw.components(separatedBy: invalid).joined(separator: "_").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "PanadoraScan_Export" : cleaned
    }
}
