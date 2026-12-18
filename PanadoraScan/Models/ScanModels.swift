import Foundation

enum ScanFilterType: String, Codable, CaseIterable, Identifiable {
    case original
    case magicColor
    case blackAndWhite
    case grayscale
    case brighten

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "Ảnh gốc"
        case .magicColor: return "Tăng nét màu"
        case .blackAndWhite: return "Đen trắng"
        case .grayscale: return "Thang xám"
        case .brighten: return "Làm sáng"
        }
    }

    var systemImage: String {
        switch self {
        case .original: return "photo"
        case .magicColor: return "wand.and.stars"
        case .blackAndWhite: return "circle.lefthalf.filled"
        case .grayscale: return "camera.filters"
        case .brighten: return "sun.max"
        }
    }
}

enum PDFPaperSize: String, Codable, CaseIterable, Identifiable {
    case fit
    case a4
    case letter

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fit: return "Vừa ảnh gốc"
        case .a4: return "Khổ A4"
        case .letter: return "US Letter"
        }
    }

    var pageSizePoints: CGSize? {
        switch self {
        case .fit: return nil
        case .a4: return CGSize(width: 595.2, height: 841.8)
        case .letter: return CGSize(width: 612.0, height: 792.0)
        }
    }
}

enum PDFQuality: String, Codable, CaseIterable, Identifiable {
    case high
    case medium
    case compact

    var id: String { rawValue }

    var title: String {
        switch self {
        case .high: return "Nét cao (92%)"
        case .medium: return "Cân bằng (72%)"
        case .compact: return "Nhẹ dung lượng (50%)"
        }
    }

    var jpegQuality: CGFloat {
        switch self {
        case .high: return 0.92
        case .medium: return 0.72
        case .compact: return 0.50
        }
    }
}

enum OCRLanguageOption: String, Codable, CaseIterable, Identifiable {
    case vietnameseEnglish
    case englishOnly
    case multilingual

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vietnameseEnglish: return "Tiếng Việt + Anh"
        case .englishOnly: return "Chỉ Tiếng Anh"
        case .multilingual: return "Đa ngôn ngữ (Việt/Anh/Trung/Nhật/Hàn)"
        }
    }

    var recognitionLanguages: [String] {
        switch self {
        case .vietnameseEnglish: return ["vi-VN", "en-US"]
        case .englishOnly: return ["en-US"]
        case .multilingual: return ["vi-VN", "en-US", "zh-Hans", "ja-JP", "ko-KR"]
        }
    }
}

enum DocumentSortOrder: String, CaseIterable, Identifiable {
    case updatedDesc
    case createdDesc
    case titleAsc
    case pagesDesc

    var id: String { rawValue }

    var title: String {
        switch self {
        case .updatedDesc: return "Mới sửa gần đây"
        case .createdDesc: return "Ngày tạo mới nhất"
        case .titleAsc: return "Tên A → Z"
        case .pagesDesc: return "Nhiều trang nhất"
        }
    }
}

struct ScanFolder: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var createdAt: Date = Date()
    var isLocked: Bool = false
    var colorHex: String = "#147AF5"
}

struct ScanPage: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var originalFilename: String
    var processedFilename: String
    var filter: ScanFilterType = .magicColor
    var rotationDegrees: Int = 0
    var ocrText: String = ""
    var createdAt: Date = Date()
}

struct ScanDocument: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String
    var folderId: UUID?
    var tags: [String] = []
    var pages: [ScanPage] = []
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var isPinned: Bool = false

    var searchableText: String {
        ([title] + tags + pages.map(\.ocrText)).joined(separator: "\n")
    }
}

struct SavedSignature: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var filename: String
    var createdAt: Date = Date()
}

struct AppSettings: Codable {
    var defaultFilter: ScanFilterType = .magicColor
    var defaultOCRLanguage: OCRLanguageOption = .vietnameseEnglish
    var autoRunOCR: Bool = true
    var appLockEnabled: Bool = false
    var defaultPaperSize: PDFPaperSize = .a4
    var defaultPDFQuality: PDFQuality = .high
}

struct LibraryArchivePayload: Codable {
    var documents: [ScanDocument]
    var folders: [ScanFolder]
    var signatures: [SavedSignature]
    var settings: AppSettings
}
