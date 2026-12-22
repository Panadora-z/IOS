import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var store: DocumentStore

    let onOpenCamera: () -> Void
    let onOpenDocument: (UUID) -> Void

    private enum ActiveSheet: Identifiable {
        case pdfPicker
        case idCard
        case moveFolder(ScanDocument)
        case share(URL)

        var id: String {
            switch self {
            case .pdfPicker: return "pdfPicker"
            case .idCard: return "idCard"
            case .moveFolder(let d): return "move_\(d.id.uuidString)"
            case .share(let u): return "share_\(u.absoluteString)"
            }
        }
    }

    @State private var searchText = ""
    @State private var selectedFolderId: UUID?
    @State private var unlockedFolderIds: Set<UUID> = []
    @State private var sortOrder: DocumentSortOrder = .updatedDesc
    @State private var isGridView = true

    @State private var activeSheet: ActiveSheet?
    @State private var isImporting = false
    @State private var showPhotoPicker = false
    @State private var photoItems: [PhotosPickerItem] = []

    @State private var showNewFolderAlert = false
    @State private var newFolderName = ""

    @State private var renamingDoc: ScanDocument?
    @State private var renameInput = ""
    @State private var deletingDoc: ScanDocument?
    @State private var alertMessage: String?
    @State private var pendingLockedPDFURL: URL?
    @State private var pdfPasswordInput = ""
    @State private var pdfPasswordMessage = "Nhập mật khẩu để mở file PDF này."

    private var filteredDocuments: [ScanDocument] {
        let base = store.documents.filter { doc in
            if let fid = selectedFolderId {
                guard doc.folderId == fid else { return false }
            } else if let docFolderId = doc.folderId,
                      let folder = store.folders.first(where: { $0.id == docFolderId }),
                      folder.isLocked,
                      !unlockedFolderIds.contains(folder.id) {
                return false
            }

            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if q.isEmpty { return true }
            return doc.searchableText.localizedCaseInsensitiveContains(q)
        }

        return base.sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned && !b.isPinned }
            switch sortOrder {
            case .updatedDesc: return a.updatedAt > b.updatedAt
            case .createdDesc: return a.createdAt > b.createdAt
            case .titleAsc: return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
            case .pagesDesc: return a.pages.count > b.pages.count
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            folderChipsBar
            if filteredDocuments.isEmpty {
                emptyStateView
            } else if isGridView {
                gridContent
            } else {
                listContent
            }
        }
        .background(CSTheme.groupedBg)
        .navigationTitle("Tất cả tài liệu")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .searchable(text: $searchText, prompt: "Tìm tên hoặc nội dung OCR...")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Button {
                        showPhotoPicker = true
                    } label: {
                        Label("Chọn ảnh từ Thư viện", systemImage: "photo.on.rectangle")
                    }
                    Button {
                        activeSheet = .pdfPicker
                    } label: {
                        Label("Nhập file PDF", systemImage: "doc.fill")
                    }
                    Button {
                        activeSheet = .idCard
                    } label: {
                        Label("Quét CCCD 2 mặt", systemImage: "person.text.rectangle")
                    }
                } label: {
                    Image(systemName: "plus.circle")
                }

                Button {
                    showNewFolderAlert = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                }

                Menu {
                    Picker("Sắp xếp", selection: $sortOrder) {
                        ForEach(DocumentSortOrder.allCases) { s in
                            Text(s.title).tag(s)
                        }
                    }
                    Divider()
                    Button {
                        isGridView.toggle()
                    } label: {
                        Label(isGridView ? "Xem dạng danh sách" : "Xem dạng lưới",
                              systemImage: isGridView ? "list.bullet" : "square.grid.2x2")
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
            }
        }
        .overlay {
            if isImporting {
                ProgressView("Đang nhập tài liệu...")
                    .padding(18)
                    .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 14))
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
            case .idCard:
                IDCardScanSheet()
            case .moveFolder(let doc):
                MoveFolderSheet(document: doc)
            case .share(let url):
                ShareSheet(items: [url])
            }
        }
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
                    let doc = store.createDocument(folderId: selectedFolderId, images: imgs)
                    onOpenDocument(doc.id)
                }
            }
        }
        .alert("Tạo thư mục mới", isPresented: $showNewFolderAlert) {
            TextField("Tên thư mục", text: $newFolderName)
            Button("Tạo thường") {
                _ = store.createFolder(name: newFolderName, isLocked: false)
                newFolderName = ""
            }
            Button("Tạo & Khóa Face ID") {
                _ = store.createFolder(name: newFolderName, isLocked: true)
                newFolderName = ""
            }
            Button("Hủy", role: .cancel) { newFolderName = "" }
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

    private var folderChipsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chipButton(title: "Tất cả", icon: "tray.full", isSelected: selectedFolderId == nil) {
                    selectedFolderId = nil
                }

                ForEach(store.folders) { folder in
                    chipButton(
                        title: folder.name,
                        icon: folder.isLocked ? "lock.fill" : "folder.fill",
                        isSelected: selectedFolderId == folder.id
                    ) {
                        selectFolder(folder)
                    }
                    .contextMenu {
                        Button {
                            store.toggleFolderLock(folder.id)
                        } label: {
                            Label(folder.isLocked ? "Mở khóa thư mục" : "Khóa bằng Face ID",
                                  systemImage: folder.isLocked ? "lock.open" : "lock")
                        }
                        Button(role: .destructive) {
                            if selectedFolderId == folder.id { selectedFolderId = nil }
                            store.deleteFolder(folder.id)
                        } label: {
                            Label("Xóa thư mục", systemImage: "trash")
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    private func selectFolder(_ folder: ScanFolder) {
        if folder.isLocked && !unlockedFolderIds.contains(folder.id) {
            Task {
                let ok = await BiometricAuthService.authenticate(reason: "Mở thư mục '\(folder.name)'")
                if ok {
                    unlockedFolderIds.insert(folder.id)
                    selectedFolderId = folder.id
                }
            }
        } else {
            selectedFolderId = folder.id
        }
    }

    private func chipButton(title: String, icon: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(isSelected ? CSTheme.teal : Color.secondary.opacity(0.14))
                .foregroundStyle(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var gridContent: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
                ForEach(filteredDocuments) { doc in
                    gridCard(doc)
                }
            }
            .padding()
        }
    }

    private func gridCard(_ doc: ScanDocument) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                onOpenDocument(doc.id)
            } label: {
                ZStack(alignment: .topTrailing) {
                    if let first = doc.pages.first, let img = store.pageProcessedImage(for: first) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .id("grid_\(first.id.uuidString)_\(first.revision)")
                            .frame(height: 175)
                            .frame(maxWidth: .infinity)
                            .clipped()
                    } else {
                        Color.secondary.opacity(0.15)
                            .frame(height: 175)
                    }

                    HStack(spacing: 4) {
                        if doc.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.caption2)
                                .padding(5)
                                .background(.orange, in: Circle())
                                .foregroundStyle(.white)
                        }
                        Text("\(doc.pages.count) tr")
                            .font(.caption2.bold())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.65), in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .padding(8)
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)

            HStack(alignment: .center, spacing: 4) {
                Button {
                    onOpenDocument(doc.id)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(doc.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(doc.updatedAt.formatted(date: .numeric, time: .shortened))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)

                Menu {
                    documentContextMenu(doc)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .padding(4)
                }
            }
        }
        .padding(8)
        .background(CSTheme.cardBg, in: RoundedRectangle(cornerRadius: 14))
    }

    private var listContent: some View {
        List {
            ForEach(filteredDocuments) { doc in
                HStack(spacing: 12) {
                    Button {
                        onOpenDocument(doc.id)
                    } label: {
                        HStack(spacing: 12) {
                            if let first = doc.pages.first, let img = store.pageProcessedImage(for: first) {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .id("list_\(first.id.uuidString)_\(first.revision)")
                                    .frame(width: 48, height: 64)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            } else {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.secondary.opacity(0.2))
                                    .frame(width: 48, height: 64)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 4) {
                                    if doc.isPinned {
                                        Image(systemName: "pin.fill")
                                            .font(.caption2)
                                            .foregroundStyle(.orange)
                                    }
                                    Text(doc.title)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                }
                                Text("\(doc.pages.count) trang • \(doc.updatedAt.formatted(date: .numeric, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Menu {
                        documentContextMenu(doc)
                    } label: {
                        Image(systemName: "ellipsis")
                            .foregroundStyle(.secondary)
                            .padding(8)
                    }
                }
            }
            .onDelete { offsets in
                for idx in offsets {
                    store.deleteDocument(filteredDocuments[idx].id)
                }
            }
        }
        .listStyle(.plain)
    }

    @ViewBuilder
    private func documentContextMenu(_ doc: ScanDocument) -> some View {
        Button {
            onOpenDocument(doc.id)
        } label: {
            Label("Mở & Chỉnh sửa", systemImage: "square.and.pencil")
        }

        Button {
            exportDocPDF(doc)
        } label: {
            Label("Xuất PDF", systemImage: "square.and.arrow.up")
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
            activeSheet = .moveFolder(doc)
        } label: {
            Label("Chuyển thư mục", systemImage: "folder")
        }

        Divider()

        Button(role: .destructive) {
            deletingDoc = doc
        } label: {
            Label("Xóa tài liệu", systemImage: "trash")
        }
    }

    private func importExternalFile(_ url: URL, password: String? = nil) {
        isImporting = true
        Task {
            do {
                let imported = try await PDFService.importFileAsync(from: url, password: password)
                let doc = store.createDocument(title: imported.title, folderId: selectedFolderId, images: imported.images, filter: .original)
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

    private func exportDocPDF(_ doc: ScanDocument) {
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

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "doc.viewfinder")
                .font(.system(size: 58))
                .foregroundStyle(CSTheme.teal.opacity(0.85))
            Text("Chưa có tài liệu nào")
                .font(.title3.weight(.semibold))
            Text("Bấm nút Camera ở giữa thanh dưới hoặc nút + góc phải để bắt đầu quét.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
            Button {
                onOpenCamera()
            } label: {
                Label("Mở Camera Quét", systemImage: "camera.fill")
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            Spacer()
        }
    }
}

private struct MoveFolderSheet: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    let document: ScanDocument

    var body: some View {
        NavigationStack {
            List {
                Button {
                    store.moveDocument(document.id, to: nil)
                    dismiss()
                } label: {
                    HStack {
                        Label("Không thuộc thư mục", systemImage: "tray")
                        Spacer()
                        if document.folderId == nil {
                            Image(systemName: "checkmark").foregroundStyle(CSTheme.teal)
                        }
                    }
                }

                ForEach(store.folders) { folder in
                    Button {
                        store.moveDocument(document.id, to: folder.id)
                        dismiss()
                    } label: {
                        HStack {
                            Label(folder.name, systemImage: folder.isLocked ? "lock.fill" : "folder")
                            Spacer()
                            if document.folderId == folder.id {
                                Image(systemName: "checkmark").foregroundStyle(CSTheme.teal)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Chuyển vào thư mục")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}
