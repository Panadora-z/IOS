import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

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

    static func process(_ image: UIImage, filter: ScanFilterType, rotationDegrees: Int) -> UIImage {
        let base = normalizeOrientation(image)
        guard var ciImage = CIImage(image: base) else {
            return rotateUIImage(base, degrees: rotationDegrees)
        }

        switch filter {
        case .original:
            break

        case .magicColor:
            let controls = CIFilter.colorControls()
            controls.inputImage = ciImage
            controls.contrast = 1.28
            controls.saturation = 1.20
            controls.brightness = 0.04
            if let out = controls.outputImage {
                ciImage = out
            }
            let highlightShadow = CIFilter.highlightShadowAdjust()
            highlightShadow.inputImage = ciImage
            highlightShadow.highlightAmount = 1.0
            highlightShadow.shadowAmount = 0.35
            if let out = highlightShadow.outputImage {
                ciImage = out
            }
            let sharpen = CIFilter.sharpenLuminance()
            sharpen.inputImage = ciImage
            sharpen.sharpness = 0.55
            if let out = sharpen.outputImage {
                ciImage = out
            }

        case .blackAndWhite:
            let mono = CIFilter.colorMonochrome()
            mono.inputImage = ciImage
            mono.color = CIColor(red: 0.98, green: 0.98, blue: 0.98)
            mono.intensity = 1.0
            if let out = mono.outputImage {
                ciImage = out
            }
            let controls = CIFilter.colorControls()
            controls.inputImage = ciImage
            controls.contrast = 2.05
            controls.brightness = 0.14
            controls.saturation = 0.0
            if let out = controls.outputImage {
                ciImage = out
            }
            let sharpen = CIFilter.sharpenLuminance()
            sharpen.inputImage = ciImage
            sharpen.sharpness = 0.70
            if let out = sharpen.outputImage {
                ciImage = out
            }

        case .grayscale:
            let mono = CIFilter.photoEffectMono()
            mono.inputImage = ciImage
            if let out = mono.outputImage {
                ciImage = out
            }
            let controls = CIFilter.colorControls()
            controls.inputImage = ciImage
            controls.contrast = 1.20
            controls.brightness = 0.03
            if let out = controls.outputImage {
                ciImage = out
            }

        case .brighten:
            let exposure = CIFilter.exposureAdjust()
            exposure.inputImage = ciImage
            exposure.ev = 0.55
            if let out = exposure.outputImage {
                ciImage = out
            }
            let controls = CIFilter.colorControls()
            controls.inputImage = ciImage
            controls.contrast = 1.12
            if let out = controls.outputImage {
                ciImage = out
            }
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

    /// Ghép 2 mặt giấy tờ tùy thân (CCCD / Bằng lái / Hộ chiếu) lên 1 trang A4 chuẩn để in hoặc xuất PDF.
    static func composeIDCardA4(front: UIImage, back: UIImage) -> UIImage {
        let pageSize = CGSize(width: 1240, height: 1754) // A4 ~150 DPI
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

    /// Ghép nhiều trang thành 1 ảnh dài theo chiều dọc.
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

    /// Dán chữ ký lên trang tài liệu theo tọa độ chuẩn hóa [0...1].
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
}
