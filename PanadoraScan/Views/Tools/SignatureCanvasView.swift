import PencilKit
import SwiftUI

struct SignatureCanvasView: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    var onUseSignature: ((UIImage) -> Void)?

    @State private var canvas = PKCanvasView()
    @State private var inkColor: UIColor = .black
    @State private var strokeWidth: CGFloat = 5.0
    @State private var emptyAlert = false

    private let palette: [(String, UIColor)] = [
        ("Đen", .black),
        ("Xanh mực", UIColor(red: 0.04, green: 0.25, blue: 0.78, alpha: 1)),
        ("Đỏ dấu", UIColor(red: 0.78, green: 0.10, blue: 0.12, alpha: 1))
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text("Ký bằng ngón tay hoặc Apple Pencil vào khung dưới")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)

                PKCanvasWrapper(canvas: $canvas, color: inkColor, width: strokeWidth)
                    .frame(height: 260)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(Color.secondary.opacity(0.3), lineWidth: 1.5)
                    )
                    .padding(.horizontal)

                HStack(spacing: 16) {
                    ForEach(palette, id: \.0) { label, color in
                        Button {
                            inkColor = color
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(Color(uiColor: color))
                                    .frame(width: 18, height: 18)
                                Text(label)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                Capsule()
                                    .fill(inkColor == color ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.1))
                            )
                        }
                        .foregroundStyle(.primary)
                    }
                }

                VStack(alignment: .leading) {
                    Text("Độ dày nét: \(Int(strokeWidth)) pt")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: $strokeWidth, in: 2...14, step: 1)
                }
                .padding(.horizontal, 24)

                HStack(spacing: 12) {
                    Button(role: .destructive) {
                        canvas.drawing = PKDrawing()
                    } label: {
                        Label("Xóa nét", systemImage: "trash")
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        saveSignature()
                    } label: {
                        Label(onUseSignature == nil ? "Lưu chữ ký" : "Lưu & Dán", systemImage: "checkmark.circle.fill")
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal)

                Spacer()
            }
            .navigationTitle("Tạo chữ ký tay")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
            }
            .alert("Chữ ký trống", isPresented: $emptyAlert) {
                Button("OK") {}
            } message: {
                Text("Hãy ký ít nhất một nét trước khi lưu.")
            }
        }
    }

    private func saveSignature() {
        let bounds = canvas.drawing.bounds
        guard !bounds.isEmpty else {
            emptyAlert = true
            return
        }
        let padded = bounds.insetBy(dx: -16, dy: -16)
        let image = canvas.drawing.image(from: padded, scale: 2.0)
        store.saveSignature(image: image)
        onUseSignature?(image)
        dismiss()
    }
}

private struct PKCanvasWrapper: UIViewRepresentable {
    @Binding var canvas: PKCanvasView
    let color: UIColor
    let width: CGFloat

    func makeUIView(context: Context) -> PKCanvasView {
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = .anyInput
        canvas.tool = PKInkingTool(.pen, color: color, width: width)
        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        uiView.tool = PKInkingTool(.pen, color: color, width: width)
    }
}
