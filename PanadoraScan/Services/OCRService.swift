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

    /// Phân tích văn bản theo hàng và cột để xuất bảng Excel (CSV).
    static func recognizeTableRows(in image: UIImage, language: OCRLanguageOption) async -> [[String]] {
        let normalized = ImageProcessor.normalizeOrientation(image)
        guard let cgImage = normalized.cgImage else { return [] }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest { req, error in
                    if error != nil {
                        continuation.resume(returning: [])
                        return
                    }
                    let obs = req.results as? [VNRecognizedTextObservation] ?? []
                    let sortedTopDown = obs.sorted { $0.boundingBox.midY > $1.boundingBox.midY }

                    var rows: [[VNRecognizedTextObservation]] = []
                    let rowTolerance: CGFloat = 0.022
                    for item in sortedTopDown {
                        if let lastIdx = rows.indices.last,
                           let firstInRow = rows[lastIdx].first,
                           abs(firstInRow.boundingBox.midY - item.boundingBox.midY) <= rowTolerance {
                            rows[lastIdx].append(item)
                        } else {
                            rows.append([item])
                        }
                    }

                    let parsed: [[String]] = rows.map { rowItems in
                        rowItems
                            .sorted { $0.boundingBox.minX < $1.boundingBox.minX }
                            .compactMap { $0.topCandidates(1).first?.string }
                    }.filter { !$0.isEmpty }

                    continuation.resume(returning: parsed)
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
                    continuation.resume(returning: [])
                }
            }
        }
    }
}
