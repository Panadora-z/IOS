import PhotosUI
import SwiftUI

struct IDPhotoView: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    @State private var sourcePhoto: UIImage?
    @State private var processedSingle: UIImage?
    @State private var processedSheet: UIImage?
    @State private var selectedBackground: IDPhotoBackground = .blue
    @State private var selectedRatio: IDPhotoSizePreset = .size3x4
    @State private var showSheetPreview = false
    @State private var isProcessing = false
    private enum ActiveSheet: Identifiable {
        case camera
        case share(URL)

        var id: String {
            switch self {
            case .camera: return "camera"
            case .share(let u): return "share_\(u.absoluteString)"
            }
        }
    }

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var activeSheet: ActiveSheet?

    var body: some View {
        NavigationStack {
            Form {
                Section("Ảnh chân dung gốc") {
                    if let display = showSheetPreview ? processedSheet : (processedSingle ?? sourcePhoto) {
                        Image(uiImage: display)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 250)
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "person.crop.rectangle.stack")
                                .font(.system(size: 42))
                                .foregroundStyle(CSTheme.teal)
                            Text("Chụp hoặc chọn ảnh chân dung để tự động tách nền & căn cỡ ảnh thẻ")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    }

                    HStack(spacing: 12) {
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button {
                                activeSheet = .camera
                            } label: {
                                Label("Chụp ngay", systemImage: "camera")
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                        }

                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            Label("Chọn ảnh", systemImage: "photo")
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }

                Section("Tùy chỉnh Ảnh Thẻ") {
                    Picker("Màu nền", selection: $selectedBackground) {
                        ForEach(IDPhotoBackground.allCases) { bg in
                            Text(bg.rawValue).tag(bg)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker("Kích thước", selection: $selectedRatio) {
                        ForEach(IDPhotoSizePreset.allCases) { r in
                            Text(r.rawValue).tag(r)
                        }
                    }

                    Toggle("Dàn 9 ảnh lên khổ in A4", isOn: $showSheetPreview)
                }

                if isProcessing {
                    Section {
                        HStack {
                            ProgressView()
                            Text("Đang tách nền AI trên máy...")
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if processedSingle != nil {
                    Section {
                        Button {
                            saveToLibrary()
                        } label: {
                            Label("Lưu vào Thư viện", systemImage: "square.and.arrow.down")
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity)
                                .font(.headline)
                        }

                        Button {
                            exportImage()
                        } label: {
                            Label("Chia sẻ / Lưu vào Ảnh", systemImage: "square.and.arrow.up")
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .navigationTitle("Chụp & Tạo Ảnh Thẻ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .onChange(of: selectedPhotoItem) { item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        sourcePhoto = img
                        await regenerate()
                    }
                    selectedPhotoItem = nil
                }
            }
            .onChange(of: selectedBackground) { _ in
                Task { await regenerate() }
            }
            .onChange(of: selectedRatio) { _ in
                Task { await regenerate() }
            }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .camera:
                    PortraitCameraPicker { img in
                        activeSheet = nil
                        if let img {
                            sourcePhoto = img
                            Task { await regenerate() }
                        }
                    }
                case .share(let shareURL):
                    ShareSheet(items: [shareURL])
                }
            }
        }
    }

    private func regenerate() async {
        guard let sourcePhoto else { return }
        isProcessing = true
        let single = await ImageProcessor.generateIDPhoto(
            from: sourcePhoto,
            background: selectedBackground,
            ratio: selectedRatio
        )
        let sheet = ImageProcessor.composeIDPhotoSheet(singlePhoto: single)
        processedSingle = single
        processedSheet = sheet
        isProcessing = false
    }

    private func saveToLibrary() {
        guard let target = showSheetPreview ? processedSheet : processedSingle else { return }
        store.createDocument(title: "Ảnh thẻ \(selectedRatio.rawValue)", tags: ["Ảnh thẻ"], images: [target], filter: .original)
        dismiss()
    }

    private func exportImage() {
        guard let target = showSheetPreview ? processedSheet : processedSingle,
              let data = target.jpegData(compressionQuality: 0.95) else { return }
        let safeName = PDFService.sanitizeFilename("AnhThe_\(selectedRatio.rawValue)")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).jpg")
        if (try? data.write(to: url, options: [.atomic])) != nil {
            activeSheet = .share(url)
        }
    }
}

private struct PortraitCameraPicker: UIViewControllerRepresentable {
    let onPicked: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPicked: onPicked) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraDevice = .front
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onPicked: (UIImage?) -> Void
        init(onPicked: @escaping (UIImage?) -> Void) { self.onPicked = onPicked }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onPicked(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onPicked(nil)
        }
    }
}
