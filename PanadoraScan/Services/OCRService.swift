import UIKit
import Vision

enum OCRService {
    static func recognizeText(in image: UIImage, language: OCRLanguageOption) async -> String {
        let normalized = ImageProcessor.normalizeOrientation(image)
        guard let cgImage = normalized.cgImage else { return "" }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest { req, error in
                    if let error {
                        print("OCR error:", error)
                        continuation.resume(returning: "")
                        return
                    }
                    let observations = req.results as? [VNRecognizedTextObservation] ?? []
                    let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                    continuation.resume(returning: lines.joined(separator: "\n"))
                }
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.recognitionLanguages = language.recognitionLanguages
                if #available(iOS 16.0, *) {
                    request.revision = VNRecognizeTextRequestRevision3
                }

                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                } catch {
                    print("VNImageRequestHandler error:", error)
                    continuation.resume(returning: "")
                }
            }
        }
    }
}
