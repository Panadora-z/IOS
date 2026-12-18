import Foundation

enum ScanFilterType: String, Codable, CaseIterable, Identifiable {
    case original
    case magicColor
    case noShadow
    case lighten = "brighten"
    case blackAndWhite
    case eco
    case whiteboard
    case grayscale

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ScanFilterType(rawValue: raw) ?? .magicColor
    }

    var title: String {
        switch self {
        case .original: return "Bản gốc"
        case .magicColor: return "Tăng cường"
        case .noShadow: return "Không Bóng"
        case .lighten: return "Làm sáng"
        case .blackAndWhite: return "Đen & Trắng"
        case .eco: return "Sinh thái"
        case .whiteboard: return "Bảng / PPT"
        case .grayscale: return "Thang độ xám"
        }
    }

    var systemImage: String {
        switch self {
        case .original: return "photo"
        case .magicColor: return "wand.and.stars"
        case .noShadow: return "sun.min.fill"
        case .lighten: return "sun.max"
        case .blackAndWhite: return "circle.lefthalf.filled"
        case .eco: return "leaf"
        case .whiteboard: return "rectangle.on.rectangle"
        case .grayscale: return "camera.filters"
        }
    }
}

struct DocumentQuad: Codable, Hashable {
    var topLeft: CGPoint
    var topRight: CGPoint
    var bottomRight: CGPoint
    var bottomLeft: CGPoint

    static let full = DocumentQuad(
        topLeft: CGPoint(x: 0.08, y: 0.08),
        topRight: CGPoint(x: 0.92, y: 0.08),
        bottomRight: CGPoint(x: 0.92, y: 0.92),
        bottomLeft: CGPoint(x: 0.08, y: 0.92)
    )
}

enum IDPhotoBackground: String, CaseIterable, Identifiable {
    case white = "Nền Trắng"
    case blue = "Nền Xanh"
    case red = "Nền Đỏ"

    var id: String { rawValue }
}

enum IDPhotoSizePreset: String, CaseIterable, Identifiable {
    case size3x4 = "3 × 4 cm"
    case size4x6 = "4 × 6 cm"
    case size2x2Inch = "2 × 2 inch (Visa)"

    var id: String { rawValue }

    var aspectRatio: CGFloat {
        switch self {
        case .size3x4: return 3.0 / 4.0
        case .size4x6: return 4.0 / 6.0
        case .size2x2Inch: return 1.0
        }
    }
}

enum CollageLayoutOption: String, CaseIterable, Identifiable {
    case grid1x2 = "1 × 2 (2 trang ngang)"
    case grid2x1 = "2 × 1 (2 trang dọc)"
    case grid2x2 = "2 × 2 (4 trang / A4)"
    case grid2x3 = "2 × 3 (6 trang / A4)"
    case grid3x3 = "3 × 3 (9 trang / A4)"

    var id: String { rawValue }

    var rows: Int {
        switch self {
        case .grid1x2: return 1
        case .grid2x1: return 2
        case .grid2x2: return 2
        case .grid2x3: return 3
        case .grid3x3: return 3
        }
    }

    var cols: Int {
        switch self {
        case .grid1x2: return 2
        case .grid2x1: return 1
        case .grid2x2: return 2
        case .grid2x3: return 2
        case .grid3x3: return 3
        }
    }

    var capacity: Int { rows * cols }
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
        case .compact: return "Siêu nhẹ (48%)"
        }
    }

    var jpegQuality: CGFloat {
        switch self {
        case .high: return 0.92
        case .medium: return 0.72
        case .compact: return 0.48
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
    var colorHex: String = "#19BC9C"
}

struct ScanPage: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var originalFilename: String
    var processedFilename: String
    var filter: ScanFilterType = .magicColor
    var rotationDegrees: Int = 0
    var ocrText: String = ""
    var createdAt: Date = Date()
    var revision: Int = 0

    enum CodingKeys: String, CodingKey {
        case id, originalFilename, processedFilename, filter, rotationDegrees, ocrText, createdAt, revision
    }

    init(
        id: UUID = UUID(),
        originalFilename: String,
        processedFilename: String,
        filter: ScanFilterType = .magicColor,
        rotationDegrees: Int = 0,
        ocrText: String = "",
        createdAt: Date = Date(),
        revision: Int = 0
    ) {
        self.id = id
        self.originalFilename = originalFilename
        self.processedFilename = processedFilename
        self.filter = filter
        self.rotationDegrees = rotationDegrees
        self.ocrText = ocrText
        self.createdAt = createdAt
        self.revision = revision
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        originalFilename = try c.decode(String.self, forKey: .originalFilename)
        processedFilename = try c.decode(String.self, forKey: .processedFilename)
        filter = try c.decodeIfPresent(ScanFilterType.self, forKey: .filter) ?? .magicColor
        rotationDegrees = try c.decodeIfPresent(Int.self, forKey: .rotationDegrees) ?? 0
        ocrText = try c.decodeIfPresent(String.self, forKey: .ocrText) ?? ""
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        revision = try c.decodeIfPresent(Int.self, forKey: .revision) ?? 0
    }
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
