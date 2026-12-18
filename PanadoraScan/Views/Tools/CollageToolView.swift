import SwiftUI

struct CollageToolView: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    @State private var selectedDocId: UUID?
    @State private var layout: CollageLayoutOption = .grid2x2
    @State private var previewImage: UIImage?

    private var selectedDoc: ScanDocument? {
        store.documents.first(where: { $0.id == selectedDocId }) ?? store.documents.first
    }

    var body: some View {
        NavigationStack {
            Form {
                if let doc = selectedDoc {
                    Section("Nguồn trang") {
                        Picker("Tài liệu", selection: Binding(
                            get: { doc.id },
                            set: { selectedDocId = $0; rebuildPreview() }
                        )) {
                            ForEach(store.documents) { item in
                                Text("\(item.title) (\(item.pages.count) tr)").tag(item.id)
                            }
                        }

                        Picker("Bố cục ghép A4", selection: $layout) {
                            ForEach(CollageLayoutOption.allCases) { opt in
                                Text(opt.rawValue).tag(opt)
                            }
                        }
                    }

                    if let previewImage {
                        Section("Xem trước trang ghép A4") {
                            Image(uiImage: previewImage)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 340)
                                .frame(maxWidth: .infinity)
                        }
                    }

                    Section {
                        Button {
                            saveCollage(doc: doc)
                        } label: {
                            Label("Lưu bản ghép vào Thư viện", systemImage: "rectangle.grid.2x2.fill")
                                .frame(maxWidth: .infinity)
                                .font(.headline)
                        }
                    }
                } else {
                    Text("Thư viện chưa có tài liệu nào.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Ghép nhiều trang (Collage)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .onAppear { rebuildPreview() }
            .onChange(of: layout) { _ in rebuildPreview() }
        }
    }

    private func rebuildPreview() {
        guard let doc = selectedDoc else { return }
        let imgs = doc.pages.prefix(layout.capacity).compactMap { store.pageProcessedImage(for: $0) }
        guard !imgs.isEmpty else { previewImage = nil; return }
        previewImage = ImageProcessor.composeCollageA4(images: imgs, layout: layout)
    }

    private func saveCollage(doc: ScanDocument) {
        let allImgs = doc.pages.compactMap { store.pageProcessedImage(for: $0) }
        guard !allImgs.isEmpty else { return }
        var sheets: [UIImage] = []
        let chunkSize = layout.capacity
        var idx = 0
        while idx < allImgs.count {
            let end = min(allImgs.count, idx + chunkSize)
            let slice = Array(allImgs[idx..<end])
            sheets.append(ImageProcessor.composeCollageA4(images: slice, layout: layout))
            idx = end
        }
        store.createDocument(title: "\(doc.title) (Ghép \(layout.cols)x\(layout.rows))", images: sheets, filter: .original)
        dismiss()
    }
}
