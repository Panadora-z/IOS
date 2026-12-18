import PhotosUI
import SwiftUI
import VisionKit

struct PageEditorView: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    let documentId: UUID

    @State private var selectedPageIndex: Int = 0
    @State private var showOCRSheet = false
    @State private var showExportPDFSheet = false
    @State private var showSignaturePicker = false
    @State private var showNewSignatureCanvas = false
    @State private var showAppendScanner = false
    @State private var showReorderSheet = false
    @State private var appendPhotoItems: [PhotosPickerItem] = []

    // Placing signature overlay state
    @State private var placingSignature: UIImage?
    @State private var sigOffset: CGSize = .zero
    @State private var sigWidthFraction: CGFloat = 0.34

    // Share / status alerts
    @State private var shareURL: URL?
    @State private var alertMessage: String?

    private var document: ScanDocument? {
        store.documents.first(where: { $0.id == documentId })
    }

    private var currentPage: ScanPage? {
        guard let doc = document, !doc.pages.isEmpty else { return nil }
        let safeIdx = min(max(0, selectedPageIndex), doc.pages.count - 1)
        return doc.pages[safeIdx]
    }

    var body: some View {
        Group {
            if let doc = document {
                VStack(spacing: 0) {
                    if doc.pages.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "doc.text.magnifyingglass")
                                .font(.system(size: 48))
                                .foregroundStyle(.secondary)
                            Text("Tài liệu chưa có trang nào")
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        pagePreviewArea(doc: doc)
                        if placingSignature != nil {
                            signaturePlacementControls
                        } else {
                            filterStrip
                            bottomToolbar(doc: doc)
                        }
                    }
                }
                .navigationTitle(doc.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Menu {
                            Button {
                                if VNDocumentCameraViewController.isSupported {
                                    showAppendScanner = true
                                } else {
                                    alertMessage = "Thiết bị không hỗ trợ camera quét tài liệu."
                                }
                            } label: {
                                Label("Quét thêm trang", systemImage: "camera")
                            }

                            Button {
                                showReorderSheet = true
                            } label: {
                                Label("Sắp xếp / Xóa trang", systemImage: "square.grid.2x2")
                            }

                            Divider()

                            Button {
                                showExportPDFSheet = true
                            } label: {
                                Label("Xuất PDF (có mật khẩu/khổ giấy)", systemImage: "doc.richtext")
                            }

                            Button {
                                exportLongImage(doc: doc)
                            } label: {
                                Label("Xuất 1 ảnh dài", systemImage: "rectangle.split.1x2")
                            }

                            Button {
                                saveCurrentPageToPhotos()
                            } label: {
                                Label("Lưu trang vào Ảnh", systemImage: "square.and.arrow.down")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }

                        Button {
                            showExportPDFSheet = true
                        } label: {
                            Label("Xuất PDF", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                .sheet(isPresented: $showOCRSheet) {
                    if let page = currentPage {
                        OCRDetailSheet(documentId: doc.id, page: page)
                    }
                }
                .sheet(isPresented: $showExportPDFSheet) {
                    ExportPDFSheet(document: doc) { url in
                        shareURL = url
                    }
                }
                .sheet(isPresented: $showSignaturePicker) {
                    SignaturePickerSheet(
                        onPick: { image in
                            placingSignature = image
                            sigOffset = .zero
                            sigWidthFraction = 0.34
                        },
                        onCreateNew: {
                            showNewSignatureCanvas = true
                        }
                    )
                }
                .sheet(isPresented: $showNewSignatureCanvas) {
                    SignatureCanvasView { img in
                        placingSignature = img
                        sigOffset = .zero
                        sigWidthFraction = 0.34
                    }
                }
                .sheet(isPresented: $showAppendScanner) {
                    DocumentScannerView(
                        onScanComplete: { images in
                            showAppendScanner = false
                            store.appendPages(to: doc.id, images: images)
                        },
                        onCancel: { showAppendScanner = false },
                        onFailure: { err in
                            showAppendScanner = false
                            alertMessage = err.localizedDescription
                        }
                    )
                }
                .sheet(isPresented: $showReorderSheet) {
                    PageReorderSheet(documentId: doc.id)
                }
                .sheet(isPresented: .init(
                    get: { shareURL != nil },
                    set: { if !$0 { shareURL = nil } }
                )) {
                    if let shareURL {
                        ShareSheet(items: [shareURL])
                    }
                }
                .onChange(of: appendPhotoItems) { items in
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
                            store.appendPages(to: doc.id, images: imgs)
                        }
                        appendPhotoItems = []
                    }
                }
                .alert("Thông báo", isPresented: .constant(alertMessage != nil)) {
                    Button("OK") { alertMessage = nil }
                } message: {
                    Text(alertMessage ?? "")
                }
            } else {
                Text("Tài liệu không còn tồn tại.")
                    .foregroundStyle(.secondary)
                    .onAppear { dismiss() }
            }
        }
    }

    @ViewBuilder
    private func pagePreviewArea(doc: ScanDocument) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Color(uiColor: .secondarySystemBackground)
                if let page = currentPage, let image = store.pageProcessedImage(for: page) {
                    GeometryReader { geo in
                        let fittedRect = aspectFitRect(imageSize: image.size, in: geo.size)
                        ZStack {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(width: fittedRect.width, height: fittedRect.height)
                                .position(x: geo.size.width / 2, y: geo.size.height / 2)

                            if let sig = placingSignature {
                                let sigW = fittedRect.width * sigWidthFraction
                                let sigH = sigW * (sig.size.height / max(1, sig.size.width))
                                Image(uiImage: sig)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: sigW, height: sigH)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4)
                                            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [4]))
                                    )
                                    .position(
                                        x: geo.size.width / 2 + sigOffset.width,
                                        y: geo.size.height / 2 + sigOffset.height
                                    )
                                    .gesture(
                                        DragGesture()
                                            .onChanged { value in
                                                sigOffset = value.translation
                                            }
                                    )
                            }
                        }
                    }
                    .padding(12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Thumbnail strip
            if doc.pages.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(doc.pages.enumerated()), id: \.element.id) { idx, page in
                            Button {
                                selectedPageIndex = idx
                                placingSignature = nil
                            } label: {
                                ZStack(alignment: .bottomTrailing) {
                                    if let img = store.pageProcessedImage(for: page) {
                                        Image(uiImage: img)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 48, height: 64)
                                            .clipped()
                                    } else {
                                        Color.gray.frame(width: 48, height: 64)
                                    }
                                    Text("\(idx + 1)")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 4)
                                        .background(.black.opacity(0.65))
                                        .foregroundStyle(.white)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(selectedPageIndex == idx ? Color.accentColor : Color.clear, lineWidth: 2.5)
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
                .background(Color(uiColor: .systemBackground))
            }
        }
    }

    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(ScanFilterType.allCases) { filter in
                    let isSelected = currentPage?.filter == filter
                    Button {
                        guard let doc = document, let page = currentPage else { return }
                        store.updatePageAppearance(
                            documentId: doc.id,
                            pageId: page.id,
                            filter: filter,
                            rotationDegrees: page.rotationDegrees
                        )
                    } label: {
                        Label(filter.title, systemImage: filter.systemImage)
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(isSelected ? Color.accentColor : Color.secondary.opacity(0.14))
                            .foregroundStyle(isSelected ? .white : .primary)
                            .clipShape(Capsule())
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(Color(uiColor: .systemBackground))
    }

    private func bottomToolbar(doc: ScanDocument) -> some View {
        HStack {
            Button {
                guard let page = currentPage else { return }
                store.updatePageAppearance(
                    documentId: doc.id,
                    pageId: page.id,
                    filter: page.filter,
                    rotationDegrees: page.rotationDegrees + 90
                )
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "rotate.right")
                    Text("Xoay").font(.caption2)
                }
            }
            .frame(maxWidth: .infinity)

            Button {
                showOCRSheet = true
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "text.viewfinder")
                    Text("OCR chữ").font(.caption2)
                }
            }
            .frame(maxWidth: .infinity)

            Button {
                showSignaturePicker = true
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "signature")
                    Text("Chữ ký").font(.caption2)
                }
            }
            .frame(maxWidth: .infinity)

            PhotosPicker(selection: $appendPhotoItems, maxSelectionCount: 15, matching: .images) {
                VStack(spacing: 4) {
                    Image(systemName: "plus.rectangle.on.rectangle")
                    Text("Thêm ảnh").font(.caption2)
                }
            }
            .frame(maxWidth: .infinity)

            Button(role: .destructive) {
                guard let page = currentPage else { return }
                store.deletePage(documentId: doc.id, pageId: page.id)
                if selectedPageIndex >= max(1, doc.pages.count - 1) {
                    selectedPageIndex = max(0, doc.pages.count - 2)
                }
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "trash")
                    Text("Xóa trang").font(.caption2)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var signaturePlacementControls: some View {
        VStack(spacing: 10) {
            Text("Kéo chữ ký vào đúng vị trí rồi bấm Áp dụng")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Text("Cỡ")
                    .font(.caption)
                Slider(value: $sigWidthFraction, in: 0.15...0.75)
            }
            .padding(.horizontal)

            HStack(spacing: 12) {
                Button("Hủy") {
                    placingSignature = nil
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)

                Button("Áp dụng chữ ký") {
                    applySignatureToCurrentPage()
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func applySignatureToCurrentPage() {
        guard let doc = document,
              let page = currentPage,
              let base = store.pageProcessedImage(for: page),
              let sig = placingSignature else { return }

        // Tính tỷ lệ khung chữ ký chuẩn hóa [0..1] từ offset trung tâm
        let sigWFrac = sigWidthFraction
        let aspect = (sig.size.height / max(1, sig.size.width)) * (base.size.width / max(1, base.size.height))
        let sigHFrac = sigWFrac * aspect

        // Chuyển offset màn hình tương đối (khoảng ~320pt preview width) thành dịch chuyển chuẩn hóa
        let normCenterX = 0.5 + (sigOffset.width / 320.0)
        let normCenterY = 0.5 + (sigOffset.height / 440.0)
        let frame = CGRect(
            x: max(0, min(1 - sigWFrac, normCenterX - sigWFrac / 2)),
            y: max(0, min(1 - sigHFrac, normCenterY - sigHFrac / 2)),
            width: sigWFrac,
            height: sigHFrac
        )
        let baked = ImageProcessor.bakeSignature(base: base, signature: sig, normalizedFrame: frame)
        store.replaceProcessedPage(documentId: doc.id, pageId: page.id, image: baked)
        placingSignature = nil
    }

    private func exportLongImage(doc: ScanDocument) {
        let images = doc.pages.compactMap { store.pageProcessedImage(for: $0) }
        guard let longImg = ImageProcessor.stitchLongImage(pages: images),
              let data = longImg.jpegData(compressionQuality: 0.90) else {
            alertMessage = "Không ghép được ảnh dài."
            return
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(doc.title)_Long.jpg")
        try? data.write(to: url, options: [.atomic])
        shareURL = url
    }

    private func saveCurrentPageToPhotos() {
        guard let page = currentPage, let image = store.pageProcessedImage(for: page) else { return }
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        alertMessage = "Đã lưu trang hiện tại vào Thư viện ảnh."
    }

    private func aspectFitRect(imageSize: CGSize, in containerSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else {
            return CGRect(origin: .zero, size: containerSize)
        }
        let ratio = min(containerSize.width / imageSize.width, containerSize.height / imageSize.height)
        let size = CGSize(width: imageSize.width * ratio, height: imageSize.height * ratio)
        return CGRect(
            x: (containerSize.width - size.width) / 2,
            y: (containerSize.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
    }
}

private struct OCRDetailSheet: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    let documentId: UUID
    let page: ScanPage

    @State private var text: String = ""
    @State private var selectedLang: OCRLanguageOption = .vietnameseEnglish
    @State private var isRunning = false
    @State private var shareURL: URL?
    @State private var copied = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack {
                    Picker("Ngôn ngữ", selection: $selectedLang) {
                        ForEach(OCRLanguageOption.allCases) { opt in
                            Text(opt.title).tag(opt)
                        }
                    }
                    .pickerStyle(.menu)

                    Spacer()

                    Button {
                        runOCR()
                    } label: {
                        if isRunning {
                            ProgressView()
                        } else {
                            Label("Quét lại OCR", systemImage: "arrow.clockwise")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isRunning)
                }
                .padding(.horizontal)

                TextEditor(text: $text)
                    .padding(8)
                    .background(Color(uiColor: .secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal)

                HStack(spacing: 12) {
                    Button {
                        UIPasteboard.general.string = text
                        copied = true
                    } label: {
                        Label(copied ? "Đã chép" : "Sao chép", systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent("OCR_\(page.id.uuidString.prefix(6)).txt")
                        try? text.write(to: url, atomically: true, encoding: .utf8)
                        shareURL = url
                    } label: {
                        Label("Xuất .TXT", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
            .navigationTitle("Văn bản OCR (Offline)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") {
                        store.updatePageOCR(documentId: documentId, pageId: page.id, text: text)
                        dismiss()
                    }
                }
            }
            .onAppear {
                selectedLang = store.settings.defaultOCRLanguage
                text = page.ocrText
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    runOCR()
                }
            }
            .sheet(isPresented: .init(
                get: { shareURL != nil },
                set: { if !$0 { shareURL = nil } }
            )) {
                if let shareURL {
                    ShareSheet(items: [shareURL])
                }
            }
        }
    }

    private func runOCR() {
        guard let image = store.pageProcessedImage(for: page) else { return }
        isRunning = true
        Task {
            let result = await OCRService.recognizeText(in: image, language: selectedLang)
            text = result
            store.updatePageOCR(documentId: documentId, pageId: page.id, text: result)
            isRunning = false
        }
    }
}

private struct ExportPDFSheet: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    let document: ScanDocument
    let onExported: (URL) -> Void

    @State private var paperSize: PDFPaperSize = .a4
    @State private var quality: PDFQuality = .high
    @State private var password: String = ""
    @State private var customWatermark: String = ""
    @State private var errorMsg: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Định dạng PDF") {
                    Picker("Khổ giấy", selection: $paperSize) {
                        ForEach(PDFPaperSize.allCases) { size in
                            Text(size.title).tag(size)
                        }
                    }
                    Picker("Chất lượng nén", selection: $quality) {
                        ForEach(PDFQuality.allCases) { q in
                            Text(q.title).tag(q)
                        }
                    }
                }

                Section("Bảo mật & Tùy chọn") {
                    SecureField("Mật khẩu PDF (bỏ trống nếu không khóa)", text: $password)
                    TextField("Watermark riêng (bỏ trống để sạch)", text: $customWatermark)
                }

                Section {
                    Button {
                        exportPDF()
                    } label: {
                        Label("Tạo PDF & Chia sẻ", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                            .font(.headline)
                    }
                }
            }
            .navigationTitle("Xuất PDF")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
            }
            .onAppear {
                paperSize = store.settings.defaultPaperSize
                quality = store.settings.defaultPDFQuality
            }
            .alert("Lỗi", isPresented: .constant(errorMsg != nil)) {
                Button("OK") { errorMsg = nil }
            } message: {
                Text(errorMsg ?? "")
            }
        }
    }

    private func exportPDF() {
        let images = document.pages.compactMap { store.pageProcessedImage(for: $0) }
        do {
            let url = try PDFService.generatePDF(
                images: images,
                paperSize: paperSize,
                quality: quality,
                watermarkText: customWatermark,
                password: password,
                filename: document.title
            )
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                onExported(url)
            }
        } catch {
            errorMsg = error.localizedDescription
        }
    }
}

private struct SignaturePickerSheet: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    let onPick: (UIImage) -> Void
    let onCreateNew: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            onCreateNew()
                        }
                    } label: {
                        Label("Ký chữ ký mới", systemImage: "pencil.tip")
                            .font(.headline)
                    }
                }

                if !store.signatures.isEmpty {
                    Section("Chữ ký đã lưu") {
                        ForEach(store.signatures) { sig in
                            if let img = store.signatureImage(for: sig) {
                                Button {
                                    onPick(img)
                                    dismiss()
                                } label: {
                                    HStack {
                                        Image(uiImage: img)
                                            .resizable()
                                            .scaledToFit()
                                            .frame(height: 54)
                                            .background(Color.white)
                                            .clipShape(RoundedRectangle(cornerRadius: 6))
                                        Spacer()
                                        Image(systemName: "plus.circle")
                                    }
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
            }
            .navigationTitle("Chọn chữ ký")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}

private struct PageReorderSheet: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    let documentId: UUID

    var body: some View {
        NavigationStack {
            List {
                if let doc = store.documents.first(where: { $0.id == documentId }) {
                    ForEach(Array(doc.pages.enumerated()), id: \.element.id) { idx, page in
                        HStack(spacing: 12) {
                            if let img = store.pageProcessedImage(for: page) {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 46, height: 60)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                            VStack(alignment: .leading) {
                                Text("Trang \(idx + 1)")
                                    .font(.headline)
                                Text(page.filter.title)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onMove { from, to in
                        store.reorderPages(documentId: documentId, fromOffsets: from, toOffset: to)
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            store.deletePage(documentId: documentId, pageId: doc.pages[idx].id)
                        }
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Sắp xếp / Xóa trang")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { dismiss() }
                }
            }
        }
    }
}
