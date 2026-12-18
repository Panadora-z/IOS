import AVFoundation
import SwiftUI

struct QRScannerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var scannedCode: String?
    @State private var isTorchOn = false
    @State private var cameraError: String?
    @State private var copiedFeedback = false

    var body: some View {
        NavigationStack {
            ZStack {
                QRCameraPreview(
                    isTorchOn: isTorchOn,
                    onCodeFound: { code in
                        if scannedCode != code {
                            scannedCode = code
                        }
                    },
                    onError: { err in
                        cameraError = err
                    }
                )
                .ignoresSafeArea()

                VStack {
                    Spacer()
                    RoundedRectangle(cornerRadius: 18)
                        .stroke(Color.cyan, lineWidth: 3)
                        .frame(width: 240, height: 240)
                        .background(Color.clear)
                    Spacer()

                    if let code = scannedCode {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Kết quả quét")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(code)
                                .font(.body.monospaced())
                                .lineLimit(4)
                                .textSelection(.enabled)

                            HStack {
                                Button {
                                    UIPasteboard.general.string = code
                                    copiedFeedback = true
                                } label: {
                                    Label(copiedFeedback ? "Đã chép" : "Sao chép", systemImage: "doc.on.doc")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)

                                if let url = URL(string: code),
                                   let scheme = url.scheme?.lowercased(),
                                   scheme == "http" || scheme == "https" {
                                    Button {
                                        openURL(url)
                                    } label: {
                                        Label("Mở liên kết", systemImage: "safari")
                                            .frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                        }
                        .padding()
                        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16))
                        .padding()
                    } else if let cameraError {
                        Text(cameraError)
                            .padding()
                            .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 12))
                            .padding()
                    } else {
                        Text("Đưa mã QR hoặc mã vạch vào khung")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(.bottom, 28)
                    }
                }
            }
            .navigationTitle("Quét QR / Barcode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        isTorchOn.toggle()
                    } label: {
                        Image(systemName: isTorchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                    }
                }
            }
        }
    }
}

private struct QRCameraPreview: UIViewControllerRepresentable {
    let isTorchOn: Bool
    let onCodeFound: (String) -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCodeFound: onCodeFound)
    }

    func makeUIViewController(context: Context) -> CameraHostController {
        let vc = CameraHostController()
        vc.delegate = context.coordinator
        vc.onError = onError
        return vc
    }

    func updateUIViewController(_ uiViewController: CameraHostController, context: Context) {
        uiViewController.setTorch(enabled: isTorchOn)
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let onCodeFound: (String) -> Void

        init(onCodeFound: @escaping (String) -> Void) {
            self.onCodeFound = onCodeFound
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard let readable = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let value = readable.stringValue else { return }
            DispatchQueue.main.async {
                self.onCodeFound(value)
            }
        }
    }
}

private final class CameraHostController: UIViewController {
    weak var delegate: AVCaptureMetadataOutputObjectsDelegate?
    var onError: ((String) -> Void)?

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "panadorascan.qr.session")
    private var previewLayer: AVCaptureVideoPreviewLayer?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupCamera()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        queue.async { [weak self] in
            if self?.session.isRunning == true {
                self?.session.stopRunning()
            }
        }
    }

    private func setupCamera() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            configureSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted {
                        self.configureSession()
                    } else {
                        self.onError?("Chưa cấp quyền Camera trong Cài đặt.")
                    }
                }
            }
        default:
            onError?("Chưa cấp quyền Camera trong Cài đặt.")
        }
    }

    private func configureSession() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else {
            onError?("Không tìm thấy camera trên thiết bị này.")
            return
        }

        if session.canAddInput(input) {
            session.addInput(input)
        }

        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(delegate, queue: DispatchQueue.main)
            output.metadataObjectTypes = [.qr, .ean8, .ean13, .code128, .pdf417, .aztec, .dataMatrix]
        }

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer

        queue.async { [weak self] in
            self?.session.startRunning()
        }
    }

    func setTorch(enabled: Bool) {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
        try? device.lockForConfiguration()
        device.torchMode = enabled ? .on : .off
        device.unlockForConfiguration()
    }
}
