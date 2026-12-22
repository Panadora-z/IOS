import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @EnvironmentObject private var store: DocumentStore

    let onOpenCamera: (CameraCaptureMode) -> Void
    let onOpenAllTools: () -> Void
    let onOpenDocument: (UUID) -> Void

    private enum ActiveSheet: Identifiable {
        case pdfPicker
        case webToPDF
        case share(URL)

        var id: String {
            switch self {
            case .pdfPicker: return "pdfPicker"
            case .webToPDF: return "webToPDF"
            case .share(let u): return "share_\(u.absoluteString)"
            }
        }
    }

    @State private var searchText = ""
    @State private var showPhotoPicker = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var activeSheet: ActiveSheet?
    @State private var isImporting = false
    @State private var renamingDoc: ScanDocument?
    @State private var renameInput = ""
    @State private var deletingDoc: ScanDocument?
    @State private var alertMessage: String?
    @State private var pendingLockedPDFURL: URL?
    @State private var pdfPasswordInput = ""
    @State private var pdfPasswordMessage = "Nhập mật khẩu để mở file PDF này."

    private var recentDocs: [ScanDocument] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let list = store.documents.filter { doc in
            if let fid = doc.folderId,
               let folder = store.folders.first(where: { $0.id == fid }),
               folder.isLocked {
                return false
            }
            if q.isEmpty { return true }
            return doc.searchableText.localizedCaseInsensitiveContains(q)
        }
        return Array(list.sorted { $0.updatedAt > $1.updatedAt }.prefix(20))
    }

    private let gridColumns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        VStack(spacing: 0) {
            searchBarHeader

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    diamondQuickGrid
                        .padding(.top, 14)
                    recentDocsSection
                }
                .padding(.bottom, 20)
            }
            .background(CSTheme.groupedBg)
        }
        .overlay {
            if isImporting {
                ProgressView("Đang nhập tài liệu...")
                    .padding(18)
                    .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItems, maxSelectionCount: 30, matching: .images)
        .onChange(of: photoItems) { items in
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
                photoItems = []
                isImporting = false
                if !imgs.isEmpty {
                    let doc = store.createDocument(images: imgs)
                    onOpenDocument(doc.id)
                }
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .pdfPicker:
                DocumentPickerView(contentTypes: [.pdf, .image], allowsMultipleSelection: false) { urls in
                    activeSheet = nil
                    if let first = urls.first {
                        importExternalFile(first)
                    }
                } onCancel: {
                    activeSheet = nil
                }
            case .webToPDF:
                WebToPDFView()
            case .share(let url):
                ShareSheet(items: [url])
            }
        }
        .alert("Đổi tên tài liệu", isPresented: .init(
            get: { renamingDoc != nil },
            set: { if !$0 { renamingDoc = nil } }
        )) {
            TextField("Tên mới", text: $renameInput)
            Button("Lưu") {
                if let doc = renamingDoc {
                    store.renameDocument(doc.id, title: renameInput)
                }
                renamingDoc = nil
            }
            Button("Hủy", role: .cancel) { renamingDoc = nil }
        }
        .confirmationDialog(
            "Xóa tài liệu?",
            isPresented: .init(
                get: { deletingDoc != nil },
                set: { if !$0 { deletingDoc = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Xóa vĩnh viễn", role: .destructive) {
                if let doc = deletingDoc {
                    store.deleteDocument(doc.id)
                }
                deletingDoc = nil
            }
            Button("Hủy", role: .cancel) { deletingDoc = nil }
        } message: {
            Text(deletingDoc?.title ?? "")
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

    private var searchBarHeader: some View {
        VStack(spacing: 12) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "doc.viewfinder.fill")
                        .font(.title2)
                        .foregroundStyle(.white)
                    Text("PanadoraScan")
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    onOpenCamera(.qr)
                } label: {
                    Image(systemName: "qrcode.viewfinder")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(Color.white.opacity(0.18), in: Circle())
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Tìm tài liệu, chữ OCR...", text: $searchText)
                    .font(.subheadline)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color(uiColor: .systemBackground), in: Capsule())
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 14)
        .background(
            LinearGradient(
                colors: [CSTheme.teal, CSTheme.tealDark],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea(edges: .top)
        )
    }

    private var diamondQuickGrid: some View {
        LazyVGrid(columns: gridColumns, spacing: 14) {
            diamondButton(title: "Quét giấy", icon: "doc.viewfinder.fill", color: CSTheme.teal) {
                onOpenCamera(.document)
            }
            diamondButton(title: "Nhập PDF", icon: "doc.badge.plus", color: .red) {
                activeSheet = .pdfPicker
            }
            diamondButton(title: "Ảnh → PDF", icon: "photo.on.rectangle.angled", color: .blue) {
                showPhotoPicker = true
            }
            diamondButton(title: "Quét CCCD", icon: "person.text.rectangle.fill", color: .indigo) {
                onOpenCamera(.idCard)
            }
            diamondButton(title: "Quét OCR", icon: "text.viewfinder", color: .cyan) {
                onOpenCamera(.ocr)
            }
            diamondButton(title: "Ảnh thẻ", icon: "person.crop.square.fill", color: .purple) {
                onOpenCamera(.idPhoto)
            }
            diamondButton(title: "Web → PDF", icon: "globe", color: .teal) {
                activeSheet = .webToPDF
            }
            diamondButton(title: "Tất cả", icon: "square.grid.2x2.fill", color: .gray) {
                onOpenAllTools()
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 10)
        .background(CSTheme.cardBg, in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 14)
    }

    private func diamondButton(title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(color)
                    .frame(width: 44, height: 44)
                    .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 13))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private var recentDocsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tài liệu gần đây")
                    .font(.headline)
                Spacer()
                Text("\(store.documents.count) bộ")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)

            if recentDocs.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 42))
                        .foregroundStyle(CSTheme.teal.opacity(0.75))
                    Text("Chưa có tài liệu nào")
                        .font(.subheadline.weight(.semibold))
                    Text("Bấm nút Camera ở giữa hoặc chọn công cụ bên trên để quét ngay.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 34)
                .padding(.horizontal, 16)
                .background(CSTheme.cardBg, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 14)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(recentDocs) { doc in
                        recentDocRow(doc)
                    }
                }
                .padding(.horizontal, 14)
            }
        }
    }

    private func recentDocRow(_ doc: ScanDocument) -> some View {
        HStack(spacing: 12) {
            Button {
                onOpenDocument(doc.id)
            } label: {
                HStack(spacing: 12) {
                    if let first = doc.pages.first, let img = store.pageProcessedImage(for: first) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .id("\(first.id.uuidString)_\(first.revision)")
                            .frame(width: 54, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.secondary.opacity(0.18))
                            .frame(width: 54, height: 72)
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 5) {
                            if doc.isPinned {
                                Image(systemName: "pin.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                            Text(doc.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }

                        Text(doc.updatedAt.formatted(date: .numeric, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        HStack(spacing: 6) {
                            Text("\(doc.pages.count) trang")
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(CSTheme.teal.opacity(0.12), in: Capsule())
                                .foregroundStyle(CSTheme.tealDark)

                            if doc.pages.contains(where: { !$0.ocrText.isEmpty }) {
                                Text("OCR")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.blue.opacity(0.12), in: Capsule())
                                    .foregroundStyle(.blue)
                            }
                        }
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 4) {
                Button {
                    quickExportPDF(doc)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)

                Menu {
                    Button {
                        onOpenDocument(doc.id)
                    } label: {
                        Label("Mở & Chỉnh sửa", systemImage: "square.and.pencil")
                    }
                    Button {
                        store.togglePin(doc.id)
                    } label: {
                        Label(doc.isPinned ? "Bỏ ghim" : "Ghim lên đầu", systemImage: doc.isPinned ? "pin.slash" : "pin")
                    }
                    Button {
                        renameInput = doc.title
                        renamingDoc = doc
                    } label: {
                        Label("Đổi tên", systemImage: "pencil")
                    }
                    Button {
                        quickExportPDF(doc)
                    } label: {
                        Label("Xuất PDF", systemImage: "doc.richtext")
                    }
                    Divider()
                    Button(role: .destructive) {
                        deletingDoc = doc
                    } label: {
                        Label("Xóa tài liệu", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                }
            }
        }
        .padding(10)
        .background(CSTheme.cardBg, in: RoundedRectangle(cornerRadius: 14))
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

    private func quickExportPDF(_ doc: ScanDocument) {
        let images = doc.pages.compactMap { store.pageProcessedImage(for: $0) }
        do {
            let url = try PDFService.generatePDF(
                images: images,
                paperSize: store.settings.defaultPaperSize,
                quality: store.settings.defaultPDFQuality,
                filename: doc.title
            )
            activeSheet = .share(url)
        } catch {
            alertMessage = error.localizedDescription
        }
    }
}
