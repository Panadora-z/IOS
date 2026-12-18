import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

struct ToolsHubView: View {
    @EnvironmentObject private var store: DocumentStore

    @State private var showDocScanner = false
    @State private var showIDCardSheet = false
    @State private var showQRScanner = false
    @State private var showPDFImporter = false
    @State private var showMergeSheet = false
    @State private var showExtractSheet = false
    @State private var showSignatureManager = false
    @State private var showQuickOCRSheet = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []

    @State private var alertMessage: String?

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    sectionHeader("Quét & Nhập tài liệu")
                    LazyVGrid(columns: columns, spacing: 12) {
                        ToolTile(
                            title: "Quét thông minh",
                            subtitle: "Tự bắt mép, nhiều trang",
                            icon: "doc.viewfinder.fill",
                            color: .blue
                        ) {
                            if VNDocumentCameraViewController.isSupported {
                                showDocScanner = true
                            } else {
                                alertMessage = "Thiết bị này không hỗ trợ camera quét tài liệu."
                            }
                        }

                        ToolTile(
                            title: "Quét CCCD / Thẻ",
                            subtitle: "Ghép 2 mặt lên A4",
                            icon: "person.text.rectangle.fill",
                            color: .indigo
                        ) {
                            showIDCardSheet = true
                        }

                        PhotosPicker(selection: $selectedPhotoItems, maxSelectionCount: 30, matching: .images) {
                            ToolTileLabel(
                                title: "Ảnh thành PDF",
                                subtitle: "Chọn nhiều ảnh",
                                icon: "photo.on.rectangle.angled",
                                color: .teal
                            )
                        }

                        ToolTile(
                            title: "Nhập file PDF",
                            subtitle: "Mở PDF từ Tệp",
                            icon: "folder.badge.plus",
                            color: .orange
                        ) {
                            showPDFImporter = true
                        }
                    }

                    sectionHeader("Công cụ PDF & Chữ ký")
                    LazyVGrid(columns: columns, spacing: 12) {
                        ToolTile(
                            title: "Gộp PDF / Tài liệu",
                            subtitle: "Nối nhiều bộ thành 1",
                            icon: "doc.on.doc.fill",
                            color: .purple
                        ) {
                            showMergeSheet = true
                        }

                        ToolTile(
                            title: "Tách trang tài liệu",
                            subtitle: "Rút trang lẻ ra bộ mới",
                            icon: "scissors",
                            color: .pink
                        ) {
                            showExtractSheet = true
                        }

                        ToolTile(
                            title: "Chữ ký điện tử",
                            subtitle: "Vẽ & lưu nhiều mẫu",
                            icon: "signature",
                            color: .mint
                        ) {
                            showSignatureManager = true
                        }

                        ToolTile(
                            title: "OCR trích chữ nhanh",
                            subtitle: "Tiếng Việt offline",
                            icon: "text.viewfinder",
                            color: .cyan
                        ) {
                            showQuickOCRSheet = true
                        }
                    }

                    sectionHeader("Tiện ích")
                    LazyVGrid(columns: columns, spacing: 12) {
                        ToolTile(
                            title: "Quét QR / Barcode",
                            subtitle: "Đọc mã & mở link",
                            icon: "qrcode.viewfinder",
                            color: .green
                        ) {
                            showQRScanner = true
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Công cụ")
            .sheet(isPresented: $showDocScanner) {
                DocumentScannerView(
                    onScanComplete: { images in
                        showDocScanner = false
                        if !images.isEmpty {
                            store.createDocument(images: images)
                            alertMessage = "Đã lưu tài liệu mới gồm \(images.count) trang."
                        }
                    },
                    onCancel: { showDocScanner = false },
                    onFailure: { err in
                        showDocScanner = false
                        alertMessage = err.localizedDescription
                    }
                )
            }
            .sheet(isPresented: $showIDCardSheet) {
                IDCardScanSheet()
            }
            .sheet(isPresented: $showQRScanner) {
                QRScannerView()
            }
            .sheet(isPresented: $showMergeSheet) {
                MergeDocumentsSheet()
            }
            .sheet(isPresented: $showExtractSheet) {
                ExtractPagesSheet()
            }
            .sheet(isPresented: $showSignatureManager) {
                SignatureManagerSheet()
            }
            .sheet(isPresented: $showQuickOCRSheet) {
                QuickOCRSheet()
            }
            .fileImporter(isPresented: $showPDFImporter, allowedContentTypes: [.pdf]) { result in
                handlePDFImport(result: result)
            }
            .onChange(of: selectedPhotoItems) { items in
                guard !items.isEmpty else { return }
                Task {
                    var imgs: [UIImage] = []
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let img = UIImage(data: data) {
                            imgs.append(img)
                        }
                    }
                    if !imgs.isEmpty {
                        store.createDocument(images: imgs)
                        alertMessage = "Đã nhập \(imgs.count) ảnh vào thư viện."
                    }
                    selectedPhotoItems = []
                }
            }
            .alert("Thông báo", isPresented: .constant(alertMessage != nil)) {
                Button("OK") { alertMessage = nil }
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.headline)
            .foregroundStyle(.primary)
    }

    private func handlePDFImport(result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let pages = try PDFService.importPDF(from: url)
            let name = url.deletingPathExtension().lastPathComponent
            store.createDocument(title: name, images: pages, filter: .original)
            alertMessage = "Đã nhập PDF '\(name)' (\(pages.count) trang)."
        } catch {
            alertMessage = error.localizedDescription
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

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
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
                                    .foregroundStyle(idx != nil ? Color.accentColor : .secondary)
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
                                        .background(Color.accentColor.opacity(0.15))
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
                                        .foregroundStyle(selected ? Color.accentColor : .secondary)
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

    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showScanner = false
    @State private var recognizedText = ""
    @State private var isProcessing = false
    @State private var copied = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    if VNDocumentCameraViewController.isSupported {
                        Button {
                            showScanner = true
                        } label: {
                            Label("Chụp quét", systemImage: "camera")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        Label("Chọn ảnh", systemImage: "photo")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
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

                Button {
                    UIPasteboard.general.string = recognizedText
                    copied = true
                } label: {
                    Label(copied ? "Đã sao chép" : "Sao chép toàn bộ", systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(recognizedText.isEmpty)
                .padding([.horizontal, .bottom])
            }
            .navigationTitle("OCR trích chữ nhanh")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .sheet(isPresented: $showScanner) {
                DocumentScannerView(
                    onScanComplete: { images in
                        showScanner = false
                        processImages(images)
                    },
                    onCancel: { showScanner = false },
                    onFailure: { _ in showScanner = false }
                )
            }
            .onChange(of: selectedPhoto) { item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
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
        let lang = store.settings.defaultOCRLanguage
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
