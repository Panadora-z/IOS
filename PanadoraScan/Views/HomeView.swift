import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @EnvironmentObject private var store: DocumentStore

    let onOpenCamera: (CameraCaptureMode) -> Void
    let onOpenAllTools: () -> Void

    @State private var searchText = ""
    @State private var showPhotoPicker = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showPDFImporter = false
    @State private var shareURL: URL?
    @State private var alertMessage: String?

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
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    searchBarHeader
                    diamondQuickGrid
                    recentDocsSection
                }
                .padding(.bottom, 24)
            }
            .background(CSTheme.groupedBg)
            .navigationBarHidden(true)
            .photosPicker(isPresented: $showPhotoPicker, selection: $photoItems, maxSelectionCount: 30, matching: .images)
            .fileImporter(isPresented: $showPDFImporter, allowedContentTypes: [.pdf]) { result in
                do {
                    let url = try result.get()
                    let pages = try PDFService.importPDF(from: url)
                    let name = url.deletingPathExtension().lastPathComponent
                    store.createDocument(title: name, images: pages, filter: .original)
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
                        store.createDocument(images: imgs)
                    }
                    photoItems = []
                }
            }
            .sheet(isPresented: .init(
                get: { shareURL != nil },
                set: { if !$0 { shareURL = nil } }
            )) {
                if let shareURL { ShareSheet(items: [shareURL]) }
            }
            .alert("Thông báo", isPresented: .constant(alertMessage != nil)) {
                Button("OK") { alertMessage = nil }
            } message: {
                Text(alertMessage ?? "")
            }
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
                TextField("Tìm tài liệu, chữ OCR bên trong...", text: $searchText)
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
            .padding(.vertical, 10)
            .background(Color(uiColor: .systemBackground), in: Capsule())
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .background(
            LinearGradient(
                colors: [CSTheme.teal, CSTheme.tealDark],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    private var diamondQuickGrid: some View {
        LazyVGrid(columns: gridColumns, spacing: 14) {
            diamondButton(title: "Quét giấy tờ", icon: "doc.viewfinder.fill", color: CSTheme.teal) {
                onOpenCamera(.document)
            }
            diamondButton(title: "Nhập PDF", icon: "doc.badge.plus", color: .red) {
                showPDFImporter = true
            }
            diamondButton(title: "Ảnh thành PDF", icon: "photo.on.rectangle.angled", color: .blue) {
                showPhotoPicker = true
            }
            diamondButton(title: "Quét CCCD", icon: "person.text.rectangle.fill", color: .indigo) {
                onOpenCamera(.idCard)
            }
            diamondButton(title: "Trích chữ OCR", icon: "text.viewfinder", color: .cyan) {
                onOpenCamera(.ocr)
            }
            diamondButton(title: "Ảnh thẻ 3×4", icon: "person.crop.square.fill", color: .purple) {
                onOpenCamera(.idPhoto)
            }
            diamondButton(title: "Quét Sách", icon: "book.pages.fill", color: .orange) {
                onOpenCamera(.book)
            }
            diamondButton(title: "Tất cả", icon: "square.grid.2x2.fill", color: .gray) {
                onOpenAllTools()
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 12)
        .background(CSTheme.cardBg, in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 14)
    }

    private func diamondButton(title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(color)
                    .frame(width: 46, height: 46)
                    .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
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
                .background(CSTheme.cardBg, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 14)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(recentDocs) { doc in
                        NavigationLink(destination: PageEditorView(documentId: doc.id)) {
                            recentDocRow(doc)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
            }
        }
    }

    private func recentDocRow(_ doc: ScanDocument) -> some View {
        HStack(spacing: 12) {
            if let first = doc.pages.first, let img = store.pageProcessedImage(for: first) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 56, height: 74)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.18))
                    .frame(width: 56, height: 74)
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
                        .lineLimit(1)
                }

                Text(doc.updatedAt.formatted(date: .numeric, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    Label("\(doc.pages.count) trang", systemImage: "doc.plaintext")
                        .font(.caption2)
                        .padding(.horizontal, 7)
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

            Spacer()

            Button {
                quickExportPDF(doc)
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .padding(8)
            }
        }
        .padding(10)
        .background(CSTheme.cardBg, in: RoundedRectangle(cornerRadius: 14))
    }

    private func quickExportPDF(_ doc: ScanDocument) {
        let images = doc.pages.compactMap { store.pageProcessedImage(for: $0) }
        do {
            shareURL = try PDFService.generatePDF(
                images: images,
                paperSize: store.settings.defaultPaperSize,
                quality: store.settings.defaultPDFQuality,
                filename: doc.title
            )
        } catch {
            alertMessage = error.localizedDescription
        }
    }
}
