import SwiftUI

enum CSTheme {
    /// CamScanner signature emerald-teal (#19BC9C)
    static let teal = Color(red: 0.098, green: 0.737, blue: 0.612)
    static let tealDark = Color(red: 0.067, green: 0.569, blue: 0.471)
    static let navy = Color(red: 0.114, green: 0.141, blue: 0.188)
    static let goldBadge = Color(red: 0.96, green: 0.65, blue: 0.14)
    static let cardBg = Color(uiColor: .secondarySystemGroupedBackground)
    static let groupedBg = Color(uiColor: .systemGroupedBackground)
}

enum CameraCaptureMode: String, CaseIterable, Identifiable {
    case document = "Tài liệu"
    case idCard = "CCCD / Thẻ"
    case book = "Sách (2 trang)"
    case ocr = "Trích chữ"
    case idPhoto = "Ảnh thẻ"
    case whiteboard = "Bảng / PPT"
    case watermark = "Đóng dấu giờ"
    case counter = "Đếm vật"
    case qr = "Mã QR"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .document: return "doc.viewfinder"
        case .idCard: return "person.text.rectangle"
        case .book: return "book.pages"
        case .ocr: return "text.viewfinder"
        case .idPhoto: return "person.crop.rectangle"
        case .whiteboard: return "rectangle.on.rectangle"
        case .watermark: return "clock.badge.checkmark"
        case .counter: return "number.circle"
        case .qr: return "qrcode.viewfinder"
        }
    }
}
