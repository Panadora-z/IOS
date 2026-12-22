import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ToolsHubView: View {
    @EnvironmentObject private var store: DocumentStore

    let onOpenCamera: (CameraCaptureMode) -> Void
    let onOpenDocument: (UUID) -> Void

    private enum ToolSheet: Identifiable {
        case idCard, qr, idPhoto, counter, collage, pdfPicker, merge, extract, signatures, quickOCR, webToPDF, markdownToPDF
        case docAction(DocumentActionKind)

        var id: String {
            switch self {
            case .idCard: return "idCard"
            case .qr: return "qr"
            case .idPhoto: return "idPhoto"
            case .counter: return "counter"
            case .collage: return "collage"
            case .pdfPicker: return "pdfPicker"
            case .merge: return "merge"
            case .extract: return "extract"
            case .signatures: return "signatures"
            case .quickOCR: return "quickOCR"
            case .webToPDF: return "webToPDF"
            case .markdownToPDF: return "markdownToPDF"
            case .docAction(let k): return "action_\(k.rawValue)"
            }
        }
    }

    @State private var activeSheet: ToolSheet?
    @State private var isImporting = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []

    @State private var alertMessage: String?
    @State private var pendingLockedPDFURL: URL?
    @State private var pdfPasswordInput = ""
    @State private var pdfPasswordMessage = "Nhập mật khẩu để mở file PDF này."

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                sectionHeader("Chế độ Quét CamScanner")
                LazyVGrid(columns: columns, spacing: 12) {
                    ToolTile(title: "Quét thông minh", subtitle: "Camera & kéo 4 góc", icon: "doc.viewfinder.fill", color: CSTheme.teal) {
                        onOpenCamera(.document)
                    }
                    ToolTile(title: "Quét CCCD / Thẻ", subtitle: "Ghép 2 mặt lên A4", icon: "person.text.rectangle.fill", color: .indigo) {
                        activeSheet = .idCard
                    }
                    ToolTile(title: "Quét Sách", subtitle: "Tự cắt đôi Trái/Phải", icon: "book.fill", color: .orange) {
                        onOpenCamera(.book)
                    }
                    ToolTile(title: "Chụp Ảnh Thẻ", subtitle: "Nền Trắng / Xanh / Đỏ", icon: "person.crop.square.fill", color: .purple) {
                        activeSheet = .idPhoto
                    }
                    ToolTile(title: "Bảng / PPT", subtitle: "Tăng nét chống lóa", icon: "rectangle.on.rectangle", color: .blue) {
                        onOpenCamera(.whiteboard)
                    }
                    ToolTile(title: "Camera Dấu Giờ", subtitle: "Đóng ngày giờ chụp", icon: "clock.badge.checkmark", color: .brown) {
                        onOpenCamera(.watermark)
                    }
                }

                sectionHeader("Chuyển đổi & OCR Offline")
                LazyVGrid(columns: columns, spacing: 12) {
                    ToolTile(title: "Trích chữ OCR", subtitle: "Tiếng Việt & đa ngữ", icon: "text.viewfinder", color: .cyan) {
                        activeSheet = .quickOCR
                    }
                    ToolTile(title: "Sang Word (.docx)", subtitle: "Chữ OCR & ảnh trang", icon: "doc.text.fill", color: .blue) {
                        activeSheet = .docAction(.word)
                    }
                    ToolTile(title: "Sang Excel (.xlsx)", subtitle: "Bảng tính chuẩn Excel", icon: "tablecells.fill", color: .green) {
                        activeSheet = .docAction(.excel)
                    }
                    ToolTile(title: "Web sang PDF", subtitle: "Lưu trang web thành PDF", icon: "globe", color: .indigo) {
                        activeSheet = .webToPDF
                    }
                    ToolTile(title: "PDF sang Ảnh rời", subtitle: "Xuất từng trang JPEG", icon: "photo.stack.fill", color: .orange) {
                        activeSheet = .docAction(.images)
                    }
                    ToolTile(title: "Xuất Markdown", subtitle: "Định dạng .md sạch sẽ", icon: "doc.plaintext.fill", color: .purple) {
                        activeSheet = .docAction(.markdown)
                    }
                    ToolTile(title: "Markdown → PDF", subtitle: "Soạn hoặc mở .md sang PDF", icon: "doc.richtext.fill", color: .mint) {
                        activeSheet = .markdownToPDF
                    }
                    PhotosPicker(selection: $selectedPhotoItems, maxSelectionCount: 30, matching: .images) {
                        ToolTileLabel(title: "Ảnh thành PDF", subtitle: "Chọn nhiều ảnh", icon: "photo.on.rectangle.angled", color: .teal)
                    }
                    .buttonStyle(.plain)
                    ToolTile(title: "Nhập file PDF", subtitle: "Mở PDF từ Tệp", icon: "folder.badge.plus", color: .red) {
                        activeSheet = .pdfPicker
                    }
                }

                sectionHeader("Công cụ PDF & Ký tên")
                LazyVGrid(columns: columns, spacing: 12) {
                    ToolTile(title: "Nén & Khóa PDF", subtitle: "Giảm dung lượng / Mật khẩu", icon: "lock.doc.fill", color: .red) {
                        activeSheet = .docAction(.pdfCompressAndLock)
                    }
                    ToolTile(title: "Gộp PDF / File", subtitle: "Nối nhiều bộ thành 1", icon: "doc.on.doc.fill", color: .purple) {
                        activeSheet = .merge
                    }
                    ToolTile(title: "Tách trang", subtitle: "Rút trang ra bộ mới", icon: "scissors", color: .orange) {
                        activeSheet = .extract
                    }
                    ToolTile(title: "Ghép Collage", subtitle: "2×2, 2×3, 3×3 lên A4", icon: "rectangle.grid.2x2.fill", color: .pink) {
                        activeSheet = .collage
                    }
                    ToolTile(title: "Xuất Ảnh dài", subtitle: "Nối các trang thành 1 ảnh", icon: "rectangle.split.1x2.fill", color: .teal) {
                        activeSheet = .docAction(.longImage)
                    }
                    ToolTile(title: "Chữ ký tay", subtitle: "Vẽ & lưu nhiều mẫu", icon: "signature", color: .mint) {
                        activeSheet = .signatures
                    }
                    ToolTile(title: "In AirPrint", subtitle: "In không dây trực tiếp", icon: "printer.fill", color: .gray) {
                        activeSheet = .docAction(.airPrint)
                    }
                }

                sectionHeader("Tiện ích thông minh")
                LazyVGrid(columns: columns, spacing: 12) {
                    ToolTile(title: "Đếm vật thể", subtitle: "Chạm đếm & tự nhận", icon: "number.circle.fill", color: .blue) {
                        activeSheet = .counter
                    }
                    ToolTile(title: "Quét mã QR", subtitle: "Đọc mã & mở link", icon: "qrcode.viewfinder", color: .green) {
                        activeSheet = .qr
                    }
                }
            }
            .padding()
        }
        .overlay {
            if isImporting {
                ProgressView("Đang nhập tài liệu...")
                    .padding(18)
                    .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .background(CSTheme.groupedBg)
        .navigationTitle("Trung tâm Công cụ")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .idCard: IDCardScanSheet()
            case .qr: QRScannerView()
            case .idPhoto: IDPhotoView()
            case .counter: PhotoCounterView()
            case .collage: CollageToolView()
            case .pdfPicker:
                DocumentPickerView(contentTypes: [.pdf, .image], allowsMultipleSelection: false) { urls in
                    activeSheet = nil
                    if let first = urls.first {
                        importExternalFile(first)
                    }
                } onCancel: {
                    activeSheet = nil
                }
            case .merge: MergeDocumentsSheet()
            case .extract: ExtractPagesSheet()
            case .signatures: SignatureManagerSheet()
            case .quickOCR: QuickOCRSheet()
            case .webToPDF: WebToPDFView()
            case .markdownToPDF: MarkdownToPDFSheet()
            case .docAction(let kind): DocumentActionPickerSheet(kind: kind)
            }
        }
        .onChange(of: selectedPhotoItems) { items in
            guard !items.isEmpty else { return }
            isImporting = true
            Task {
                var imgs: [UIImage] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        imgs.append(img)
                    }
                }
                selectedPhotoItems = []
                isImporting = false
                if !imgs.isEmpty {
                    let doc = store.createDocument(images: imgs)
                    onOpenDocument(doc.id)
                }
            }
        }
        .alert("PDF có mật khẩu", isPresented: Binding(
            get: { pendingLockedPDFURL != nil },
            set: { if !$0 { pendingLockedPDFURL = nil; pdfPasswordInput = "" } }
        )) {
            SecureField("Mật khẩu PDF", text: $pdfPasswordInput)
            Button("Mở khóa") {
                if let url = pendingLockedPDFURL {
                    let pwd = pdfPasswordInput
                    pendingLockedPDFURL = nil
                    pdfPasswordInput = ""
                    importExternalFile(url, password: pwd)
                }
            }
            Button("Hủy", role: .cancel) {
                pendingLockedPDFURL = nil
                pdfPasswordInput = ""
            }
        } message: {
            Text(pdfPasswordMessage)
        }
        .alert("Thông báo", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("OK") { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.headline)
            .foregroundStyle(.primary)
    }

    private func importExternalFile(_ url: URL, password: String? = nil) {
        isImporting = true
        Task {
            do {
                let imported = try await PDFService.importFileAsync(from: url, password: password)
                let doc = store.createDocument(title: imported.title, images: imported.images, filter: .original)
                isImporting = false
                onOpenDocument(doc.id)
            } catch PDFImportError.passwordRequired {
                isImporting = false
                pdfPasswordMessage = "File PDF này có mật khẩu. Nhập mật khẩu để mở."
                pendingLockedPDFURL = url
            } catch PDFImportError.wrongPassword {
                isImporting = false
                pdfPasswordMessage = "Mật khẩu không đúng. Nhập lại mật khẩu PDF."
                pendingLockedPDFURL = url
            } catch {
                isImporting = false
                alertMessage = error.localizedDescription
            }
        }
    }
}

private struct ToolTile: View {
    let title: String
    let subtitle: String
    let icon: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ToolTileLabel(title: title, subtitle: subtitle, icon: icon, color: color)
        }
        .buttonStyle(.plain)
    }
}

private struct ToolTileLabel: View {
    let title: String
    let subtitle: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
        .background(CSTheme.cardBg, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct MergeDocumentsSheet: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    @State private var selectedIds: [UUID] = []
    @State private var mergedTitle: String = "Tài liệu gộp"

    var body: some View {
        NavigationStack {
            List {
                Section("Tên tài liệu mới") {
                    TextField("Tên sau khi gộp", text: $mergedTitle)
                }

                Section("Chọn ít nhất 2 tài liệu (theo thứ tự muốn gộp)") {
                    ForEach(store.documents) { doc in
                        let idx = selectedIds.firstIndex(of: doc.id)
                        Button {
                            if let idx {
                                selectedIds.remove(at: idx)
                            } else {
                                selectedIds.append(doc.id)
                            }
                        } label: {
                            HStack {
                                Image(systemName: idx != nil ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(idx != nil ? CSTheme.teal : .secondary)
                                VStack(alignment: .leading) {
                                    Text(doc.title)
                                        .foregroundStyle(.primary)
                                    Text("\(doc.pages.count) trang")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let idx {
                                    Text("#\(idx + 1)")
                                        .font(.caption.bold())
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(CSTheme.teal.opacity(0.15))
                                        .clipShape(Capsule())
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Gộp tài liệu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Gộp") {
                        performMerge()
                    }
                    .disabled(selectedIds.count < 2)
                }
            }
        }
    }

    private func performMerge() {
        var combinedImages: [UIImage] = []
        for id in selectedIds {
            if let doc = store.documents.first(where: { $0.id == id }) {
                for page in doc.pages {
                    if let img = store.pageProcessedImage(for: page) {
                        combinedImages.append(img)
                    }
                }
            }
        }
        guard !combinedImages.isEmpty else { return }
        store.createDocument(title: mergedTitle, images: combinedImages, filter: .original)
        dismiss()
    }
}

private struct ExtractPagesSheet: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    @State private var chosenDocId: UUID?
    @State private var chosenPageIds: Set<UUID> = []

    private var chosenDoc: ScanDocument? {
        store.documents.first(where: { $0.id == chosenDocId }) ?? store.documents.first
    }

    var body: some View {
        NavigationStack {
            Form {
                if let doc = chosenDoc {
                    Section("Chọn tài liệu nguồn") {
                        Picker("Tài liệu", selection: Binding(
                            get: { doc.id },
                            set: { newId in
                                chosenDocId = newId
                                chosenPageIds.removeAll()
                            }
                        )) {
                            ForEach(store.documents) { item in
                                Text("\(item.title) (\(item.pages.count) tr)").tag(item.id)
                            }
                        }
                    }

                    Section("Chọn các trang muốn tách") {
                        ForEach(Array(doc.pages.enumerated()), id: \.element.id) { idx, page in
                            let selected = chosenPageIds.contains(page.id)
                            Button {
                                if selected {
                                    chosenPageIds.remove(page.id)
                                } else {
                                    chosenPageIds.insert(page.id)
                                }
                            } label: {
                                HStack {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(selected ? CSTheme.teal : .secondary)
                                    if let img = store.pageProcessedImage(for: page) {
                                        Image(uiImage: img)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 40, height: 52)
                                            .clipShape(RoundedRectangle(cornerRadius: 4))
                                    }
                                    Text("Trang \(idx + 1)")
                                        .foregroundStyle(.primary)
                                }
                            }
                        }
                    }
                } else {
                    Text("Thư viện chưa có tài liệu nào.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Tách trang")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tách thành bản mới") {
                        extract()
                    }
                    .disabled(chosenPageIds.isEmpty)
                }
            }
        }
    }

    private func extract() {
        guard let doc = chosenDoc else { return }
        let selectedImgs = doc.pages
            .filter { chosenPageIds.contains($0.id) }
            .compactMap { store.pageProcessedImage(for: $0) }
        guard !selectedImgs.isEmpty else { return }
        store.createDocument(title: "\(doc.title) (Tách trang)", images: selectedImgs, filter: .original)
        dismiss()
    }
}

private struct SignatureManagerSheet: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    @State private var showCanvas = false

    var body: some View {
        NavigationStack {
            List {
                if store.signatures.isEmpty {
                    Text("Chưa có chữ ký nào. Bấm + để tạo.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.signatures) { sig in
                        if let img = store.signatureImage(for: sig) {
                            HStack {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(height: 64)
                                    .padding(6)
                                    .background(Color.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                Spacer()
                                Text(sig.createdAt, style: .date)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            store.deleteSignature(store.signatures[idx].id)
                        }
                    }
                }
            }
            .navigationTitle("Chữ ký đã lưu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showCanvas = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showCanvas) {
                SignatureCanvasView()
            }
        }
    }
}

private struct QuickOCRSheet: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    private enum QuickModal: Identifiable {
        case scanner
        case share(URL)

        var id: String {
            switch self {
            case .scanner: return "scanner"
            case .share(let u): return "share_\(u.absoluteString)"
            }
        }
    }

    @State private var selectedPhoto: PhotosPickerItem?
    @State private var activeModal: QuickModal?
    @State private var selectedLang: OCRLanguageOption = .vietnameseEnglish
    @State private var lastImage: UIImage?
    @State private var recognizedText = ""
    @State private var isProcessing = false
    @State private var copied = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    Button {
                        activeModal = .scanner
                    } label: {
                        Label("Chụp quét", systemImage: "camera")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        Label("Chọn ảnh", systemImage: "photo")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal)

                HStack {
                    Text("Ngôn ngữ OCR")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Ngôn ngữ", selection: $selectedLang) {
                        ForEach(OCRLanguageOption.allCases) { opt in
                            Text(opt.title).tag(opt)
                        }
                    }
                    .pickerStyle(.menu)
                }
                .padding(.horizontal)

                if isProcessing {
                    ProgressView("Đang nhận diện chữ trên máy...")
                        .padding()
                }

                TextEditor(text: $recognizedText)
                    .padding(8)
                    .background(Color(uiColor: .secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal)

                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = recognizedText
                        copied = true
                    } label: {
                        Label(copied ? "Đã chép" : "Chép", systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(recognizedText.isEmpty)

                    Button {
                        if let url = try? DocumentExportService.exportWordDOCX(title: "OCR_Text", pages: [(text: recognizedText, image: nil)]) {
                            activeModal = .share(url)
                        }
                    } label: {
                        Label("Xuất Word", systemImage: "doc.richtext")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(recognizedText.isEmpty)
                }
                .padding([.horizontal, .bottom])
            }
            .navigationTitle("OCR trích chữ nhanh")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .sheet(item: $activeModal) { modal in
                switch modal {
                case .scanner:
                    CamScannerCameraView(initialMode: .ocr)
                case .share(let shareURL):
                    ShareSheet(items: [shareURL])
                }
            }
            .onAppear {
                selectedLang = store.settings.defaultOCRLanguage
            }
            .onChange(of: selectedLang) { _ in
                if let lastImage {
                    processImages([lastImage])
                }
            }
            .onChange(of: selectedPhoto) { item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        lastImage = img
                        processImages([img])
                    }
                    selectedPhoto = nil
                }
            }
        }
    }

    private func processImages(_ images: [UIImage]) {
        guard !images.isEmpty else { return }
        isProcessing = true
        let lang = selectedLang
        Task {
            var parts: [String] = []
            for img in images {
                let text = await OCRService.recognizeText(in: img, language: lang)
                if !text.isEmpty { parts.append(text) }
            }
            recognizedText = parts.joined(separator: "\n\n---\n\n")
            isProcessing = false
        }
    }
}

private enum DocumentActionKind: String, Identifiable {
    case word = "Xuất sang Word (.docx)"
    case excel = "Xuất bảng Excel (.xlsx)"
    case markdown = "Xuất Markdown (.md)"
    case images = "Xuất từng trang ra Ảnh"
    case pdfCompressAndLock = "Nén & Khóa mật khẩu PDF"
    case longImage = "Xuất thành 1 Ảnh dài"
    case airPrint = "In tài liệu (AirPrint)"

    var id: String { rawValue }
}

private struct DocumentActionPickerSheet: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    let kind: DocumentActionKind

    @State private var selectedQuality: PDFQuality = .medium
    @State private var password: String = ""
    @State private var watermark: String = ""
    @State private var isWorking = false
    @State private var shareURL: URL?
    @State private var shareItems: [Any] = []
    @State private var errorMsg: String?

    var body: some View {
        NavigationStack {
            List {
                if kind == .pdfCompressAndLock {
                    Section("Tùy chọn Nén & Khóa PDF") {
                        Picker("Mức nén", selection: $selectedQuality) {
                            ForEach(PDFQuality.allCases) { q in
                                Text(q.title).tag(q)
                            }
                        }
                        SecureField("Mật khẩu PDF (bỏ trống nếu không khóa)", text: $password)
                        TextField("Watermark riêng (bỏ trống để sạch)", text: $watermark)
                    }
                }

                Section("Chọn tài liệu áp dụng") {
                    if store.documents.isEmpty {
                        Text("Thư viện chưa có tài liệu nào.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.documents) { doc in
                            Button {
                                runAction(on: doc)
                            } label: {
                                HStack(spacing: 12) {
                                    if let first = doc.pages.first, let img = store.pageProcessedImage(for: first) {
                                        Image(uiImage: img)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 42, height: 56)
                                            .clipShape(RoundedRectangle(cornerRadius: 6))
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(doc.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text("\(doc.pages.count) trang")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .overlay {
                if isWorking {
                    ProgressView("Đang xử lý...")
                        .padding(16)
                        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .navigationTitle(kind.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .sheet(isPresented: .init(
                get: { shareURL != nil || !shareItems.isEmpty },
                set: { if !$0 { shareURL = nil; shareItems = [] } }
            )) {
                if !shareItems.isEmpty {
                    ShareSheet(items: shareItems)
                } else if let shareURL {
                    ShareSheet(items: [shareURL])
                }
            }
            .alert("Thông báo", isPresented: Binding(
                get: { errorMsg != nil },
                set: { if !$0 { errorMsg = nil } }
            )) {
                Button("OK") { errorMsg = nil }
            } message: {
                Text(errorMsg ?? "")
            }
        }
    }

    private func runAction(on doc: ScanDocument) {
        let images = doc.pages.compactMap { store.pageProcessedImage(for: $0) }
        guard !images.isEmpty else {
            errorMsg = "Tài liệu không có trang nào."
            return
        }

        switch kind {
        case .pdfCompressAndLock:
            do {
                shareURL = try PDFService.generatePDF(
                    images: images,
                    paperSize: store.settings.defaultPaperSize,
                    quality: selectedQuality,
                    watermarkText: watermark,
                    password: password,
                    filename: doc.title
                )
            } catch {
                errorMsg = error.localizedDescription
            }

        case .longImage:
            guard let longImg = ImageProcessor.stitchLongImage(pages: images),
                  let data = longImg.jpegData(compressionQuality: 0.90) else {
                errorMsg = "Không ghép được ảnh dài."
                return
            }
            let safeTitle = PDFService.sanitizeFilename(doc.title)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeTitle)_Long.jpg")
            do {
                try data.write(to: url, options: [.atomic])
                shareURL = url
            } catch {
                errorMsg = error.localizedDescription
            }

        case .airPrint:
            do {
                let url = try PDFService.generatePDF(
                    images: images,
                    paperSize: store.settings.defaultPaperSize,
                    quality: .high,
                    filename: doc.title
                )
                DocumentExportService.printPDF(url: url, jobName: doc.title)
            } catch {
                errorMsg = error.localizedDescription
            }

        case .images:
            let safeTitle = PDFService.sanitizeFilename(doc.title)
            var urls: [URL] = []
            for (idx, img) in images.enumerated() {
                if let data = img.jpegData(compressionQuality: 0.92) {
                    let u = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeTitle)_p\(idx + 1).jpg")
                    if (try? data.write(to: u, options: [.atomic])) != nil {
                        urls.append(u)
                    }
                }
            }
            if urls.isEmpty {
                errorMsg = "Không xuất được ảnh."
            } else {
                shareItems = urls
            }

        case .word:
            isWorking = true
            let lang = store.settings.defaultOCRLanguage
            Task {
                var paired: [(text: String, image: UIImage?)] = []
                for p in doc.pages {
                    let img = store.pageProcessedImage(for: p)
                    var t = p.ocrText
                    if t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let img {
                        t = await OCRService.recognizeText(in: img, language: lang)
                        store.updatePageOCR(documentId: doc.id, pageId: p.id, text: t)
                    }
                    paired.append((text: t, image: img))
                }
                isWorking = false
                do {
                    shareURL = try DocumentExportService.exportWordDOCX(title: doc.title, pages: paired)
                } catch {
                    errorMsg = error.localizedDescription
                }
            }

        case .markdown:
            isWorking = true
            let lang = store.settings.defaultOCRLanguage
            Task {
                var texts: [String] = []
                for p in doc.pages {
                    if !p.ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        texts.append(p.ocrText)
                    } else if let img = store.pageProcessedImage(for: p) {
                        let t = await OCRService.recognizeText(in: img, language: lang)
                        store.updatePageOCR(documentId: doc.id, pageId: p.id, text: t)
                        texts.append(t)
                    }
                }
                isWorking = false
                do {
                    shareURL = try DocumentExportService.exportMarkdown(title: doc.title, pagesText: texts)
                } catch {
                    errorMsg = error.localizedDescription
                }
            }

        case .excel:
            isWorking = true
            let lang = store.settings.defaultOCRLanguage
            Task {
                var allRows: [[String]] = []
                for img in images {
                    let rows = await OCRService.recognizeTableRows(in: img, language: lang)
                    allRows.append(contentsOf: rows)
                }
                isWorking = false
                guard !allRows.isEmpty else {
                    errorMsg = "Không nhận diện được bảng/chữ nào."
                    return
                }
                do {
                    shareURL = try DocumentExportService.exportExcelXLSX(title: doc.title, rows: allRows)
                } catch {
                    errorMsg = error.localizedDescription
                }
            }
        }
    }
}

private struct MarkdownToPDFSheet: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    private enum Modal: Identifiable {
        case filePicker
        case share(URL)

        var id: String {
            switch self {
            case .filePicker: return "filePicker"
            case .share(let u): return "share_\(u.absoluteString)"
            }
        }
    }

    @State private var title: String = "Tai_Lieu_Markdown"
    @State private var markdownText: String = "# Tiêu đề tài liệu\n\n- Mục **quan trọng** 1\n- Mục 2\n\n```swift\n// Mã nguồn ví dụ\nprint(\"PanadoraScan\")\n```"
    @State private var modal: Modal?
    @State private var alertMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    TextField("Tên file PDF", text: $title)
                        .textFieldStyle(.roundedBorder)

                    Button {
                        modal = .filePicker
                    } label: {
                        Label("Mở .md", systemImage: "folder")
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal)
                .padding(.top, 8)

                TextEditor(text: $markdownText)
                    .font(.system(.subheadline, design: .monospaced))
                    .padding(8)
                    .background(Color(uiColor: .secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal)

                HStack(spacing: 10) {
                    Button {
                        saveToLibrary()
                    } label: {
                        Label("Lưu Thư viện", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(markdownText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button {
                        exportOnlyPDF()
                    } label: {
                        Label("Xuất PDF", systemImage: "doc.richtext")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(markdownText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding([.horizontal, .bottom])
            }
            .navigationTitle("Markdown → PDF")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .sheet(item: $modal) { active in
                switch active {
                case .filePicker:
                    DocumentPickerView(contentTypes: [.plainText], allowsMultipleSelection: false) { urls in
                        modal = nil
                        guard let url = urls.first else { return }
                        let accessed = url.startAccessingSecurityScopedResource()
                        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                        if let content = try? String(contentsOf: url, encoding: .utf8) {
                            markdownText = content
                            title = url.deletingPathExtension().lastPathComponent
                        } else {
                            alertMessage = "Không đọc được file văn bản UTF-8 này."
                        }
                    } onCancel: {
                        modal = nil
                    }
                case .share(let url):
                    ShareSheet(items: [url])
                }
            }
            .alert("Thông báo", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("OK") { alertMessage = nil }
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }

    private func exportOnlyPDF() {
        do {
            let url = try DocumentExportService.exportPDFFromMarkdown(title: title, markdown: markdownText)
            modal = .share(url)
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func saveToLibrary() {
        do {
            let url = try DocumentExportService.exportPDFFromMarkdown(title: title, markdown: markdownText)
            defer { try? FileManager.default.removeItem(at: url) }
            let images = try PDFService.importPDF(from: url, renderScale: 2.0)
            guard !images.isEmpty else {
                alertMessage = "Không dựng được trang PDF từ Markdown."
                return
            }
            store.createDocument(title: title, tags: ["Markdown"], images: images, filter: .original)
            dismiss()
        } catch {
            alertMessage = error.localizedDescription
        }
    }
}
