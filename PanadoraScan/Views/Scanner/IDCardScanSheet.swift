import PhotosUI
import SwiftUI
import VisionKit

struct IDCardScanSheet: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    enum TargetSide {
        case front, back
    }

    @State private var cardTitle: String = "CCCD / Giấy tờ tùy thân"
    @State private var frontImage: UIImage?
    @State private var backImage: UIImage?
    @State private var activeCameraSide: TargetSide = .front
    @State private var showCameraScanner = false
    @State private var frontPhotoItem: PhotosPickerItem?
    @State private var backPhotoItem: PhotosPickerItem?
    @State private var alertMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Tên tài liệu") {
                    TextField("Ví dụ: CCCD, Bằng lái xe...", text: $cardTitle)
                }

                Section("Mặt trước") {
                    sideCardView(image: frontImage, side: .front, placeholder: "Chưa quét mặt trước", photoBinding: $frontPhotoItem)
                }

                Section("Mặt sau") {
                    sideCardView(image: backImage, side: .back, placeholder: "Chưa quét mặt sau", photoBinding: $backPhotoItem)
                }

                Section {
                    Button {
                        generateCompositeDocument()
                    } label: {
                        Label("Ghép 2 mặt lên khổ A4 & Lưu", systemImage: "rectangle.portrait.on.rectangle.portrait")
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                            .font(.headline)
                    }
                    .disabled(frontImage == nil || backImage == nil)
                }
            }
            .navigationTitle("Quét Thẻ / CCCD")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .sheet(isPresented: $showCameraScanner) {
                DocumentScannerView(
                    onScanComplete: { images in
                        showCameraScanner = false
                        if let first = images.first {
                            if activeCameraSide == .front { frontImage = first } else { backImage = first }
                        }
                    },
                    onCancel: { showCameraScanner = false },
                    onFailure: { err in
                        showCameraScanner = false
                        alertMessage = err.localizedDescription
                    }
                )
            }
            .onChange(of: frontPhotoItem) { newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        frontImage = img
                    }
                    frontPhotoItem = nil
                }
            }
            .onChange(of: backPhotoItem) { newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        backImage = img
                    }
                    backPhotoItem = nil
                }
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
    }

    @ViewBuilder
    private func sideCardView(
        image: UIImage?,
        side: TargetSide,
        placeholder: String,
        photoBinding: Binding<PhotosPickerItem?>
    ) -> some View {
        VStack(spacing: 12) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.secondary.opacity(0.12))
                    .frame(height: 110)
                    .overlay {
                        VStack(spacing: 6) {
                            Image(systemName: "creditcard")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                            Text(placeholder)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
            }

            HStack(spacing: 12) {
                Button {
                    if VNDocumentCameraViewController.isSupported {
                        activeCameraSide = side
                        showCameraScanner = true
                    } else {
                        alertMessage = "Thiết bị này không hỗ trợ camera quét tài liệu trực tiếp."
                    }
                } label: {
                    Label("Chụp quét", systemImage: "camera")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                PhotosPicker(selection: photoBinding, matching: .images) {
                    Label("Từ ảnh", systemImage: "photo")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 6)
    }

    private func generateCompositeDocument() {
        guard let front = frontImage, let back = backImage else { return }
        let a4Image = ImageProcessor.composeIDCardA4(front: front, back: back)
        store.createDocument(title: cardTitle, tags: ["Giấy tờ"], images: [a4Image], filter: .original)
        dismiss()
    }
}
