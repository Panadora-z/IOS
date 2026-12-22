import PencilKit
import SwiftUI

struct PageMarkupView: View {
    enum ToolKind: String, CaseIterable, Identifiable {
        case mosaic = "Che Mosaic"
        case highlight = "Dạ quang"
        case redPen = "Bút ghi chú"
        case whiteOut = "Tẩy trắng"
        case redactBlack = "Che đen"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .mosaic: return "checkerboard.rectangle"
            case .highlight: return "highlighter"
            case .redPen: return "pencil.tip"
            case .whiteOut: return "eraser.fill"
            case .redactBlack: return "rectangle.fill"
            }
        }

        var pkTool: PKInkingTool {
            switch self {
            case .mosaic:
                return PKInkingTool(.pen, color: .clear, width: 1)
            case .highlight:
                return PKInkingTool(.marker, color: UIColor.systemYellow.withAlphaComponent(0.55), width: 22)
            case .redPen:
                return PKInkingTool(.pen, color: .systemRed, width: 5)
            case .whiteOut:
                return PKInkingTool(.pen, color: .white, width: 22)
            case .redactBlack:
                return PKInkingTool(.pen, color: .black, width: 24)
            }
        }
    }

    struct TextOverlay: Identifiable {
        let id = UUID()
        var text: String
        var savedOffset: CGSize = .zero
        var activeDrag: CGSize = .zero

        var totalOffset: CGSize {
            CGSize(width: savedOffset.width + activeDrag.width, height: savedOffset.height + activeDrag.height)
        }
    }

    @State private var workingImage: UIImage
    let onSave: (UIImage) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var canvas = PKCanvasView()
    @State private var selectedTool: ToolKind = .mosaic
    @State private var strokeWidthScale: CGFloat = 1.0
    @State private var imageFrameSize: CGSize = CGSize(width: 300, height: 420)

    // Che Mosaic vùng chữ nhật (normalized [0...1])
    @State private var mosaicRects: [CGRect] = []
    @State private var activeMosaicDrag: CGRect?

    // Văn bản & Con dấu
    @State private var placedTexts: [TextOverlay] = []
    @State private var showAddTextAlert = false
    @State private var newTextInput = ""

    @State private var placedStampImage: UIImage?
    @State private var stampSavedOffset: CGSize = .zero
    @State private var stampActiveDrag: CGSize = .zero
    @State private var isRemovingInk = false
    @State private var isDetectingPII = false
    @State private var markupAlert: String?

    private var totalStampOffset: CGSize {
        CGSize(width: stampSavedOffset.width + stampActiveDrag.width, height: stampSavedOffset.height + stampActiveDrag.height)
    }

    init(baseImage: UIImage, onSave: @escaping (UIImage) -> Void) {
        _workingImage = State(initialValue: ImageProcessor.normalizeOrientation(baseImage))
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                GeometryReader { geo in
                    let fitted = aspectFitRect(imageSize: workingImage.size, in: geo.size)
                    ZStack {
                        Color(uiColor: .secondarySystemBackground)

                        ZStack {
                            Image(uiImage: workingImage)
                                .resizable()
                                .scaledToFit()
                                .frame(width: fitted.width, height: fitted.height)

                            MarkupPKCanvas(canvas: $canvas, tool: scaledTool())
                                .frame(width: fitted.width, height: fitted.height)
                                .allowsHitTesting(selectedTool != .mosaic)

                            // Khung che Mosaic
                            ForEach(Array(mosaicRects.enumerated()), id: \.offset) { _, norm in
                                Rectangle()
                                    .fill(Color.gray.opacity(0.45))
                                    .overlay(
                                        Rectangle().strokeBorder(CSTheme.teal, style: StrokeStyle(lineWidth: 1.5, dash: [4]))
                                    )
                                    .frame(width: norm.width * fitted.width, height: norm.height * fitted.height)
                                    .position(
                                        x: (norm.minX + norm.width / 2) * fitted.width,
                                        y: (norm.minY + norm.height / 2) * fitted.height
                                    )
                            }

                            if let dragRect = activeMosaicDrag {
                                Rectangle()
                                    .fill(CSTheme.teal.opacity(0.28))
                                    .overlay(Rectangle().stroke(CSTheme.teal, lineWidth: 2))
                                    .frame(width: dragRect.width * fitted.width, height: dragRect.height * fitted.height)
                                    .position(
                                        x: (dragRect.minX + dragRect.width / 2) * fitted.width,
                                        y: (dragRect.minY + dragRect.height / 2) * fitted.height
                                    )
                            }

                            if selectedTool == .mosaic {
                                Color.clear
                                    .contentShape(Rectangle())
                                    .frame(width: fitted.width, height: fitted.height)
                                    .gesture(
                                        DragGesture(minimumDistance: 6)
                                            .onChanged { value in
                                                let w = max(1, fitted.width)
                                                let h = max(1, fitted.height)
                                                let x1 = min(1, max(0, value.startLocation.x / w))
                                                let y1 = min(1, max(0, value.startLocation.y / h))
                                                let x2 = min(1, max(0, value.location.x / w))
                                                let y2 = min(1, max(0, value.location.y / h))
                                                activeMosaicDrag = CGRect(
                                                    x: min(x1, x2),
                                                    y: min(y1, y2),
                                                    width: abs(x2 - x1),
                                                    height: abs(y2 - y1)
                                                )
                                            }
                                            .onEnded { _ in
                                                if let rect = activeMosaicDrag, rect.width > 0.015, rect.height > 0.015 {
                                                    mosaicRects.append(rect)
                                                }
                                                activeMosaicDrag = nil
                                            }
                                    )
                            }

                            ForEach($placedTexts) { $item in
                                Text(item.text)
                                    .font(.headline)
                                    .foregroundStyle(.red)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 6))
                                    .offset(item.totalOffset)
                                    .gesture(
                                        DragGesture()
                                            .onChanged { v in
                                                item.activeDrag = v.translation
                                            }
                                            .onEnded { v in
                                                item.savedOffset.width += v.translation.width
                                                item.savedOffset.height += v.translation.height
                                                item.activeDrag = .zero
                                            }
                                    )
                            }

                            if let stamp = placedStampImage {
                                Image(uiImage: stamp)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: fitted.width * 0.36)
                                    .offset(totalStampOffset)
                                    .gesture(
                                        DragGesture()
                                            .onChanged { v in
                                                stampActiveDrag = v.translation
                                            }
                                            .onEnded { v in
                                                stampSavedOffset.width += v.translation.width
                                                stampSavedOffset.height += v.translation.height
                                                stampActiveDrag = .zero
                                            }
                                    )
                            }
                        }
                        .onAppear { imageFrameSize = fitted.size }
                        .onChange(of: geo.size) { newSize in
                            imageFrameSize = aspectFitRect(imageSize: workingImage.size, in: newSize).size
                        }

                        if isRemovingInk || isDetectingPII {
                            ProgressView(isRemovingInk ? "Đang xóa mực viết tay..." : "Đang tìm số CCCD/SĐT/Email...")
                                .padding(14)
                                .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }

                VStack(spacing: 10) {
                    ScrollView(.horizontal, showsIndicators: false) {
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
                                    .frame(minWidth: 64)
                                    .padding(.vertical, 7)
                                    .background(active ? CSTheme.teal.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                                    .foregroundStyle(active ? CSTheme.tealDark : .primary)
                                }
                            }

                            Button {
                                showAddTextAlert = true
                            } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: "textformat")
                                    Text("Chèn chữ")
                                        .font(.caption2)
                                        .lineLimit(1)
                                }
                                .frame(minWidth: 64)
                                .padding(.vertical, 7)
                            }

                            Button {
                                runRemoveHandwriting()
                            } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: "wand.and.rays")
                                    Text("Xóa chữ tay")
                                        .font(.caption2)
                                        .lineLimit(1)
                                }
                                .frame(minWidth: 68)
                                .padding(.vertical, 7)
                            }

                            Button {
                                runAutoMosaicPII()
                            } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: "eye.slash")
                                    Text("Tự che PII")
                                        .font(.caption2)
                                        .lineLimit(1)
                                }
                                .frame(minWidth: 68)
                                .padding(.vertical, 7)
                            }
                            .disabled(isDetectingPII)
                        }
                        .padding(.horizontal, 10)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Text("Đóng mộc:")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                            ForEach(["ĐÃ DUYỆT", "BẢN SAO", "KHẨN", "BẢO MẬT"], id: \.self) { label in
                                Button(label) {
                                    placedStampImage = ImageProcessor.makeStampImage(text: label, color: .systemRed)
                                    stampSavedOffset = .zero
                                    stampActiveDrag = .zero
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

                    HStack(spacing: 10) {
                        Button("Hoàn tác") {
                            if selectedTool == .mosaic, !mosaicRects.isEmpty {
                                mosaicRects.removeLast()
                            } else {
                                canvas.undoManager?.undo()
                            }
                        }
                        .buttonStyle(.bordered)
                        .lineLimit(1)

                        Button("Xóa hết") {
                            canvas.drawing = PKDrawing()
                            mosaicRects.removeAll()
                            placedTexts.removeAll()
                            placedStampImage = nil
                        }
                        .buttonStyle(.bordered)
                        .lineLimit(1)

                        Spacer()

                        Slider(value: $strokeWidthScale, in: 0.5...2.2)
                            .frame(width: 100)
                    }
                    .padding(.horizontal, 14)
                }
                .padding(.vertical, 10)
                .background(.bar)
            }
            .navigationTitle("Sửa, Che Mosaic & Mộc")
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
            .alert("Chèn văn bản lên trang", isPresented: $showAddTextAlert) {
                TextField("Nhập nội dung chữ...", text: $newTextInput)
                Button("Thêm") {
                    let clean = newTextInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty {
                        placedTexts.append(TextOverlay(text: clean))
                    }
                    newTextInput = ""
                }
                Button("Hủy", role: .cancel) { newTextInput = "" }
            }
            .alert("Thông báo", isPresented: Binding(
                get: { markupAlert != nil },
                set: { if !$0 { markupAlert = nil } }
            )) {
                Button("OK") { markupAlert = nil }
            } message: {
                Text(markupAlert ?? "")
            }
        }
    }

    private func scaledTool() -> PKInkingTool {
        let base = selectedTool.pkTool
        return PKInkingTool(base.inkType, color: base.color, width: base.width * strokeWidthScale)
    }

    private func runRemoveHandwriting() {
        isRemovingInk = true
        let current = workingImage
        Task.detached(priority: .userInitiated) {
            let cleaned = ImageProcessor.removeColoredHandwriting(current)
            await MainActor.run {
                workingImage = cleaned
                isRemovingInk = false
            }
        }
    }

    private func runAutoMosaicPII() {
        isDetectingPII = true
        let current = workingImage
        Task {
            let found = await OCRService.detectSensitiveRects(in: current)
            isDetectingPII = false
            if found.isEmpty {
                markupAlert = "Không phát hiện số CCCD, SĐT, Email hay số thẻ nào trên trang."
            } else {
                selectedTool = .mosaic
                mosaicRects.append(contentsOf: found)
                markupAlert = "Đã tự khoanh \(found.count) vùng thông tin nhạy cảm bằng Mosaic."
            }
        }
    }

    private func bakeAndSave() {
        var base = workingImage
        if !mosaicRects.isEmpty {
            base = ImageProcessor.applyMosaic(base, normalizedRects: mosaicRects)
        }

        let targetSize = base.size
        let displayW = max(1, imageFrameSize.width)
        let displayH = max(1, imageFrameSize.height)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let rendered = UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            base.draw(in: CGRect(origin: .zero, size: targetSize))

            let drawingImage = canvas.drawing.image(from: CGRect(origin: .zero, size: imageFrameSize), scale: targetSize.width / displayW)
            drawingImage.draw(in: CGRect(origin: .zero, size: targetSize))

            let textScale = targetSize.width / displayW
            for item in placedTexts {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.boldSystemFont(ofSize: 17 * textScale),
                    .foregroundColor: UIColor.systemRed
                ]
                let ns = item.text as NSString
                let sz = ns.size(withAttributes: attrs)
                let off = item.totalOffset
                let cx = (0.5 + off.width / displayW) * targetSize.width
                let cy = (0.5 + off.height / displayH) * targetSize.height
                ns.draw(at: CGPoint(x: cx - sz.width / 2, y: cy - sz.height / 2), withAttributes: attrs)
            }

            if let stamp = placedStampImage {
                let w = targetSize.width * 0.36
                let h = w * (stamp.size.height / max(1, stamp.size.width))
                let off = totalStampOffset
                let cx = (0.5 + off.width / displayW) * targetSize.width
                let cy = (0.5 + off.height / displayH) * targetSize.height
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
