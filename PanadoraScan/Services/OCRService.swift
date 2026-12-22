import UIKit
import Vision

enum OCRService {
    private static func makeTextRequest(
        language: OCRLanguageOption?,
        usesCorrection: Bool = true,
        completion: @escaping (VNRequest, Error?) -> Void
    ) -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest(completionHandler: completion)
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = usesCorrection
        if #available(iOS 16.0, *) {
            request.revision = VNRecognizeTextRequestRevision3
            if language == nil || language == .multilingual {
                request.automaticallyDetectsLanguage = true
            }
        }
        if let language {
            let requested = language.recognitionLanguages
            if let supported = try? request.supportedRecognitionLanguages() {
                let filtered = requested.filter { supported.contains($0) }
                if !filtered.isEmpty {
                    request.recognitionLanguages = filtered
                }
            } else {
                request.recognitionLanguages = requested
            }
        }
        return request
    }

    static func recognizeText(in image: UIImage, language: OCRLanguageOption) async -> String {
        let normalized = ImageProcessor.normalizeOrientation(image)
        guard let cgImage = normalized.cgImage else { return "" }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = makeTextRequest(language: language) { req, error in
                    if let error {
                        print("OCR error:", error)
                        continuation.resume(returning: "")
                        return
                    }
                    let observations = req.results as? [VNRecognizedTextObservation] ?? []
                    let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                    continuation.resume(returning: lines.joined(separator: "\n"))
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

    /// Phân tích văn bản theo hàng và cột để xuất bảng Excel (CSV/XLSX).
    static func recognizeTableRows(in image: UIImage, language: OCRLanguageOption) async -> [[String]] {
        let normalized = ImageProcessor.normalizeOrientation(image)
        guard let cgImage = normalized.cgImage else { return [] }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = makeTextRequest(language: language) { req, error in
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

                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                } catch {
                    continuation.resume(returning: [])
                }
            }
        }
    }

    /// Tự phát hiện vùng chứa thông tin nhạy cảm (CCCD/CMND 9-12 số, SĐT, Email, Số thẻ) để che Mosaic 1 chạm.
    static func detectSensitiveRects(in image: UIImage) async -> [CGRect] {
        let normalized = ImageProcessor.normalizeOrientation(image)
        guard let cgImage = normalized.cgImage else { return [] }

        let pattern = #"(?:[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}|(?:\+?84|0)(?:[\s.\-]?\d){8,10}|(?:\d[\s\-]?){12,19}|\b\d{9}\b|\b\d{12}\b)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = makeTextRequest(language: nil, usesCorrection: false) { req, _ in
                    let obs = req.results as? [VNRecognizedTextObservation] ?? []
                    var rects: [CGRect] = []
                    for item in obs {
                        guard let candidate = item.topCandidates(1).first else { continue }
                        let str = candidate.string
                        let nsRange = NSRange(str.startIndex..<str.endIndex, in: str)
                        for match in regex.matches(in: str, range: nsRange) {
                            guard let range = Range(match.range, in: str),
                                  let box = try? candidate.boundingBox(for: range)?.boundingBox else { continue }
                            // Vision dùng gốc dưới-trái; ImageProcessor.applyMosaic dùng gốc trên-trái
                            let pad: CGFloat = 0.006
                            let x = max(0, box.minX - pad)
                            let y = max(0, (1.0 - box.maxY) - pad)
                            let w = min(1.0 - x, box.width + pad * 2)
                            let h = min(1.0 - y, box.height + pad * 2)
                            if w > 0.01 && h > 0.008 {
                                rects.append(CGRect(x: x, y: y, width: w, height: h))
                            }
                        }
                    }
                    continuation.resume(returning: rects)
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
