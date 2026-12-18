import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

struct LibraryView: View {
    @EnvironmentObject private var store: DocumentStore

    @State private var searchText = ""
    @State private var selectedFolderId: UUID?
    @State private var unlockedFolderIds: Set<UUID> = []
    @State private var sortOrder: DocumentSortOrder = .updatedDesc
    @State private var isGridView = true

    @State private var showDocScanner = false
    @State private var showIDCardSheet = false
    @State private var showPDFImporter = false
    @State private var showPhotoPicker = false
    @State private var photoItems: [PhotosPickerItem] = []

    @State private var showNewFolderAlert = false
    @State private var newFolderName = ""

    @State private var renamingDoc: ScanDocument?
    @State private var renameInput = ""
    @State private var movingDoc: ScanDocument?
    @State private var alertMessage: String?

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
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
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

                floatingActionButtons
            }
            .navigationTitle("PanadoraScan")
            .searchable(text: $searchText, prompt: "Tìm tên hoặc nội dung chữ OCR...")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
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
            .sheet(isPresented: $showDocScanner) {
                DocumentScannerView(
                    onScanComplete: { images in
                        showDocScanner = false
                        if !images.isEmpty {
                            store.createDocument(folderId: selectedFolderId, images: images)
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
            .sheet(item: $movingDoc) { doc in
                MoveFolderSheet(document: doc)
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $photoItems, maxSelectionCount: 30, matching: .images)
            .fileImporter(isPresented: $showPDFImporter, allowedContentTypes: [.pdf]) { result in
                do {
                    let url = try result.get()
                    let pages = try PDFService.importPDF(from: url)
                    let name = url.deletingPathExtension().lastPathComponent
                    store.createDocument(title: name, folderId: selectedFolderId, images: pages, filter: .original)
                } catch {
                    alertMessage = error.localizedDescription
                }
            }
            .onChange(of: photoItems) { items in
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
                        store.createDocument(folderId: selectedFolderId, images: imgs)
                    }
                    photoItems = []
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
            .alert("Thông báo", isPresented: .constant(alertMessage != nil)) {
                Button("OK") { alertMessage = nil }
            } message: {
                Text(alertMessage ?? "")
            }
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
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(isSelected ? Color.accentColor : Color.secondary.opacity(0.14))
                .foregroundStyle(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
    }

    private var gridContent: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
                ForEach(filteredDocuments) { doc in
                    NavigationLink(destination: PageEditorView(documentId: doc.id)) {
                        DocumentGridCard(doc: doc)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { documentContextMenu(doc) }
                }
            }
            .padding()
            .padding(.bottom, 84)
        }
    }

    private var listContent: some View {
        List {
            ForEach(filteredDocuments) { doc in
                NavigationLink(destination: PageEditorView(documentId: doc.id)) {
                    HStack(spacing: 12) {
                        if let first = doc.pages.first, let img = store.pageProcessedImage(for: first) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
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
                                    .lineLimit(1)
                            }
                            Text("\(doc.pages.count) trang • \(doc.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .contextMenu { documentContextMenu(doc) }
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
            movingDoc = doc
        } label: {
            Label("Chuyển thư mục", systemImage: "folder")
        }

        Divider()

        Button(role: .destructive) {
            store.deleteDocument(doc.id)
        } label: {
            Label("Xóa tài liệu", systemImage: "trash")
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "doc.viewfinder")
                .font(.system(size: 58))
                .foregroundStyle(Color.accentColor.opacity(0.8))
            Text("Chưa có tài liệu nào")
                .font(.title3.weight(.semibold))
            Text("Bấm nút Camera bên dưới để quét giấy tờ, nhập ảnh hoặc mở PDF.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
            Spacer()
        }
    }

    private var floatingActionButtons: some View {
        HStack(spacing: 12) {
            Menu {
                Button {
                    showPhotoPicker = true
                } label: {
                    Label("Chọn từ Thư viện ảnh", systemImage: "photo.on.rectangle")
                }
                Button {
                    showPDFImporter = true
                } label: {
                    Label("Nhập file PDF", systemImage: "doc.fill")
                }
                Button {
                    showIDCardSheet = true
                } label: {
                    Label("Quét CCCD / 2 mặt", systemImage: "person.text.rectangle")
                }
            } label: {
                Image(systemName: "plus")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 50, height: 50)
                    .background(.regularMaterial, in: Circle())
                    .shadow(radius: 6, y: 3)
            }

            Button {
                if VNDocumentCameraViewController.isSupported {
                    showDocScanner = true
                } else {
                    alertMessage = "Thiết bị này không hỗ trợ camera quét tài liệu."
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "camera.fill")
                    Text("Quét ngay")
                        .fontWeight(.semibold)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .frame(height: 52)
                .background(Color.accentColor.gradient, in: Capsule())
                .shadow(color: Color.accentColor.opacity(0.35), radius: 8, y: 4)
            }
        }
        .padding(.trailing, 20)
        .padding(.bottom, 16)
    }
}

private struct DocumentGridCard: View {
    @EnvironmentObject private var store: DocumentStore
    let doc: ScanDocument

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                if let first = doc.pages.first, let img = store.pageProcessedImage(for: first) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 185)
                        .frame(maxWidth: .infinity)
                        .clipped()
                } else {
                    Color.secondary.opacity(0.15)
                        .frame(height: 185)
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
            .clipShape(RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 2) {
                Text(doc.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(doc.updatedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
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
                            Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                        }
                    }
                }

                ForEach(store.folders) { folder in
                    Button {
                        store.moveDocument(document.id, to: folder.id)
                        dismiss()
                    } label: {
                        HStack {
                            Label(folder.name, systemImage: folder.isLocked ? "lock.folder" : "folder")
                            Spacer()
                            if document.folderId == folder.id {
                                Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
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
