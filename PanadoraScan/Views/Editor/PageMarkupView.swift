import PencilKit
import SwiftUI

struct PageMarkupView: View {
    enum ToolKind: String, CaseIterable, Identifiable {
        case whiteOut = "Tẩy xóa"
        case redactBlack = "Che đen"
        case highlight = "Dạ quang"
        case redPen = "Bút đỏ"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .whiteOut: return "eraser.fill"
            case .redactBlack: return "rectangle.fill"
            case .highlight: return "highlighter"
            case .redPen: return "pencil.tip"
            }
        }

        var pkTool: PKInkingTool {
            switch self {
            case .whiteOut:
                return PKInkingTool(.pen, color: .white, width: 22)
            case .redactBlack:
                return PKInkingTool(.pen, color: .black, width: 24)
            case .highlight:
                return PKInkingTool(.marker, color: UIColor.systemYellow.withAlphaComponent(0.55), width: 24)
            case .redPen:
                return PKInkingTool(.pen, color: .systemRed, width: 5)
            }
        }
    }

    let baseImage: UIImage
    let onSave: (UIImage) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var canvas = PKCanvasView()
    @State private var selectedTool: ToolKind = .whiteOut
    @State private var strokeWidthScale: CGFloat = 1.0
    @State private var imageFrameSize: CGSize = CGSize(width: 300, height: 420)

    // Đóng mộc chữ
    @State private var stampText: String = ""
    @State private var placedStampImage: UIImage?
    @State private var stampOffset: CGSize = .zero

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                GeometryReader { geo in
                    let fitted = aspectFitRect(imageSize: baseImage.size, in: geo.size)
                    ZStack {
                        Color(uiColor: .secondarySystemBackground)

                        ZStack {
                            Image(uiImage: baseImage)
                                .resizable()
                                .scaledToFit()
                                .frame(width: fitted.width, height: fitted.height)

                            MarkupPKCanvas(canvas: $canvas, tool: scaledTool())
                                .frame(width: fitted.width, height: fitted.height)

                            if let stamp = placedStampImage {
                                Image(uiImage: stamp)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: fitted.width * 0.36)
                                    .offset(stampOffset)
                                    .gesture(
                                        DragGesture()
                                            .onChanged { v in stampOffset = v.translation }
                                    )
                            }
                        }
                        .onAppear { imageFrameSize = fitted.size }
                        .onChange(of: geo.size) { newSize in
                            imageFrameSize = aspectFitRect(imageSize: baseImage.size, in: newSize).size
                        }
                    }
                }

                VStack(spacing: 10) {
                    // Chọn công cụ tô / xóa / che mờ
                    HStack(spacing: 8) {
                        ForEach(ToolKind.allCases) { kind in
                            let active = selectedTool == kind
                            Button {
                                selectedTool = kind
                            } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: kind.icon)
                                    Text(kind.rawValue)
                                        .font(.caption2)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(active ? CSTheme.teal.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                                .foregroundStyle(active ? CSTheme.tealDark : .primary)
                            }
                        }
                    }
                    .padding(.horizontal, 10)

                    // Nút đóng mộc nhanh
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Text("Đóng mộc:")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                            ForEach(["ĐÃ DUYỆT", "BẢN SAO", "KHẨN", "BẢO MẬT"], id: \.self) { label in
                                Button(label) {
                                    placedStampImage = ImageProcessor.makeStampImage(text: label, color: .systemRed)
                                    stampOffset = .zero
                                }
                                .font(.caption2.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.red.opacity(0.12), in: Capsule())
                                .foregroundStyle(.red)
                            }
                            if placedStampImage != nil {
                                Button("Bỏ mộc") { placedStampImage = nil }
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 12)
                    }

                    HStack {
                        Button("Hoàn tác") {
                            canvas.undoManager?.undo()
                        }
                        .buttonStyle(.bordered)

                        Button("Xóa hết nét") {
                            canvas.drawing = PKDrawing()
                        }
                        .buttonStyle(.bordered)

                        Spacer()

                        Slider(value: $strokeWidthScale, in: 0.5...2.2)
                            .frame(width: 110)
                    }
                    .padding(.horizontal, 14)
                }
                .padding(.vertical, 10)
                .background(.bar)
            }
            .navigationTitle("Xóa chữ & Đánh dấu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        bakeAndSave()
                    }
                    .fontWeight(.bold)
                }
            }
        }
    }

    private func scaledTool() -> PKInkingTool {
        let base = selectedTool.pkTool
        return PKInkingTool(base.inkType, color: base.color, width: base.width * strokeWidthScale)
    }

    private func bakeAndSave() {
        let norm = ImageProcessor.normalizeOrientation(baseImage)
        let targetSize = norm.size
        let displayW = max(1, imageFrameSize.width)
        let displayH = max(1, imageFrameSize.height)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let rendered = UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            norm.draw(in: CGRect(origin: .zero, size: targetSize))

            let drawingImage = canvas.drawing.image(from: CGRect(origin: .zero, size: imageFrameSize), scale: targetSize.width / displayW)
            drawingImage.draw(in: CGRect(origin: .zero, size: targetSize))

            if let stamp = placedStampImage {
                let w = targetSize.width * 0.36
                let h = w * (stamp.size.height / max(1, stamp.size.width))
                let cx = (0.5 + stampOffset.width / displayW) * targetSize.width
                let cy = (0.5 + stampOffset.height / displayH) * targetSize.height
                stamp.draw(in: CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h))
            }
        }
        onSave(rendered)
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

private struct MarkupPKCanvas: UIViewRepresentable {
    @Binding var canvas: PKCanvasView
    let tool: PKInkingTool

    func makeUIView(context: Context) -> PKCanvasView {
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = .anyInput
        canvas.tool = tool
        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        uiView.tool = tool
    }
}
