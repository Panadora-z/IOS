import AVFoundation
import PhotosUI
import SwiftUI
import Vision
import VisionKit

struct CamScannerCameraView: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    @State private var currentMode: CameraCaptureMode
    @State private var isBatchMode: Bool = false
    @State private var showGrid: Bool = true
    @State private var flashMode: AVCaptureDevice.FlashMode = .auto
    @State private var detectedQuad: DocumentQuad?
    @State private var batchImages: [UIImage] = []
    @State private var pendingCropImage: UIImage?
    @State private var triggerCaptureToken: Int = 0
    @State private var cameraError: String?

    @State private var watermarkNote: String = ""
    @State private var showAppleAutoScanner = false
    @State private var selectedPhotos: [PhotosPickerItem] = []

    // OCR quick output
    @State private var ocrSheetText: String?
    @State private var isRunningOCR = false

    private let cameraModes: [CameraCaptureMode] = [
        .document, .book, .ocr, .whiteboard, .watermark
    ]

    init(initialMode: CameraCaptureMode = .document) {
        _currentMode = State(initialValue: initialMode)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                topBar

                Spacer(minLength: 0)

                ZStack {
                    ScannerCameraPreview(
                        flashMode: flashMode,
                        captureToken: triggerCaptureToken,
                        onQuadDetected: { quad in
                            detectedQuad = quad
                        },
                        onPhotoCaptured: { image in
                            handleCapturedPhoto(image)
                        },
                        onError: { err in
                            cameraError = err
                        }
                    )

                    if showGrid {
                        gridLinesOverlay
                    }

                    if let quad = detectedQuad, currentMode != .watermark {
                        liveQuadShape(quad: quad)
                    }

                    if currentMode == .book {
                        // Đường chia giữa sách đôi
                        Rectangle()
                            .fill(Color.yellow.opacity(0.85))
                            .frame(width: 2)
                            .padding(.vertical, 24)
                    }

                    if let cameraError {
                        VStack(spacing: 12) {
                            Text(cameraError)
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                            PhotosPicker(selection: $selectedPhotos, maxSelectionCount: 20, matching: .images) {
                                Label("Chọn ảnh từ Thư viện", systemImage: "photo")
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                    .background(CSTheme.teal, in: Capsule())
                                    .foregroundStyle(.white)
                            }
                        }
                        .padding()
                        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 16))
                    }

                    if isRunningOCR {
                        ProgressView("Đang trích chữ OCR...")
                            .padding(16)
                            .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .clipped()

                Spacer(minLength: 0)

                if currentMode == .watermark {
                    TextField("Ghi chú đóng dấu góc ảnh (tùy chọn)...", text: $watermarkNote)
                        .font(.subheadline)
                        .padding(10)
                        .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                }

                modeCarousel
                shutterDock
            }
        }
        .sheet(isPresented: .init(
            get: { pendingCropImage != nil },
            set: { if !$0 { pendingCropImage = nil } }
        )) {
            if let img = pendingCropImage {
                PerspectiveCropView(
                    sourceImage: img,
                    initialFilter: defaultFilterForMode(currentMode),
                    confirmButtonTitle: currentMode == .ocr ? "Trích OCR" : "Lưu tài liệu",
                    onCancel: { pendingCropImage = nil },
                    onConfirm: { cropped, usedFilter in
                        pendingCropImage = nil
                        finalizeSinglePage(cropped, filter: usedFilter)
                    }
                )
            }
        }
        .sheet(isPresented: $showAppleAutoScanner) {
            DocumentScannerView(
                onScanComplete: { images in
                    showAppleAutoScanner = false
                    if !images.isEmpty {
                        store.createDocument(images: images, filter: defaultFilterForMode(currentMode))
                        dismiss()
                    }
                },
                onCancel: { showAppleAutoScanner = false },
                onFailure: { err in
                    showAppleAutoScanner = false
                    cameraError = err.localizedDescription
                }
            )
        }
        .sheet(isPresented: .init(
            get: { ocrSheetText != nil },
            set: { if !$0 { ocrSheetText = nil } }
        )) {
            if let text = ocrSheetText {
                NavigationStack {
                    ScrollView {
                        Text(text.isEmpty ? "Không nhận diện được chữ." : text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                            .textSelection(.enabled)
                    }
                    .navigationTitle("Kết quả OCR nhanh")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Đóng") { ocrSheetText = nil }
                        }
                        ToolbarItem(placement: .primaryAction) {
                            Button("Sao chép") {
                                UIPasteboard.general.string = text
                            }
                        }
                    }
                }
            }
        }
        .onChange(of: selectedPhotos) { items in
            guard !items.isEmpty else { return }
            Task {
                var imgs: [UIImage] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        imgs.append(img)
                    }
                }
                selectedPhotos = []
                if imgs.count == 1 {
                    pendingCropImage = imgs[0]
                } else if !imgs.isEmpty {
                    store.createDocument(images: imgs, filter: defaultFilterForMode(currentMode))
                    dismiss()
                }
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 16) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
            }

            Spacer()

            Button {
                cycleFlash()
            } label: {
                Image(systemName: flashIcon)
                    .font(.title3)
                    .foregroundStyle(flashMode == .on ? .yellow : .white)
            }

            Button {
                showGrid.toggle()
            } label: {
                Image(systemName: "grid")
                    .font(.title3)
                    .foregroundStyle(showGrid ? CSTheme.teal : .white)
            }

            if VNDocumentCameraViewController.isSupported {
                Button {
                    showAppleAutoScanner = true
                } label: {
                    Label("Auto Scan", systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(CSTheme.teal.opacity(0.25), in: Capsule())
                        .foregroundStyle(CSTheme.teal)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color.black)
    }

    private var modeCarousel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                ForEach(cameraModes) { mode in
                    let active = currentMode == mode
                    Button {
                        currentMode = mode
                    } label: {
                        VStack(spacing: 4) {
                            Text(mode.rawValue)
                                .font(.subheadline.weight(active ? .bold : .regular))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(active ? CSTheme.teal : .white.opacity(0.75))
                            Circle()
                                .fill(active ? CSTheme.teal : .clear)
                                .frame(width: 5, height: 5)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .background(Color.black)
    }

    private var shutterDock: some View {
        HStack {
            // Trái: chọn ảnh hoặc preview batch
            if batchImages.isEmpty {
                PhotosPicker(selection: $selectedPhotos, maxSelectionCount: 20, matching: .images) {
                    VStack(spacing: 4) {
                        Image(systemName: "photo.on.rectangle")
                            .font(.title2)
                        Text("Thư viện")
                            .font(.caption2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(.white)
                }
                .frame(width: 76)
            } else {
                ZStack(alignment: .topTrailing) {
                    Image(uiImage: batchImages.last!)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 48, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    Text("\(batchImages.count)")
                        .font(.caption2.bold())
                        .padding(5)
                        .background(CSTheme.teal, in: Circle())
                        .foregroundStyle(.white)
                        .offset(x: 6, y: -6)
                }
                .frame(width: 76)
            }

            Spacer()

            // Giữa: Nút chụp đặc trưng CamScanner
            Button {
                triggerCaptureToken += 1
            } label: {
                ZStack {
                    Circle()
                        .stroke(Color.white, lineWidth: 4)
                        .frame(width: 72, height: 72)
                    Circle()
                        .fill(CSTheme.teal)
                        .frame(width: 58, height: 58)
                }
            }

            Spacer()

            // Phải: Chế độ hàng loạt / Nút Xong
            if !batchImages.isEmpty {
                Button {
                    saveBatchImages()
                } label: {
                    Text("Xong (\(batchImages.count))")
                        .font(.subheadline.bold())
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(CSTheme.teal, in: Capsule())
                        .foregroundStyle(.white)
                }
                .frame(minWidth: 76)
            } else {
                Button {
                    isBatchMode.toggle()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: isBatchMode ? "square.stack.3d.up.fill" : "square")
                            .font(.title2)
                        Text(isBatchMode ? "Nhiều tờ" : "1 tờ")
                            .font(.caption2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(isBatchMode ? CSTheme.teal : .white)
                }
                .frame(width: 76)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background(Color.black)
    }

    private var gridLinesOverlay: some View {
        GeometryReader { geo in
            Path { p in
                let w = geo.size.width
                let h = geo.size.height
                p.move(to: CGPoint(x: w / 3, y: 0)); p.addLine(to: CGPoint(x: w / 3, y: h))
                p.move(to: CGPoint(x: 2 * w / 3, y: 0)); p.addLine(to: CGPoint(x: 2 * w / 3, y: h))
                p.move(to: CGPoint(x: 0, y: h / 3)); p.addLine(to: CGPoint(x: w, y: h / 3))
                p.move(to: CGPoint(x: 0, y: 2 * h / 3)); p.addLine(to: CGPoint(x: w, y: 2 * h / 3))
            }
            .stroke(Color.white.opacity(0.22), lineWidth: 0.7)
        }
        .allowsHitTesting(false)
    }

    private func liveQuadShape(quad: DocumentQuad) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            Path { p in
                p.move(to: CGPoint(x: quad.topLeft.x * w, y: quad.topLeft.y * h))
                p.addLine(to: CGPoint(x: quad.topRight.x * w, y: quad.topRight.y * h))
                p.addLine(to: CGPoint(x: quad.bottomRight.x * w, y: quad.bottomRight.y * h))
                p.addLine(to: CGPoint(x: quad.bottomLeft.x * w, y: quad.bottomLeft.y * h))
                p.closeSubpath()
            }
            .stroke(CSTheme.teal, lineWidth: 2.5)
            .background(
                Path { p in
                    p.move(to: CGPoint(x: quad.topLeft.x * w, y: quad.topLeft.y * h))
                    p.addLine(to: CGPoint(x: quad.topRight.x * w, y: quad.topRight.y * h))
                    p.addLine(to: CGPoint(x: quad.bottomRight.x * w, y: quad.bottomRight.y * h))
                    p.addLine(to: CGPoint(x: quad.bottomLeft.x * w, y: quad.bottomLeft.y * h))
                    p.closeSubpath()
                }
                .fill(CSTheme.teal.opacity(0.15))
            )
        }
        .allowsHitTesting(false)
    }

    private var flashIcon: String {
        switch flashMode {
        case .auto: return "bolt.badge.a.fill"
        case .on: return "bolt.fill"
        case .off: return "bolt.slash.fill"
        @unknown default: return "bolt.slash.fill"
        }
    }

    private func cycleFlash() {
        switch flashMode {
        case .auto: flashMode = .on
        case .on: flashMode = .off
        default: flashMode = .auto
        }
    }

    private func defaultFilterForMode(_ mode: CameraCaptureMode) -> ScanFilterType {
        switch mode {
        case .whiteboard: return .whiteboard
        case .watermark: return .original
        default: return store.settings.defaultFilter
        }
    }

    private func handleCapturedPhoto(_ image: UIImage) {
        if currentMode == .watermark {
            let stamped = ImageProcessor.burnTimestampWatermark(image, note: watermarkNote)
            store.createDocument(title: "Ảnh đóng dấu giờ", tags: ["Watermark"], images: [stamped], filter: .original)
            dismiss()
            return
        }

        if isBatchMode {
            batchImages.append(image)
        } else {
            pendingCropImage = image
        }
    }

    private func finalizeSinglePage(_ image: UIImage, filter: ScanFilterType) {
        if currentMode == .ocr {
            isRunningOCR = true
            let lang = store.settings.defaultOCRLanguage
            Task {
                let text = await OCRService.recognizeText(in: image, language: lang)
                isRunningOCR = false
                ocrSheetText = text
            }
            return
        }

        if currentMode == .book {
            let halves = ImageProcessor.splitBookSpread(image)
            store.createDocument(title: "Sách quét 2 trang", tags: ["Sách"], images: halves, filter: .original)
            dismiss()
            return
        }

        store.createDocument(images: [image], filter: .original)
        dismiss()
    }

    private func saveBatchImages() {
        let filter = defaultFilterForMode(currentMode)
        Task {
            var processed: [UIImage] = []
            for raw in batchImages {
                let working: UIImage
                if let detected = await ImageProcessor.detectDocumentQuad(in: raw) {
                    working = ImageProcessor.perspectiveCrop(raw, quad: detected)
                } else {
                    working = raw
                }
                if currentMode == .book {
                    processed.append(contentsOf: ImageProcessor.splitBookSpread(working))
                } else {
                    processed.append(working)
                }
            }
            store.createDocument(images: processed, filter: filter)
            dismiss()
        }
    }
}

private struct ScannerCameraPreview: UIViewControllerRepresentable {
    let flashMode: AVCaptureDevice.FlashMode
    let captureToken: Int
    let onQuadDetected: (DocumentQuad?) -> Void
    let onPhotoCaptured: (UIImage) -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onQuadDetected: onQuadDetected, onPhotoCaptured: onPhotoCaptured)
    }

    func makeUIViewController(context: Context) -> ScannerHostVC {
        let vc = ScannerHostVC()
        vc.coordinator = context.coordinator
        vc.onError = onError
        return vc
    }

    func updateUIViewController(_ uiViewController: ScannerHostVC, context: Context) {
        uiViewController.flashMode = flashMode
        if context.coordinator.lastToken != captureToken {
            context.coordinator.lastToken = captureToken
            uiViewController.capturePhoto()
        }
    }

    final class Coordinator: NSObject, AVCapturePhotoCaptureDelegate, AVCaptureVideoDataOutputSampleBufferDelegate {
        var lastToken: Int = 0
        let onQuadDetected: (DocumentQuad?) -> Void
        let onPhotoCaptured: (UIImage) -> Void

        private let visionQueue = DispatchQueue(label: "panadorascan.vision.rect")
        private var frameCounter = 0
        private var isBusy = false

        init(onQuadDetected: @escaping (DocumentQuad?) -> Void, onPhotoCaptured: @escaping (UIImage) -> Void) {
            self.onQuadDetected = onQuadDetected
            self.onPhotoCaptured = onPhotoCaptured
        }

        func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
            guard error == nil,
                  let data = photo.fileDataRepresentation(),
                  let img = UIImage(data: data) else { return }
            DispatchQueue.main.async {
                self.onPhotoCaptured(img)
            }
        }

        func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
            frameCounter += 1
            guard frameCounter % 5 == 0, !isBusy,
                  let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            isBusy = true

            visionQueue.async { [weak self] in
                guard let self else { return }
                defer { self.isBusy = false }
                let req = VNDetectRectanglesRequest()
                req.minimumAspectRatio = 0.25
                req.maximumAspectRatio = 1.0
                req.minimumSize = 0.22
                req.maximumObservations = 1

                let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
                try? handler.perform([req])
                let obs = (req.results)?.first
                let quad: DocumentQuad? = obs.map {
                    DocumentQuad(
                        topLeft: CGPoint(x: $0.topLeft.x, y: 1.0 - $0.topLeft.y),
                        topRight: CGPoint(x: $0.topRight.x, y: 1.0 - $0.topRight.y),
                        bottomRight: CGPoint(x: $0.bottomRight.x, y: 1.0 - $0.bottomRight.y),
                        bottomLeft: CGPoint(x: $0.bottomLeft.x, y: 1.0 - $0.bottomLeft.y)
                    )
                }
                DispatchQueue.main.async {
                    self.onQuadDetected(quad)
                }
            }
        }
    }
}

private final class ScannerHostVC: UIViewController {
    var coordinator: ScannerCameraPreview.Coordinator?
    var onError: ((String) -> Void)?
    var flashMode: AVCaptureDevice.FlashMode = .auto

    private let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "panadorascan.camera.session")
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var isConfigured = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        checkPermissionAndStart()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        sessionQueue.async { [weak self] in
            guard let self, self.isConfigured, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sessionQueue.async { [weak self] in
            if self?.session.isRunning == true {
                self?.session.stopRunning()
            }
        }
    }

    private func checkPermissionAndStart() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted {
                        self.configureSession()
                    } else {
                        self.onError?("Chưa cấp quyền Camera trong Cài đặt iPhone.")
                    }
                }
            }
        default:
            onError?("Chưa cấp quyền Camera trong Cài đặt iPhone.")
        }
    }

    private func configureSession() {
        guard !isConfigured else { return }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else {
            onError?("Không tìm thấy camera sau (hãy chọn ảnh từ Thư viện).")
            return
        }

        session.beginConfiguration()
        session.sessionPreset = .photo

        if session.canAddInput(input) {
            session.addInput(input)
        }
        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
        }
        if session.canAddOutput(videoOutput) {
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.setSampleBufferDelegate(coordinator, queue: sessionQueue)
            session.addOutput(videoOutput)
            if let conn = videoOutput.connection(with: .video), conn.isVideoOrientationSupported {
                conn.videoOrientation = .portrait
            }
        }
        session.commitConfiguration()
        isConfigured = true

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer

        sessionQueue.async { [weak self] in
            self?.session.startRunning()
        }
    }

    func capturePhoto() {
        guard isConfigured, let coordinator else { return }
        let settings = AVCapturePhotoSettings()
        if photoOutput.supportedFlashModes.contains(flashMode) {
            settings.flashMode = flashMode
        }
        photoOutput.capturePhoto(with: settings, delegate: coordinator)
    }
}
