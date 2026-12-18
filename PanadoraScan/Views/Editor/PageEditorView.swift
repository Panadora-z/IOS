import Photos
import PhotosUI
import SwiftUI
import VisionKit

struct PageEditorView: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    let documentId: UUID

    private enum EditorSheet: Identifiable {
        case ocr(ScanPage)
        case exportPDF
        case crop(ScanPage, UIImage)
        case markup(ScanPage, UIImage)
        case signaturePicker
        case newSignature
        case appendScanner
        case reorder
        case share([Any], UUID)

        var id: String {
            switch self {
            case .ocr(let p): return "ocr_\(p.id.uuidString)"
            case .exportPDF: return "exportPDF"
            case .crop(let p, _): return "crop_\(p.id.uuidString)"
            case .markup(let p, _): return "markup_\(p.id.uuidString)"
            case .signaturePicker: return "signaturePicker"
            case .newSignature: return "newSignature"
            case .appendScanner: return "appendScanner"
            case .reorder: return "reorder"
            case .share(_, let token): return "share_\(token.uuidString)"
            }
        }
    }

    @State private var selectedPageIndex: Int = 0
    @State private var activeSheet: EditorSheet?
    @State private var appendPhotoItems: [PhotosPickerItem] = []

    // Placing signature overlay state
    @State private var placingSignature: UIImage?
    @State private var sigSavedOffset: CGSize = .zero
    @State private var sigActiveDrag: CGSize = .zero
    @State private var sigWidthFraction: CGFloat = 0.34
    @State private var previewImageBoxSize: CGSize = CGSize(width: 320, height: 440)

    // Status & confirmation alerts
    @State private var isConverting = false
    @State private var showDeleteDocConfirm = false
    @State private var showRenameAlert = false
    @State private var renameText = ""
    @State private var alertMessage: String?

    private var totalSigOffset: CGSize {
        CGSize(
            width: sigSavedOffset.width + sigActiveDrag.width,
            height: sigSavedOffset.height + sigActiveDrag.height
        )
    }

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
                        emptyDocumentView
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
                .overlay {
                    if isConverting {
                        ProgressView("Đang chuyển đổi tài liệu...")
                            .padding(18)
                            .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
                .navigationTitle(doc.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Menu {
                            if VNDocumentCameraViewController.isSupported {
                                Button {
                                    activeSheet = .appendScanner
                                } label: {
                                    Label("Quét thêm trang", systemImage: "camera")
                                }
                            }

                            Button {
                                activeSheet = .reorder
                            } label: {
                                Label("Sắp xếp / Xóa trang", systemImage: "square.grid.2x2")
                            }

                            Button {
                                renameText = doc.title
                                showRenameAlert = true
                            } label: {
                                Label("Đổi tên tài liệu", systemImage: "pencil")
                            }

                            Button {
                                store.togglePin(doc.id)
                            } label: {
                                Label(doc.isPinned ? "Bỏ ghim" : "Ghim lên đầu", systemImage: doc.isPinned ? "pin.slash" : "pin")
                            }

                            if !doc.pages.isEmpty {
                                Button {
                                    runOCRAllPages(doc: doc)
                                } label: {
                                    Label("OCR toàn bộ tài liệu", systemImage: "text.viewfinder")
                                }

                                Divider()

                                Button {
                                    activeSheet = .exportPDF
                                } label: {
                                    Label("Xuất PDF (Nén / Mật khẩu)", systemImage: "doc.richtext")
                                }

                                Button {
                                    exportToWord(doc: doc)
                                } label: {
                                    Label("Xuất sang Word (.docx)", systemImage: "doc.text")
                                }

                                Button {
                                    exportToExcel(doc: doc)
                                } label: {
                                    Label("Xuất bảng Excel (.xlsx)", systemImage: "tablecells")
                                }

                                Button {
                                    exportToMarkdown(doc: doc)
                                } label: {
                                    Label("Xuất Markdown (.md)", systemImage: "doc.plaintext")
                                }

                                Button {
                                    exportAllImages(doc: doc)
                                } label: {
                                    Label("Xuất từng trang ra Ảnh", systemImage: "photo.stack")
                                }

                                Button {
                                    exportLongImage(doc: doc)
                                } label: {
                                    Label("Xuất 1 ảnh dài", systemImage: "rectangle.split.1x2")
                                }

                                Button {
                                    printViaAirPrint(doc: doc)
                                } label: {
                                    Label("In tài liệu (AirPrint)", systemImage: "printer")
                                }

                                Button {
                                    saveCurrentPageToPhotos()
                                } label: {
                                    Label("Lưu trang vào Ảnh", systemImage: "square.and.arrow.down")
                                }
                            }

                            Divider()

                            Button(role: .destructive) {
                                showDeleteDocConfirm = true
                            } label: {
                                Label("Xóa tài liệu này", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }

                        if !doc.pages.isEmpty {
                            Button {
                                activeSheet = .exportPDF
                            } label: {
                                Label("Xuất PDF", systemImage: "square.and.arrow.up")
                            }
                        }
                    }
                }
                .sheet(item: $activeSheet) { sheet in
                    switch sheet {
                    case .ocr(let page):
                        OCRDetailSheet(documentId: doc.id, page: page)
                    case .exportPDF:
                        ExportPDFSheet(document: doc) { url in
                            activeSheet = .share([url], UUID())
                        }
                    case .crop(let page, let orig):
                        PerspectiveCropView(
                            sourceImage: orig,
                            initialFilter: page.filter,
                            confirmButtonTitle: "Áp dụng",
                            onCancel: {
                                activeSheet = nil
                            },
                            onConfirm: { croppedBase, usedFilter in
                                store.applyCroppedPage(
                                    documentId: doc.id,
                                    pageId: page.id,
                                    croppedBaseImage: croppedBase,
                                    filter: usedFilter
                                )
                                activeSheet = nil
                            }
                        )
                    case .markup(let page, let base):
                        PageMarkupView(baseImage: base) { rendered in
                            store.replaceProcessedPage(documentId: doc.id, pageId: page.id, image: rendered)
                        }
                    case .signaturePicker:
                        SignaturePickerSheet(
                            onPick: { image in
                                startPlacingSignature(image)
                                activeSheet = nil
                            },
                            onCreateNew: {
                                activeSheet = .newSignature
                            }
                        )
                    case .newSignature:
                        SignatureCanvasView { img in
                            startPlacingSignature(img)
                        }
                    case .appendScanner:
                        DocumentScannerView(
                            onScanComplete: { images in
                                activeSheet = nil
                                store.appendPages(to: doc.id, images: images)
                            },
                            onCancel: { activeSheet = nil },
                            onFailure: { err in
                                activeSheet = nil
                                alertMessage = err.localizedDescription
                            }
                        )
                    case .reorder:
                        PageReorderSheet(documentId: doc.id)
                    case .share(let items, _):
                        ShareSheet(items: items)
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
                .alert("Đổi tên tài liệu", isPresented: $showRenameAlert) {
                    TextField("Tên tài liệu", text: $renameText)
                    Button("Lưu") {
                        store.renameDocument(doc.id, title: renameText)
                    }
                    Button("Hủy", role: .cancel) {}
                }
                .confirmationDialog("Xóa tài liệu này?", isPresented: $showDeleteDocConfirm, titleVisibility: .visible) {
                    Button("Xóa vĩnh viễn", role: .destructive) {
                        store.deleteDocument(doc.id)
                        dismiss()
                    }
                    Button("Hủy", role: .cancel) {}
                } message: {
                    Text(doc.title)
                }
                .alert("Thông báo", isPresented: Binding(
                    get: { alertMessage != nil },
                    set: { if !$0 { alertMessage = nil } }
                )) {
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

    private var emptyDocumentView: some View {
        VStack(spacing: 16) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 52))
                .foregroundStyle(CSTheme.teal.opacity(0.85))
            Text("Tài liệu chưa có trang nào")
                .font(.headline)
            Text("Thêm ảnh hoặc quét trang mới, hoặc xóa tài liệu rỗng này.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            VStack(spacing: 10) {
                if VNDocumentCameraViewController.isSupported {
                    Button {
                        activeSheet = .appendScanner
                    } label: {
                        Label("Quét thêm trang", systemImage: "camera.fill")
                            .frame(maxWidth: 240)
                    }
                    .buttonStyle(.borderedProminent)
                }

                PhotosPicker(selection: $appendPhotoItems, maxSelectionCount: 15, matching: .images) {
                    Label("Chọn ảnh từ Thư viện", systemImage: "photo.on.rectangle")
                        .frame(maxWidth: 240)
                }
                .buttonStyle(.bordered)

                Button(role: .destructive) {
                    showDeleteDocConfirm = true
                } label: {
                    Label("Xóa tài liệu này", systemImage: "trash")
                        .frame(maxWidth: 240)
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func startPlacingSignature(_ image: UIImage) {
        placingSignature = image
        sigSavedOffset = .zero
        sigActiveDrag = .zero
        sigWidthFraction = 0.34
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
                                .id("\(page.id.uuidString)_\(page.revision)")
                                .frame(width: fittedRect.width, height: fittedRect.height)
                                .position(x: geo.size.width / 2, y: geo.size.height / 2)
                                .onAppear { previewImageBoxSize = fittedRect.size }
                                .onChange(of: geo.size) { newSize in
                                    previewImageBoxSize = aspectFitRect(imageSize: image.size, in: newSize).size
                                }

                            if let sig = placingSignature {
                                let sigW = fittedRect.width * sigWidthFraction
                                let sigH = sigW * (sig.size.height / max(1, sig.size.width))
                                let offset = totalSigOffset
                                Image(uiImage: sig)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: sigW, height: sigH)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4)
                                            .stroke(CSTheme.teal, style: StrokeStyle(lineWidth: 1.5, dash: [4]))
                                    )
                                    .position(
                                        x: geo.size.width / 2 + offset.width,
                                        y: geo.size.height / 2 + offset.height
                                    )
                                    .gesture(
                                        DragGesture()
                                            .onChanged { value in
                                                sigActiveDrag = value.translation
                                            }
                                            .onEnded { value in
                                                sigSavedOffset.width += value.translation.width
                                                sigSavedOffset.height += value.translation.height
                                                sigActiveDrag = .zero
                                            }
                                    )
                            }
                        }
                    }
                    .padding(12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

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
                                            .id("thumb_\(page.id.uuidString)_\(page.revision)")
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
                                        .stroke(selectedPageIndex == idx ? CSTheme.teal : Color.clear, lineWidth: 2.5)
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
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(isSelected ? CSTheme.teal : Color.secondary.opacity(0.14))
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
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                toolbarAction(icon: "crop", title: "Cắt góc") {
                    if let page = currentPage,
                       let orig = store.pageOriginalImage(for: page) ?? store.pageProcessedImage(for: page) {
                        activeSheet = .crop(page, orig)
                    }
                }

                toolbarAction(icon: "rotate.right", title: "Xoay") {
                    guard let page = currentPage else { return }
                    store.updatePageAppearance(
                        documentId: doc.id,
                        pageId: page.id,
                        filter: page.filter,
                        rotationDegrees: page.rotationDegrees + 90
                    )
                }

                toolbarAction(icon: "eraser.fill", title: "Xóa/Mộc") {
                    if let page = currentPage, let base = store.pageProcessedImage(for: page) {
                        activeSheet = .markup(page, base)
                    }
                }

                toolbarAction(icon: "text.viewfinder", title: "OCR chữ") {
                    if let page = currentPage {
                        activeSheet = .ocr(page)
                    }
                }

                toolbarAction(icon: "signature", title: "Chữ ký") {
                    activeSheet = .signaturePicker
                }

                PhotosPicker(selection: $appendPhotoItems, maxSelectionCount: 15, matching: .images) {
                    VStack(spacing: 4) {
                        Image(systemName: "plus.rectangle.on.rectangle")
                            .font(.body)
                        Text("Thêm ảnh")
                            .font(.caption2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(minWidth: 58)
                }

                Button(role: .destructive) {
                    guard let page = currentPage else { return }
                    store.deletePage(documentId: doc.id, pageId: page.id)
                    if selectedPageIndex >= max(1, doc.pages.count - 1) {
                        selectedPageIndex = max(0, doc.pages.count - 2)
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "trash")
                            .font(.body)
                        Text("Xóa trang")
                            .font(.caption2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(minWidth: 58)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(.bar)
    }

    private func toolbarAction(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.body)
                Text(title)
                    .font(.caption2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(minWidth: 58)
        }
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

                Button {
                    applySignatureToCurrentPage()
                } label: {
                    Text("Áp dụng chữ ký")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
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

        let sigWFrac = sigWidthFraction
        let aspect = (sig.size.height / max(1, sig.size.width)) * (base.size.width / max(1, base.size.height))
        let sigHFrac = sigWFrac * aspect

        let boxW = max(1, previewImageBoxSize.width)
        let boxH = max(1, previewImageBoxSize.height)
        let offset = totalSigOffset
        let normCenterX = 0.5 + (offset.width / boxW)
        let normCenterY = 0.5 + (offset.height / boxH)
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

    private func runOCRAllPages(doc: ScanDocument) {
        isConverting = true
        let lang = store.settings.defaultOCRLanguage
        Task {
            await store.runOCRForDocument(documentId: doc.id, language: lang)
            isConverting = false
            alertMessage = "Đã trích chữ OCR xong cho \(doc.pages.count) trang."
        }
    }

    private func exportToMarkdown(doc: ScanDocument) {
        isConverting = true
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
            isConverting = false
            do {
                let url = try DocumentExportService.exportMarkdown(title: doc.title, pagesText: texts)
                activeSheet = .share([url], UUID())
            } catch {
                alertMessage = error.localizedDescription
            }
        }
    }

    private func exportToWord(doc: ScanDocument) {
        isConverting = true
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
            isConverting = false
            do {
                let url = try DocumentExportService.exportWordDOCX(title: doc.title, pages: paired)
                activeSheet = .share([url], UUID())
            } catch {
                alertMessage = error.localizedDescription
            }
        }
    }

    private func exportToExcel(doc: ScanDocument) {
        let images = doc.pages.compactMap { store.pageProcessedImage(for: $0) }
        guard !images.isEmpty else { return }
        isConverting = true
        let lang = store.settings.defaultOCRLanguage
        Task {
            var allRows: [[String]] = []
            for img in images {
                let rows = await OCRService.recognizeTableRows(in: img, language: lang)
                allRows.append(contentsOf: rows)
            }
            isConverting = false
            guard !allRows.isEmpty else {
                alertMessage = "Không phát hiện được bảng/chữ nào trên tài liệu."
                return
            }
            do {
                let url = try DocumentExportService.exportExcelXLSX(title: doc.title, rows: allRows)
                activeSheet = .share([url], UUID())
            } catch {
                alertMessage = error.localizedDescription
            }
        }
    }

    private func exportAllImages(doc: ScanDocument) {
        let safeTitle = PDFService.sanitizeFilename(doc.title)
        var urls: [URL] = []
        for (idx, p) in doc.pages.enumerated() {
            if let img = store.pageProcessedImage(for: p),
               let data = img.jpegData(compressionQuality: 0.92) {
                let u = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeTitle)_p\(idx + 1).jpg")
                if (try? data.write(to: u, options: [.atomic])) != nil {
                    urls.append(u)
                }
            }
        }
        if urls.isEmpty {
            alertMessage = "Không có trang nào để xuất ảnh."
        } else {
            activeSheet = .share(urls, UUID())
        }
    }

    private func exportLongImage(doc: ScanDocument) {
        let images = doc.pages.compactMap { store.pageProcessedImage(for: $0) }
        guard let longImg = ImageProcessor.stitchLongImage(pages: images),
              let data = longImg.jpegData(compressionQuality: 0.90) else {
            alertMessage = "Không ghép được ảnh dài."
            return
        }
        let safeTitle = PDFService.sanitizeFilename(doc.title)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeTitle)_Long.jpg")
        do {
            try data.write(to: url, options: [.atomic])
            activeSheet = .share([url], UUID())
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func printViaAirPrint(doc: ScanDocument) {
        let images = doc.pages.compactMap { store.pageProcessedImage(for: $0) }
        do {
            let url = try PDFService.generatePDF(
                images: images,
                paperSize: store.settings.defaultPaperSize,
                quality: .high,
                filename: doc.title
            )
            DocumentExportService.printPDF(url: url, jobName: doc.title)
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func saveCurrentPageToPhotos() {
        guard let page = currentPage, let image = store.pageProcessedImage(for: page) else { return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                Task { @MainActor in
                    alertMessage = "Chưa cấp quyền Lưu ảnh. Mở Cài đặt iPhone → PanadoraScan → Ảnh để cho phép."
                }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }) { success, error in
                Task { @MainActor in
                    if success {
                        alertMessage = "Đã lưu trang hiện tại vào Thư viện ảnh."
                    } else {
                        alertMessage = error?.localizedDescription ?? "Không lưu được vào Thư viện ảnh."
                    }
                }
            }
        }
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

                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = text
                        copied = true
                    } label: {
                        Label(copied ? "Đã chép" : "Chép", systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent("OCR_\(page.id.uuidString.prefix(6)).txt")
                        try? text.write(to: url, atomically: true, encoding: .utf8)
                        shareURL = url
                    } label: {
                        Label(".TXT", systemImage: "doc.text")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        if let url = try? DocumentExportService.exportWordDOCX(title: "OCR_Export", pages: [(text: text, image: store.pageProcessedImage(for: page))]) {
                            shareURL = url
                        }
                    } label: {
                        Label("Word", systemImage: "doc.richtext")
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
    @State private var estimatedBytes: Int64?
    @State private var errorMsg: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Định dạng & Nén PDF") {
                    Picker("Khổ giấy", selection: $paperSize) {
                        ForEach(PDFPaperSize.allCases) { size in
                            Text(size.title).tag(size)
                        }
                    }
                    Picker("Mức nén / Chất lượng", selection: $quality) {
                        ForEach(PDFQuality.allCases) { q in
                            Text(q.title).tag(q)
                        }
                    }
                    if let bytes = estimatedBytes {
                        HStack {
                            Text("Dung lượng dự kiến")
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                                .foregroundStyle(CSTheme.tealDark)
                                .fontWeight(.semibold)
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
            .navigationTitle("Xuất & Nén PDF")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
            }
            .onAppear {
                paperSize = store.settings.defaultPaperSize
                quality = store.settings.defaultPDFQuality
                estimateSize()
            }
            .onChange(of: quality) { _ in estimateSize() }
            .onChange(of: paperSize) { _ in estimateSize() }
            .alert("Lỗi", isPresented: Binding(
                get: { errorMsg != nil },
                set: { if !$0 { errorMsg = nil } }
            )) {
                Button("OK") { errorMsg = nil }
            } message: {
                Text(errorMsg ?? "")
            }
        }
    }

    private func estimateSize() {
        let imgs = document.pages.compactMap { store.pageProcessedImage(for: $0) }
        var sum: Int64 = 0
        for img in imgs {
            if let data = img.jpegData(compressionQuality: quality.jpegQuality) {
                sum += Int64(data.count)
            }
        }
        estimatedBytes = sum + 4096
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
            onExported(url)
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
                        onCreateNew()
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
