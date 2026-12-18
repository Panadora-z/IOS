import SwiftUI

struct PerspectiveCropView: View {
    let sourceImage: UIImage
    let initialFilter: ScanFilterType
    let confirmButtonTitle: String
    let onCancel: () -> Void
    let onConfirm: (UIImage, ScanFilterType) -> Void

    @State private var quad: DocumentQuad = .full
    @State private var selectedFilter: ScanFilterType
    @State private var rotationDegrees: Int = 0
    @State private var isDetecting = true
    @State private var previewResult: UIImage?
    @State private var isPreviewingProcessed = false

    init(
        sourceImage: UIImage,
        initialFilter: ScanFilterType = .magicColor,
        confirmButtonTitle: String = "Lưu trang",
        onCancel: @escaping () -> Void,
        onConfirm: @escaping (UIImage, ScanFilterType) -> Void
    ) {
        self.sourceImage = ImageProcessor.normalizeOrientation(sourceImage)
        self.initialFilter = initialFilter
        self.confirmButtonTitle = confirmButtonTitle
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        _selectedFilter = State(initialValue: initialFilter)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ZStack {
                    Color.black.ignoresSafeArea()

                    if isPreviewingProcessed, let previewResult {
                        Image(uiImage: previewResult)
                            .resizable()
                            .scaledToFit()
                            .padding(16)
                    } else {
                        GeometryReader { geo in
                            let rect = aspectFitRect(imageSize: sourceImage.size, in: geo.size)
                            ZStack {
                                Image(uiImage: sourceImage)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: rect.width, height: rect.height)
                                    .position(x: rect.midX, y: rect.midY)

                                // Khung tứ giác & đường lưới
                                quadOverlay(in: rect)

                                // 4 đỉnh kéo tay
                                cornerHandle(point: $quad.topLeft, in: rect)
                                cornerHandle(point: $quad.topRight, in: rect)
                                cornerHandle(point: $quad.bottomRight, in: rect)
                                cornerHandle(point: $quad.bottomLeft, in: rect)
                            }
                        }
                        .padding(14)
                    }

                    if isDetecting {
                        ProgressView("Đang bắt mép giấy...")
                            .padding(12)
                            .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }
                }

                // Thanh bộ lọc nhanh
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(ScanFilterType.allCases) { f in
                            let selected = selectedFilter == f
                            Button {
                                selectedFilter = f
                                if isPreviewingProcessed {
                                    rebuildPreview()
                                }
                            } label: {
                                Label(f.title, systemImage: f.systemImage)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(selected ? CSTheme.teal : Color.white.opacity(0.14))
                                    .foregroundStyle(.white)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
                .background(CSTheme.navy)

                // Thanh tác vụ dưới (4 nút đều nhau, không chen chữ)
                HStack(spacing: 8) {
                    Button {
                        quad = DocumentQuad(
                            topLeft: CGPoint(x: 0, y: 0),
                            topRight: CGPoint(x: 1, y: 0),
                            bottomRight: CGPoint(x: 1, y: 1),
                            bottomLeft: CGPoint(x: 0, y: 1)
                        )
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.body)
                            Text("Toàn ảnh")
                                .font(.caption2)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)

                    Button {
                        Task { await autoDetectCorners() }
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "viewfinder")
                                .font(.body)
                            Text("Tự bắt mép")
                                .font(.caption2)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)

                    Button {
                        rotationDegrees = (rotationDegrees + 90) % 360
                        rebuildPreview()
                        isPreviewingProcessed = true
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "rotate.right")
                                .font(.body)
                            Text("Xoay")
                                .font(.caption2)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)

                    Button {
                        if !isPreviewingProcessed {
                            rebuildPreview()
                        }
                        isPreviewingProcessed.toggle()
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: isPreviewingProcessed ? "crop" : "eye")
                                .font(.body)
                            Text(isPreviewingProcessed ? "Sửa góc" : "Xem trước")
                                .font(.caption2)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.black)
            }
            .navigationTitle("Căn chỉnh 4 góc")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(Color.black, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { onCancel() }
                        .foregroundStyle(.white)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(confirmButtonTitle) {
                        let cropped = ImageProcessor.perspectiveCrop(sourceImage, quad: quad)
                        let croppedRotatedBase = ImageProcessor.process(cropped, filter: .original, rotationDegrees: rotationDegrees)
                        onConfirm(croppedRotatedBase, selectedFilter)
                    }
                    .fontWeight(.bold)
                    .foregroundStyle(CSTheme.teal)
                }
            }
            .task {
                await autoDetectCorners()
            }
        }
    }

    private func autoDetectCorners() async {
        isDetecting = true
        if let detected = await ImageProcessor.detectDocumentQuad(in: sourceImage) {
            quad = detected
        } else {
            quad = .full
        }
        isDetecting = false
    }

    private func rebuildPreview() {
        let cropped = ImageProcessor.perspectiveCrop(sourceImage, quad: quad)
        previewResult = ImageProcessor.process(cropped, filter: selectedFilter, rotationDegrees: rotationDegrees)
    }

    private func quadOverlay(in rect: CGRect) -> some View {
        let pts = [
            screenPoint(quad.topLeft, in: rect),
            screenPoint(quad.topRight, in: rect),
            screenPoint(quad.bottomRight, in: rect),
            screenPoint(quad.bottomLeft, in: rect)
        ]
        return Path { path in
            path.move(to: pts[0])
            path.addLine(to: pts[1])
            path.addLine(to: pts[2])
            path.addLine(to: pts[3])
            path.closeSubpath()
        }
        .stroke(CSTheme.teal, lineWidth: 2.5)
        .background(
            Path { path in
                path.move(to: pts[0])
                path.addLine(to: pts[1])
                path.addLine(to: pts[2])
                path.addLine(to: pts[3])
                path.closeSubpath()
            }
            .fill(CSTheme.teal.opacity(0.14))
        )
    }

    private func cornerHandle(point: Binding<CGPoint>, in rect: CGRect) -> some View {
        let pos = screenPoint(point.wrappedValue, in: rect)
        return Circle()
            .fill(CSTheme.teal)
            .frame(width: 26, height: 26)
            .overlay(Circle().stroke(Color.white, lineWidth: 3))
            .shadow(radius: 4)
            .position(pos)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        let nx = min(1, max(0, (value.location.x - rect.minX) / max(1, rect.width)))
                        let ny = min(1, max(0, (value.location.y - rect.minY) / max(1, rect.height)))
                        point.wrappedValue = CGPoint(x: nx, y: ny)
                    }
            )
    }

    private func screenPoint(_ norm: CGPoint, in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + norm.x * rect.width, y: rect.minY + norm.y * rect.height)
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
