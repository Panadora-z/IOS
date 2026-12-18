import PhotosUI
import SwiftUI
import Vision

struct PhotoCounterView: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    @State private var baseImage: UIImage?
    @State private var pins: [CGPoint] = [] // Normalized [0...1]
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var isAutoDetecting = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let img = baseImage {
                    GeometryReader { geo in
                        let rect = aspectFitRect(imageSize: img.size, in: geo.size)
                        ZStack {
                            Color.black

                            ZStack {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: rect.width, height: rect.height)
                                    .contentShape(Rectangle())
                                    .gesture(
                                        SpatialTapGesture()
                                            .onEnded { value in
                                                let nx = value.location.x / max(1, rect.width)
                                                let ny = value.location.y / max(1, rect.height)
                                                if (0...1).contains(nx) && (0...1).contains(ny) {
                                                    pins.append(CGPoint(x: nx, y: ny))
                                                }
                                            }
                                    )

                                ForEach(Array(pins.enumerated()), id: \.offset) { idx, norm in
                                    Text("\(idx + 1)")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.white)
                                        .frame(width: 24, height: 24)
                                        .background(CSTheme.teal, in: Circle())
                                        .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                                        .position(
                                            x: norm.x * rect.width,
                                            y: norm.y * rect.height
                                        )
                                }
                            }
                            .frame(width: rect.width, height: rect.height)
                        }
                    }

                    HStack(spacing: 10) {
                        Text("Tổng: \(pins.count)")
                            .font(.subheadline.bold())
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(CSTheme.tealDark)

                        Spacer(minLength: 4)

                        Button {
                            autoCountContours()
                        } label: {
                            if isAutoDetecting {
                                ProgressView()
                            } else {
                                Label("Tự đếm", systemImage: "wand.and.stars")
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(isAutoDetecting)

                        Button {
                            if !pins.isEmpty { pins.removeLast() }
                        } label: {
                            Text("Lùi 1")
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            saveAnnotatedCount()
                        } label: {
                            Text("Lưu ảnh")
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding()
                    .background(.bar)
                } else {
                    VStack(spacing: 16) {
                        Image(systemName: "number.circle.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(CSTheme.teal)
                        Text("Đếm vật thể trên ảnh")
                            .font(.title3.bold())
                        Text("Chọn ảnh hàng hóa/ống/hộp rồi chạm để đánh số hoặc bấm Tự đếm.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 30)

                        PhotosPicker(selection: $selectedPhoto, matching: .images) {
                            Label("Chọn ảnh cần đếm", systemImage: "photo")
                                .padding(.horizontal, 20)
                                .padding(.vertical, 12)
                                .background(CSTheme.teal, in: Capsule())
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle("Đếm vật thể (\(pins.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        Image(systemName: "photo.badge.plus")
                    }
                }
            }
            .onChange(of: selectedPhoto) { item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        baseImage = ImageProcessor.normalizeOrientation(img)
                        pins = []
                    }
                    selectedPhoto = nil
                }
            }
        }
    }

    private func autoCountContours() {
        guard let img = baseImage, let cg = img.cgImage else { return }
        isAutoDetecting = true
        Task.detached(priority: .userInitiated) {
            let req = VNDetectContoursRequest()
            req.contrastAdjustment = 1.6
            req.detectsDarkOnLight = true
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            var centers: [CGPoint] = []
            try? handler.perform([req])
            if let obs = req.results?.first {
                for i in 0..<obs.topLevelContourCount {
                    if let contour = try? obs.contour(at: i) {
                        let box = contour.normalizedPath.boundingBox
                        if box.width > 0.025 && box.height > 0.025 && box.width < 0.7 && box.height < 0.7 {
                            centers.append(CGPoint(x: box.midX, y: 1.0 - box.midY))
                        }
                    }
                }
            }
            await MainActor.run {
                pins = centers
                isAutoDetecting = false
            }
        }
    }

    private func saveAnnotatedCount() {
        guard let img = baseImage else { return }
        let size = img.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let rendered = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            img.draw(in: CGRect(origin: .zero, size: size))
            let radius = max(18, size.width * 0.02)
            let font = UIFont.boldSystemFont(ofSize: radius * 1.1)
            for (idx, p) in pins.enumerated() {
                let cx = p.x * size.width
                let cy = p.y * size.height
                let circleRect = CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)
                UIColor(red: 0.098, green: 0.737, blue: 0.612, alpha: 1).setFill()
                UIBezierPath(ovalIn: circleRect).fill()
                UIColor.white.setStroke()
                let border = UIBezierPath(ovalIn: circleRect)
                border.lineWidth = 3
                border.stroke()

                let str = "\(idx + 1)" as NSString
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.white]
                let ts = str.size(withAttributes: attrs)
                str.draw(at: CGPoint(x: cx - ts.width / 2, y: cy - ts.height / 2), withAttributes: attrs)
            }
        }
        store.createDocument(title: "Đếm vật thể (\(pins.count))", tags: ["Đếm"], images: [rendered], filter: .original)
        dismiss()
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
