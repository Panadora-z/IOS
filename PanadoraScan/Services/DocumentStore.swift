import Foundation
import UIKit

@MainActor
final class DocumentStore: ObservableObject {
    @Published var documents: [ScanDocument] = []
    @Published var folders: [ScanFolder] = []
    @Published var signatures: [SavedSignature] = []
    @Published var settings: AppSettings = AppSettings()

    private let fileManager = FileManager.default
    private let rootURL: URL
    private let pagesURL: URL
    private let signaturesURL: URL
    private let metadataURL: URL

    init() {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.rootURL = appSupport.appendingPathComponent("PanadoraScan", isDirectory: true)
        self.pagesURL = rootURL.appendingPathComponent("Pages", isDirectory: true)
        self.signaturesURL = rootURL.appendingPathComponent("Signatures", isDirectory: true)
        self.metadataURL = rootURL.appendingPathComponent("library.json", isDirectory: false)

        ensureDirectories()
        load()
    }

    private func ensureDirectories() {
        try? fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: pagesURL, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: signaturesURL, withIntermediateDirectories: true)
    }

    func load() {
        guard fileManager.fileExists(atPath: metadataURL.path) else { return }
        do {
            let data = try Data(contentsOf: metadataURL)
            let payload = try JSONDecoder().decode(LibraryArchivePayload.self, from: data)
            self.documents = payload.documents
            self.folders = payload.folders
            self.signatures = payload.signatures
            self.settings = payload.settings
        } catch {
            print("Failed to load library:", error)
        }
    }

    func save() {
        let payload = LibraryArchivePayload(
            documents: documents,
            folders: folders,
            signatures: signatures,
            settings: settings
        )
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted]
            let data = try encoder.encode(payload)
            try data.write(to: metadataURL, options: [.atomic])
        } catch {
            print("Failed to save library:", error)
        }
    }

    // MARK: - Image Access

    func pageOriginalImage(for page: ScanPage) -> UIImage? {
        let url = pagesURL.appendingPathComponent(page.originalFilename)
        return UIImage(contentsOfFile: url.path)
    }

    func pageProcessedImage(for page: ScanPage) -> UIImage? {
        let procURL = pagesURL.appendingPathComponent(page.processedFilename)
        if let img = UIImage(contentsOfFile: procURL.path) {
            return img
        }
        return pageOriginalImage(for: page)
    }

    func pageProcessedURL(for page: ScanPage) -> URL {
        pagesURL.appendingPathComponent(page.processedFilename)
    }

    func signatureImage(for signature: SavedSignature) -> UIImage? {
        let url = signaturesURL.appendingPathComponent(signature.filename)
        return UIImage(contentsOfFile: url.path)
    }

    private func writeJPEG(_ image: UIImage, filename: String, directory: URL, quality: CGFloat = 0.90) {
        let normalized = ImageProcessor.normalizeOrientation(image)
        if let data = normalized.jpegData(compressionQuality: quality) {
            try? data.write(to: directory.appendingPathComponent(filename), options: [.atomic])
        }
    }

    private func writePNG(_ image: UIImage, filename: String, directory: URL) {
        if let data = image.pngData() {
            try? data.write(to: directory.appendingPathComponent(filename), options: [.atomic])
        }
    }

    // MARK: - Document Operations

    @discardableResult
    func createDocument(
        title: String? = nil,
        folderId: UUID? = nil,
        tags: [String] = [],
        images: [UIImage],
        filter: ScanFilterType? = nil,
        runOCRInBackground: Bool = true
    ) -> ScanDocument {
        let chosenFilter = filter ?? settings.defaultFilter
        let docTitle = (title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? title!
            : defaultDocumentTitle()

        var builtPages: [ScanPage] = []
        for image in images {
            let page = buildPage(from: image, filter: chosenFilter)
            builtPages.append(page)
        }

        let doc = ScanDocument(
            title: docTitle,
            folderId: folderId,
            tags: tags,
            pages: builtPages,
            createdAt: Date(),
            updatedAt: Date(),
            isPinned: false
        )
        documents.insert(doc, at: 0)
        save()

        if runOCRInBackground && settings.autoRunOCR {
            let docId = doc.id
            let lang = settings.defaultOCRLanguage
            Task {
                await self.runOCRForDocument(documentId: docId, language: lang)
            }
        }
        return doc
    }

    func appendPages(to documentId: UUID, images: [UIImage], filter: ScanFilterType? = nil) {
        guard let idx = documents.firstIndex(where: { $0.id == documentId }) else { return }
        let chosenFilter = filter ?? settings.defaultFilter
        let newPages = images.map { buildPage(from: $0, filter: chosenFilter) }
        documents[idx].pages.append(contentsOf: newPages)
        documents[idx].updatedAt = Date()
        save()

        if settings.autoRunOCR {
            let lang = settings.defaultOCRLanguage
            let pageIds = Set(newPages.map(\.id))
            Task {
                for page in newPages where pageIds.contains(page.id) {
                    if let img = self.pageProcessedImage(for: page) {
                        let text = await OCRService.recognizeText(in: img, language: lang)
                        self.updatePageOCR(documentId: documentId, pageId: page.id, text: text)
                    }
                }
            }
        }
    }

    private func buildPage(from image: UIImage, filter: ScanFilterType) -> ScanPage {
        let pageId = UUID()
        let origName = "\(pageId.uuidString)_orig.jpg"
        let procName = "\(pageId.uuidString)_proc.jpg"
        let normalized = ImageProcessor.normalizeOrientation(image)
        writeJPEG(normalized, filename: origName, directory: pagesURL, quality: 0.92)
        let processed = ImageProcessor.process(normalized, filter: filter, rotationDegrees: 0)
        writeJPEG(processed, filename: procName, directory: pagesURL, quality: 0.90)
        return ScanPage(
            id: pageId,
            originalFilename: origName,
            processedFilename: procName,
            filter: filter,
            rotationDegrees: 0,
            ocrText: "",
            createdAt: Date()
        )
    }

    func updatePageAppearance(
        documentId: UUID,
        pageId: UUID,
        filter: ScanFilterType,
        rotationDegrees: Int
    ) {
        guard let dIdx = documents.firstIndex(where: { $0.id == documentId }),
              let pIdx = documents[dIdx].pages.firstIndex(where: { $0.id == pageId }) else { return }

        let page = documents[dIdx].pages[pIdx]
        guard let orig = pageOriginalImage(for: page) else { return }

        let normalizedRot = ((rotationDegrees % 360) + 360) % 360
        let updated = ImageProcessor.process(orig, filter: filter, rotationDegrees: normalizedRot)
        writeJPEG(updated, filename: page.processedFilename, directory: pagesURL, quality: 0.90)

        documents[dIdx].pages[pIdx].filter = filter
        documents[dIdx].pages[pIdx].rotationDegrees = normalizedRot
        documents[dIdx].pages[pIdx].revision += 1
        documents[dIdx].updatedAt = Date()
        save()
    }

    /// Lưu kết quả Cắt 4 góc: cập nhật luôn ảnh gốc nền (_orig.jpg) để khi đổi bộ lọc hay xoay sau đó không bị mất góc đã cắt.
    func applyCroppedPage(
        documentId: UUID,
        pageId: UUID,
        croppedBaseImage: UIImage,
        filter: ScanFilterType
    ) {
        guard let dIdx = documents.firstIndex(where: { $0.id == documentId }),
              let pIdx = documents[dIdx].pages.firstIndex(where: { $0.id == pageId }) else { return }

        let page = documents[dIdx].pages[pIdx]
        let normalized = ImageProcessor.normalizeOrientation(croppedBaseImage)
        writeJPEG(normalized, filename: page.originalFilename, directory: pagesURL, quality: 0.92)
        let processed = ImageProcessor.process(normalized, filter: filter, rotationDegrees: 0)
        writeJPEG(processed, filename: page.processedFilename, directory: pagesURL, quality: 0.90)

        documents[dIdx].pages[pIdx].filter = filter
        documents[dIdx].pages[pIdx].rotationDegrees = 0
        documents[dIdx].pages[pIdx].revision += 1
        documents[dIdx].updatedAt = Date()
        save()
    }

    /// Lưu kết quả Chữ ký / Che Mosaic / Đóng mộc / Xóa chữ tay: đồng bộ vào nền để bấm Xoay hoặc Lọc sau đó không làm bay chữ ký/con dấu.
    func replaceProcessedPage(documentId: UUID, pageId: UUID, image: UIImage) {
        guard let dIdx = documents.firstIndex(where: { $0.id == documentId }),
              let pIdx = documents[dIdx].pages.firstIndex(where: { $0.id == pageId }) else { return }

        let page = documents[dIdx].pages[pIdx]
        let normalized = ImageProcessor.normalizeOrientation(image)
        writeJPEG(normalized, filename: page.originalFilename, directory: pagesURL, quality: 0.92)
        writeJPEG(normalized, filename: page.processedFilename, directory: pagesURL, quality: 0.92)
        documents[dIdx].pages[pIdx].filter = .original
        documents[dIdx].pages[pIdx].rotationDegrees = 0
        documents[dIdx].pages[pIdx].revision += 1
        documents[dIdx].updatedAt = Date()
        save()
    }

    func updatePageOCR(documentId: UUID, pageId: UUID, text: String) {
        guard let dIdx = documents.firstIndex(where: { $0.id == documentId }),
              let pIdx = documents[dIdx].pages.firstIndex(where: { $0.id == pageId }) else { return }
        documents[dIdx].pages[pIdx].ocrText = text
        documents[dIdx].updatedAt = Date()
        save()
    }

    func runOCRForDocument(documentId: UUID, language: OCRLanguageOption) async {
        guard let doc = documents.first(where: { $0.id == documentId }) else { return }
        for page in doc.pages {
            guard let img = pageProcessedImage(for: page) else { continue }
            let text = await OCRService.recognizeText(in: img, language: language)
            updatePageOCR(documentId: documentId, pageId: page.id, text: text)
        }
    }

    func reorderPages(documentId: UUID, fromOffsets: IndexSet, toOffset: Int) {
        guard let idx = documents.firstIndex(where: { $0.id == documentId }) else { return }
        documents[idx].pages.move(fromOffsets: fromOffsets, toOffset: toOffset)
        documents[idx].updatedAt = Date()
        save()
    }

    func deletePage(documentId: UUID, pageId: UUID) {
        guard let dIdx = documents.firstIndex(where: { $0.id == documentId }),
              let pIdx = documents[dIdx].pages.firstIndex(where: { $0.id == pageId }) else { return }
        let page = documents[dIdx].pages.remove(at: pIdx)
        try? fileManager.removeItem(at: pagesURL.appendingPathComponent(page.originalFilename))
        try? fileManager.removeItem(at: pagesURL.appendingPathComponent(page.processedFilename))
        documents[dIdx].updatedAt = Date()
        save()
    }

    func deleteDocument(_ id: UUID) {
        guard let idx = documents.firstIndex(where: { $0.id == id }) else { return }
        let doc = documents.remove(at: idx)
        for page in doc.pages {
            try? fileManager.removeItem(at: pagesURL.appendingPathComponent(page.originalFilename))
            try? fileManager.removeItem(at: pagesURL.appendingPathComponent(page.processedFilename))
        }
        save()
    }

    func renameDocument(_ id: UUID, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = documents.firstIndex(where: { $0.id == id }) else { return }
        documents[idx].title = trimmed
        documents[idx].updatedAt = Date()
        save()
    }

    func updateTags(documentId: UUID, tags: [String]) {
        guard let idx = documents.firstIndex(where: { $0.id == documentId }) else { return }
        documents[idx].tags = tags
        documents[idx].updatedAt = Date()
        save()
    }

    func moveDocument(_ id: UUID, to folderId: UUID?) {
        guard let idx = documents.firstIndex(where: { $0.id == id }) else { return }
        documents[idx].folderId = folderId
        documents[idx].updatedAt = Date()
        save()
    }

    func togglePin(_ id: UUID) {
        guard let idx = documents.firstIndex(where: { $0.id == id }) else { return }
        documents[idx].isPinned.toggle()
        save()
    }

    // MARK: - Folders

    @discardableResult
    func createFolder(name: String, isLocked: Bool = false, colorHex: String = "#147AF5") -> ScanFolder? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let folder = ScanFolder(name: trimmed, isLocked: isLocked, colorHex: colorHex)
        folders.append(folder)
        save()
        return folder
    }

    func toggleFolderLock(_ id: UUID) {
        guard let idx = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[idx].isLocked.toggle()
        save()
    }

    func deleteFolder(_ id: UUID) {
        folders.removeAll { $0.id == id }
        for i in documents.indices where documents[i].folderId == id {
            documents[i].folderId = nil
        }
        save()
    }

    // MARK: - Signatures

    func saveSignature(image: UIImage) {
        let sigId = UUID()
        let name = "\(sigId.uuidString).png"
        writePNG(image, filename: name, directory: signaturesURL)
        signatures.insert(SavedSignature(id: sigId, filename: name), at: 0)
        save()
    }

    func deleteSignature(_ id: UUID) {
        guard let idx = signatures.firstIndex(where: { $0.id == id }) else { return }
        let sig = signatures.remove(at: idx)
        try? fileManager.removeItem(at: signaturesURL.appendingPathComponent(sig.filename))
        save()
    }

    // MARK: - Storage & Backup

    func totalStorageBytes() -> Int64 {
        guard let enumerator = fileManager.enumerator(at: rootURL, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    func exportBackupArchive() throws -> URL {
        save()
        var entries: [ZipHelper.Entry] = []
        if let meta = try? Data(contentsOf: metadataURL) {
            entries.append(.init(path: "library.json", data: meta))
        }
        if let pageFiles = try? fileManager.contentsOfDirectory(at: pagesURL, includingPropertiesForKeys: nil) {
            for f in pageFiles {
                if let d = try? Data(contentsOf: f) {
                    entries.append(.init(path: "Pages/\(f.lastPathComponent)", data: d))
                }
            }
        }
        if let sigFiles = try? fileManager.contentsOfDirectory(at: signaturesURL, includingPropertiesForKeys: nil) {
            for f in sigFiles {
                if let d = try? Data(contentsOf: f) {
                    entries.append(.init(path: "Signatures/\(f.lastPathComponent)", data: d))
                }
            }
        }
        let finalURL = fileManager.temporaryDirectory.appendingPathComponent("PanadoraScan_Backup_\(formattedTimestamp()).zip")
        try ZipHelper.createZip(entries: entries, to: finalURL)
        return finalURL
    }

    @discardableResult
    func restoreBackupArchive(from url: URL) throws -> Int {
        let entries = try ZipHelper.extractZip(from: url)
        guard let metaEntry = entries.first(where: { $0.path == "library.json" || $0.path.hasSuffix("/library.json") }) else {
            throw NSError(domain: "PanadoraScan", code: 3003, userInfo: [NSLocalizedDescriptionKey: "File ZIP này không phải bản sao lưu PanadoraScan hợp lệ (thiếu library.json)."])
        }
        let payload = try JSONDecoder().decode(LibraryArchivePayload.self, from: metaEntry.data)
        ensureDirectories()

        for entry in entries {
            if entry.path.contains("Pages/"), let name = entry.path.components(separatedBy: "Pages/").last,
               !name.isEmpty, !name.contains("/"), !name.contains("..") {
                try? entry.data.write(to: pagesURL.appendingPathComponent(name), options: [.atomic])
            } else if entry.path.contains("Signatures/"), let name = entry.path.components(separatedBy: "Signatures/").last,
                      !name.isEmpty, !name.contains("/"), !name.contains("..") {
                try? entry.data.write(to: signaturesURL.appendingPathComponent(name), options: [.atomic])
            }
        }

        // Gộp thông minh: giữ lại tài liệu/thư mục/chữ ký hiện có nếu không trùng ID, cập nhật hoặc thêm bản từ backup
        let existingDocIds = Set(documents.map(\.id))
        var addedCount = 0
        for doc in payload.documents where !existingDocIds.contains(doc.id) {
            documents.append(doc)
            addedCount += 1
        }
        let existingFolderIds = Set(folders.map(\.id))
        for folder in payload.folders where !existingFolderIds.contains(folder.id) {
            folders.append(folder)
        }
        let existingSigIds = Set(signatures.map(\.id))
        for sig in payload.signatures where !existingSigIds.contains(sig.id) {
            signatures.append(sig)
        }
        documents.sort { $0.updatedAt > $1.updatedAt }
        save()
        return addedCount
    }

    func defaultDocumentTitle() -> String {
        "Tài liệu \(formattedTimestamp())"
    }

    private func formattedTimestamp() -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return df.string(from: Date())
    }
}
