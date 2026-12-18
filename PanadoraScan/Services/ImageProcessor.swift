import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import Vision

enum ImageProcessor {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    static func normalizeOrientation(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    /// Chuẩn hóa ánh sáng nền giấy (chia ảnh cho nền mờ Gaussian -> triệt tiêu bóng tay/đèn, làm trắng nền giấy thật).
    private static func normalizeIllumination(_ input: CIImage, radius: Double) -> CIImage {
        let extent = input.extent
        let blurred = input
            .clampedToExtent()
            .applyingGaussianBlur(sigma: radius)
            .cropped(to: extent)

        let divide = CIFilter.divideBlendMode()
        divide.inputImage = input
        divide.backgroundImage = blurred
        return divide.outputImage?.cropped(to: extent) ?? input
    }

    static func process(_ image: UIImage, filter: ScanFilterType, rotationDegrees: Int) -> UIImage {
        let base = normalizeOrientation(image)
        guard var ciImage = CIImage(image: base) else {
            return rotateUIImage(base, degrees: rotationDegrees)
        }

        switch filter {
        case .original:
            break

        case .magicColor:
            // Tăng cường màu ma thuật kiểu CamScanner: tẩy nền tối bằng illumination divide + giữ đậm nét chữ & dấu đỏ/xanh
            ciImage = normalizeIllumination(ciImage, radius: 38)
            let controls = CIFilter.colorControls()
            controls.inputImage = ciImage
            controls.contrast = 1.48
            controls.saturation = 1.32
            controls.brightness = -0.02
            if let out = controls.outputImage { ciImage = out }

            let sharpen = CIFilter.sharpenLuminance()
            sharpen.inputImage = ciImage
            sharpen.sharpness = 0.68
            if let out = sharpen.outputImage { ciImage = out }

        case .noShadow:
            // Không Bóng: triệt tiêu hoàn toàn bóng đổ điện thoại / bàn tay
            ciImage = normalizeIllumination(ciImage, radius: 24)
            let controls = CIFilter.colorControls()
            controls.inputImage = ciImage
            controls.contrast = 1.35
            controls.saturation = 1.15
            controls.brightness = 0.02
            if let out = controls.outputImage { ciImage = out }

        case .lighten:
            // Làm sáng dịu, giữ chi tiết giấy
            ciImage = normalizeIllumination(ciImage, radius: 55)
            let exp = CIFilter.exposureAdjust()
            exp.inputImage = ciImage
            exp.ev = 0.18
            if let out = exp.outputImage { ciImage = out }
            let controls = CIFilter.colorControls()
            controls.inputImage = ciImage
            controls.contrast = 1.18
            if let out = controls.outputImage { ciImage = out }

        case .blackAndWhite:
            // Đen & Trắng kiểu máy photocopy sắc nét
            ciImage = normalizeIllumination(ciImage, radius: 28)
            let mono = CIFilter.photoEffectMono()
            mono.inputImage = ciImage
            if let out = mono.outputImage { ciImage = out }

            let controls = CIFilter.colorControls()
            controls.inputImage = ciImage
            controls.contrast = 2.40
            controls.brightness = -0.06
            if let out = controls.outputImage { ciImage = out }

            let sharpen = CIFilter.sharpenLuminance()
            sharpen.inputImage = ciImage
            sharpen.sharpness = 0.75
            if let out = sharpen.outputImage { ciImage = out }

        case .eco:
            // Sinh thái: nền trắng tuyệt đối, nét mảnh tiết kiệm mực in
            ciImage = normalizeIllumination(ciImage, radius: 22)
            let mono = CIFilter.photoEffectMono()
            mono.inputImage = ciImage
            if let out = mono.outputImage { ciImage = out }

            let controls = CIFilter.colorControls()
            controls.inputImage = ciImage
            controls.contrast = 1.85
            controls.brightness = 0.14
            if let out = controls.outputImage { ciImage = out }

        case .whiteboard:
            ciImage = normalizeIllumination(ciImage, radius: 42)
            let controls = CIFilter.colorControls()
            controls.inputImage = ciImage
            controls.contrast = 1.55
            controls.saturation = 1.45
            controls.brightness = -0.02
            if let out = controls.outputImage { ciImage = out }

        case .grayscale:
            ciImage = normalizeIllumination(ciImage, radius: 45)
            let mono = CIFilter.photoEffectMono()
            mono.inputImage = ciImage
            if let out = mono.outputImage { ciImage = out }

            let controls = CIFilter.colorControls()
            controls.inputImage = ciImage
            controls.contrast = 1.32
            if let out = controls.outputImage { ciImage = out }
        }

        let cleanDegrees = ((rotationDegrees % 360) + 360) % 360
        if cleanDegrees != 0 {
            let radians = -CGFloat(cleanDegrees) * .pi / 180.0
            ciImage = ciImage.transformed(by: CGAffineTransform(rotationAngle: radians))
        }

        let extent = ciImage.extent
        guard !extent.isEmpty, let cg = context.createCGImage(ciImage, from: extent) else {
            return rotateUIImage(base, degrees: cleanDegrees)
        }
        return UIImage(cgImage: cg, scale: 1.0, orientation: .up)
    }

    private static func rotateUIImage(_ image: UIImage, degrees: Int) -> UIImage {
        let clean = ((degrees % 360) + 360) % 360
        guard clean != 0 else { return image }
        let radians = CGFloat(clean) * .pi / 180.0
        let rotatedSize: CGSize = (clean == 90 || clean == 270)
            ? CGSize(width: image.size.height, height: image.size.width)
            : image.size

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: rotatedSize, format: format).image { ctx in
            ctx.cgContext.translateBy(x: rotatedSize.width / 2, y: rotatedSize.height / 2)
            ctx.cgContext.rotate(by: radians)
            image.draw(in: CGRect(
                x: -image.size.width / 2,
                y: -image.size.height / 2,
                width: image.size.width,
                height: image.size.height
            ))
        }
    }

    // MARK: - Xóa chữ viết tay / mực bút bi xanh-đỏ trên đề thi (Question Book)

    static func removeColoredHandwriting(_ image: UIImage) -> UIImage {
        let base = normalizeOrientation(image)
        guard let cg = base.cgImage else { return base }
        let width = cg.width
        let height = cg.height
        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * width
        let totalBytes = height * bytesPerRow
        var rawData = [UInt8](repeating: 0, count: totalBytes)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rawData,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return base }

        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))

        for i in stride(from: 0, to: totalBytes, by: 4) {
            let r = Int(rawData[i])
            let g = Int(rawData[i + 1])
            let b = Int(rawData[i + 2])
            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let chroma = maxC - minC

            // Nét mực màu (xanh bi, đỏ, tím, bút chì màu) có độ lệch kênh màu lớn hơn chữ in đen -> đẩy về trắng giấy
            if chroma > 24 && maxC > 55 {
                rawData[i] = 250
                rawData[i + 1] = 250
                rawData[i + 2] = 250
            }
        }

        guard let outCG = ctx.makeImage() else { return base }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
    }

    // MARK: - Mosaic Pixelate (Che thông tin nhạy cảm kiểu CamScanner)

    static func applyMosaic(_ image: UIImage, normalizedRects: [CGRect], pixelScale: Float = 28) -> UIImage {
        let base = normalizeOrientation(image)
        guard !normalizedRects.isEmpty,
              let inputCI = CIImage(image: base) else { return base }
        let ext = inputCI.extent

        let pix = CIFilter.pixellate()
        pix.inputImage = inputCI
        pix.scale = max(14, Float(ext.width) * 0.022)
        guard let pixelated = pix.outputImage?.cropped(to: ext) else { return base }

        let size = base.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let pixUI = context.createCGImage(pixelated, from: ext).map { UIImage(cgImage: $0) }

        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            base.draw(in: CGRect(origin: .zero, size: size))
            guard let pixUI else { return }
            for norm in normalizedRects {
                let target = CGRect(
                    x: norm.origin.x * size.width,
                    y: norm.origin.y * size.height,
                    width: norm.size.width * size.width,
                    height: norm.size.height * size.height
                )
                ctx.cgContext.saveGState()
                ctx.cgContext.clip(to: target)
                pixUI.draw(in: CGRect(origin: .zero, size: size))
                ctx.cgContext.restoreGState()
            }
        }
    }

    // MARK: - Perspective Crop (4 góc kéo tay kiểu CamScanner)

    static func perspectiveCrop(_ image: UIImage, quad: DocumentQuad) -> UIImage {
        let base = normalizeOrientation(image)
        guard let ci = CIImage(image: base) else { return base }
        let ext = ci.extent

        func toCIPoint(_ normTopLeft: CGPoint) -> CGPoint {
            CGPoint(
                x: ext.minX + normTopLeft.x * ext.width,
                y: ext.minY + (1.0 - normTopLeft.y) * ext.height
            )
        }

        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = ci
        filter.topLeft = toCIPoint(quad.topLeft)
        filter.topRight = toCIPoint(quad.topRight)
        filter.bottomRight = toCIPoint(quad.bottomRight)
        filter.bottomLeft = toCIPoint(quad.bottomLeft)

        guard let output = filter.outputImage,
              !output.extent.isEmpty,
              let cg = context.createCGImage(output, from: output.extent) else {
            return base
        }
        return UIImage(cgImage: cg, scale: 1.0, orientation: .up)
    }

    static func detectDocumentQuad(in image: UIImage) async -> DocumentQuad? {
        let base = normalizeOrientation(image)
        guard let cg = base.cgImage else { return nil }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let req = VNDetectRectanglesRequest { request, _ in
                    guard let obs = (request.results as? [VNRectangleObservation])?.first else {
                        continuation.resume(returning: nil)
                        return
                    }
                    let quad = DocumentQuad(
                        topLeft: CGPoint(x: obs.topLeft.x, y: 1.0 - obs.topLeft.y),
                        topRight: CGPoint(x: obs.topRight.x, y: 1.0 - obs.topRight.y),
                        bottomRight: CGPoint(x: obs.bottomRight.x, y: 1.0 - obs.bottomRight.y),
                        bottomLeft: CGPoint(x: obs.bottomLeft.x, y: 1.0 - obs.bottomLeft.y)
                    )
                    continuation.resume(returning: quad)
                }
                req.minimumAspectRatio = 0.25
                req.maximumAspectRatio = 1.0
                req.minimumSize = 0.20
                req.maximumObservations = 1
                let handler = VNImageRequestHandler(cgImage: cg, options: [:])
                do {
                    try handler.perform([req])
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    // MARK: - Book Spread Split

    static func splitBookSpread(_ image: UIImage) -> [UIImage] {
        let base = normalizeOrientation(image)
        guard let cg = base.cgImage else { return [base] }
        let halfW = cg.width / 2
        let h = cg.height
        var results: [UIImage] = []
        if let leftCG = cg.cropping(to: CGRect(x: 0, y: 0, width: halfW, height: h)) {
            results.append(UIImage(cgImage: leftCG, scale: 1.0, orientation: .up))
        }
        if let rightCG = cg.cropping(to: CGRect(x: halfW, y: 0, width: cg.width - halfW, height: h)) {
            results.append(UIImage(cgImage: rightCG, scale: 1.0, orientation: .up))
        }
        return results.isEmpty ? [base] : results
    }

    // MARK: - ID Photo Segmentation (Vision offline)

    static func generateIDPhoto(
        from image: UIImage,
        background: IDPhotoBackground,
        ratio: IDPhotoSizePreset
    ) async -> UIImage {
        let base = normalizeOrientation(image)
        guard let cgImage = base.cgImage else { return base }

        let segmented: UIImage = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let req = VNGeneratePersonSegmentationRequest()
                req.qualityLevel = .accurate
                req.outputPixelFormat = kCVPixelFormatType_OneComponent8
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([req])
                    guard let maskBuffer = req.results?.first?.pixelBuffer,
                          let inputCI = CIImage(image: base) else {
                        continuation.resume(returning: base)
                        return
                    }
                    let rawMask = CIImage(cvPixelBuffer: maskBuffer)
                    let scaleX = inputCI.extent.width / rawMask.extent.width
                    let scaleY = inputCI.extent.height / rawMask.extent.height
                    let scaledMask = rawMask.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))

                    let bgColor: CIColor
                    switch background {
                    case .white: bgColor = CIColor(red: 1.0, green: 1.0, blue: 1.0)
                    case .blue: bgColor = CIColor(red: 0.14, green: 0.49, blue: 0.88)
                    case .red: bgColor = CIColor(red: 0.82, green: 0.14, blue: 0.16)
                    }
                    let bgCI = CIImage(color: bgColor).cropped(to: inputCI.extent)

                    let blend = CIFilter.blendWithMask()
                    blend.inputImage = inputCI
                    blend.backgroundImage = bgCI
                    blend.maskImage = scaledMask

                    if let out = blend.outputImage,
                       let outCG = context.createCGImage(out, from: inputCI.extent) {
                        continuation.resume(returning: UIImage(cgImage: outCG, scale: 1.0, orientation: .up))
                    } else {
                        continuation.resume(returning: base)
                    }
                } catch {
                    continuation.resume(returning: base)
                }
            }
        }

        return cropToAspect(segmented, targetAspect: ratio.aspectRatio)
    }

    static func composeIDPhotoSheet(singlePhoto: UIImage, countPerRow: Int = 3, rows: Int = 3) -> UIImage {
        let sheetSize = CGSize(width: 1240, height: 1754)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: sheetSize, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: sheetSize))

            let margin: CGFloat = 70
            let spacing: CGFloat = 34
            let cellW = (sheetSize.width - 2 * margin - CGFloat(countPerRow - 1) * spacing) / CGFloat(countPerRow)
            let aspect = singlePhoto.size.height / max(1, singlePhoto.size.width)
            let cellH = cellW * aspect

            for r in 0..<rows {
                for c in 0..<countPerRow {
                    let y = margin + CGFloat(r) * (cellH + spacing)
                    if y + cellH > sheetSize.height - margin { continue }
                    let rect = CGRect(
                        x: margin + CGFloat(c) * (cellW + spacing),
                        y: y,
                        width: cellW,
                        height: cellH
                    )
                    singlePhoto.draw(in: rect)
                    ctx.cgContext.setStrokeColor(UIColor.systemGray4.cgColor)
                    ctx.cgContext.setLineWidth(1)
                    ctx.cgContext.stroke(rect)
                }
            }
        }
    }

    private static func cropToAspect(_ image: UIImage, targetAspect: CGFloat) -> UIImage {
        guard let cg = image.cgImage else { return image }
        let w = CGFloat(cg.width)
        let h = CGFloat(cg.height)
        let currentAspect = w / max(1, h)
        var cropRect = CGRect(x: 0, y: 0, width: w, height: h)
        if currentAspect > targetAspect {
            let newW = h * targetAspect
            cropRect = CGRect(x: (w - newW) / 2, y: 0, width: newW, height: h)
        } else {
            let newH = w / targetAspect
            cropRect = CGRect(x: 0, y: max(0, (h - newH) * 0.25), width: w, height: newH)
        }
        guard let cropped = cg.cropping(to: cropRect) else { return image }
        return UIImage(cgImage: cropped, scale: 1.0, orientation: .up)
    }

    // MARK: - Watermark Camera Stamp

    static func burnTimestampWatermark(_ image: UIImage, note: String) -> UIImage {
        let base = normalizeOrientation(image)
        let size = base.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            base.draw(in: CGRect(origin: .zero, size: size))

            let df = DateFormatter()
            df.dateFormat = "dd/MM/yyyy HH:mm:ss"
            let timeStr = df.string(from: Date())
            let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
            let fullText = cleanNote.isEmpty ? "PanadoraScan • \(timeStr)" : "\(timeStr)\n\(cleanNote)"

            let fontSize = max(24, size.width * 0.032)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: fontSize, weight: .bold),
                .foregroundColor: UIColor.white
            ]
            let ns = fullText as NSString
            let textSize = ns.boundingRect(
                with: CGSize(width: size.width * 0.88, height: size.height * 0.3),
                options: .usesLineFragmentOrigin,
                attributes: attrs,
                context: nil
            ).size

            let pad = max(20, size.width * 0.03)
            let bgRect = CGRect(
                x: pad * 0.6,
                y: size.height - textSize.height - pad * 1.4,
                width: textSize.width + pad,
                height: textSize.height + pad * 0.8
            )
            UIColor.black.withAlphaComponent(0.5).setFill()
            UIBezierPath(roundedRect: bgRect, cornerRadius: 12).fill()

            ns.draw(
                in: CGRect(
                    x: bgRect.minX + pad * 0.5,
                    y: bgRect.minY + pad * 0.4,
                    width: textSize.width + 4,
                    height: textSize.height + 4
                ),
                withAttributes: attrs
            )
        }
    }

    // MARK: - ID Card & Collage A4

    static func composeIDCardA4(front: UIImage, back: UIImage) -> UIImage {
        let pageSize = CGSize(width: 1240, height: 1754)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: pageSize, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: pageSize))

            let maxCardWidth: CGFloat = pageSize.width * 0.72
            let maxCardHeight: CGFloat = pageSize.height * 0.34
            let topBox = CGRect(
                x: (pageSize.width - maxCardWidth) / 2,
                y: pageSize.height * 0.12,
                width: maxCardWidth,
                height: maxCardHeight
            )
            let bottomBox = CGRect(
                x: (pageSize.width - maxCardWidth) / 2,
                y: pageSize.height * 0.54,
                width: maxCardWidth,
                height: maxCardHeight
            )

            drawAspectFit(front, in: topBox, context: ctx.cgContext)
            drawAspectFit(back, in: bottomBox, context: ctx.cgContext)
        }
    }

    static func composeCollageA4(images: [UIImage], layout: CollageLayoutOption) -> UIImage {
        let pageSize = CGSize(width: 1240, height: 1754)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: pageSize, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: pageSize))

            let margin: CGFloat = 48
            let gap: CGFloat = 28
            let cols = layout.cols
            let rows = layout.rows
            let cellW = (pageSize.width - 2 * margin - CGFloat(cols - 1) * gap) / CGFloat(cols)
            let cellH = (pageSize.height - 2 * margin - CGFloat(rows - 1) * gap) / CGFloat(rows)

            for idx in 0..<min(images.count, layout.capacity) {
                let r = idx / cols
                let c = idx % cols
                let rect = CGRect(
                    x: margin + CGFloat(c) * (cellW + gap),
                    y: margin + CGFloat(r) * (cellH + gap),
                    width: cellW,
                    height: cellH
                )
                drawAspectFit(images[idx], in: rect, context: ctx.cgContext)
            }
        }
    }

    private static func drawAspectFit(_ image: UIImage, in box: CGRect, context: CGContext) {
        let img = normalizeOrientation(image)
        guard img.size.width > 0, img.size.height > 0 else { return }
        let ratio = min(box.width / img.size.width, box.height / img.size.height)
        let targetSize = CGSize(width: img.size.width * ratio, height: img.size.height * ratio)
        let rect = CGRect(
            x: box.midX - targetSize.width / 2,
            y: box.midY - targetSize.height / 2,
            width: targetSize.width,
            height: targetSize.height
        )
        img.draw(in: rect)
        context.setStrokeColor(UIColor.systemGray4.cgColor)
        context.setLineWidth(1.5)
        context.stroke(rect)
    }

    // MARK: - Long Image & Signature & Stamp

    static func stitchLongImage(pages: [UIImage], targetWidth: CGFloat = 1240, spacing: CGFloat = 20) -> UIImage? {
        let normalized = pages.map { normalizeOrientation($0) }.filter { $0.size.width > 0 && $0.size.height > 0 }
        guard !normalized.isEmpty else { return nil }

        let scaledHeights = normalized.map { ($0.size.height / $0.size.width) * targetWidth }
        let totalHeight = scaledHeights.reduce(0, +) + CGFloat(max(0, normalized.count - 1)) * spacing

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: targetWidth, height: totalHeight), format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: targetWidth, height: totalHeight))
            var yOffset: CGFloat = 0
            for (idx, img) in normalized.enumerated() {
                let h = scaledHeights[idx]
                img.draw(in: CGRect(x: 0, y: yOffset, width: targetWidth, height: h))
                yOffset += h + spacing
            }
        }
    }

    static func bakeSignature(base: UIImage, signature: UIImage, normalizedFrame: CGRect) -> UIImage {
        let normalizedBase = normalizeOrientation(base)
        let size = normalizedBase.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            normalizedBase.draw(in: CGRect(origin: .zero, size: size))
            let sigRect = CGRect(
                x: normalizedFrame.origin.x * size.width,
                y: normalizedFrame.origin.y * size.height,
                width: normalizedFrame.size.width * size.width,
                height: normalizedFrame.size.height * size.height
            )
            signature.draw(in: sigRect)
        }
    }

    static func makeStampImage(text: String, color: UIColor) -> UIImage {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = clean.isEmpty ? "ĐÃ DUYỆT" : clean.uppercased()
        let font = UIFont.systemFont(ofSize: 44, weight: .black)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let textSize = (label as NSString).size(withAttributes: attrs)
        let size = CGSize(width: textSize.width + 48, height: textSize.height + 32)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let box = CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4)
            color.setStroke()
            let path = UIBezierPath(roundedRect: box, cornerRadius: 10)
            path.lineWidth = 6
            path.stroke()
            (label as NSString).draw(at: CGPoint(x: 24, y: 16), withAttributes: attrs)
        }
    }
}
