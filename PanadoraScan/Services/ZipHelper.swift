import Foundation
import zlib

enum ZipHelper {
    struct Entry {
        let path: String
        let data: Data
    }

    /// Tạo file ZIP chuẩn (Store method + CRC32) đặt toàn bộ entry ngay tại gốc archive (bắt buộc cho .docx / .xlsx / backup).
    static func createZip(entries: [Entry], to destinationURL: URL) throws {
        var archive = Data()
        var centralDirectory = Data()

        for entry in entries {
            let nameData = Data(entry.path.utf8)
            let payload = entry.data
            let crc = computeCRC32(payload)
            let localHeaderOffset = UInt32(archive.count)
            let size = UInt32(payload.count)

            archive.appendLE(UInt32(0x04034B50))
            archive.appendLE(UInt16(20))
            archive.appendLE(UInt16(0x0800))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(crc)
            archive.appendLE(size)
            archive.appendLE(size)
            archive.appendLE(UInt16(nameData.count))
            archive.appendLE(UInt16(0))
            archive.append(nameData)
            archive.append(payload)

            centralDirectory.appendLE(UInt32(0x02014B50))
            centralDirectory.appendLE(UInt16(20))
            centralDirectory.appendLE(UInt16(20))
            centralDirectory.appendLE(UInt16(0x0800))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(crc)
            centralDirectory.appendLE(size)
            centralDirectory.appendLE(size)
            centralDirectory.appendLE(UInt16(nameData.count))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt32(0))
            centralDirectory.appendLE(localHeaderOffset)
            centralDirectory.append(nameData)
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDirectory.count)
        let count = UInt16(entries.count)

        archive.append(centralDirectory)

        archive.appendLE(UInt32(0x06054B50))
        archive.appendLE(UInt16(0))
        archive.appendLE(UInt16(0))
        archive.appendLE(count)
        archive.appendLE(count)
        archive.appendLE(cdSize)
        archive.appendLE(cdOffset)
        archive.appendLE(UInt16(0))

        try? FileManager.default.removeItem(at: destinationURL)
        try archive.write(to: destinationURL, options: [.atomic])
    }

    /// Giải nén file ZIP (hỗ trợ cả Store method 0 và Deflate method 8) để khôi phục sao lưu.
    static func extractZip(from archiveURL: URL) throws -> [Entry] {
        let accessed = archiveURL.startAccessingSecurityScopedResource()
        defer { if accessed { archiveURL.stopAccessingSecurityScopedResource() } }

        let bytes = try Data(contentsOf: archiveURL)
        // Tìm End of Central Directory (0x06054B50) từ cuối file ngược lên
        guard bytes.count >= 22 else {
            throw NSError(domain: "PanadoraScan", code: 3001, userInfo: [NSLocalizedDescriptionKey: "File ZIP không hợp lệ."])
        }

        var eocdOffset: Int?
        let minSearch = max(0, bytes.count - 65557)
        for idx in stride(from: bytes.count - 22, through: minSearch, by: -1) {
            if bytes.readLE32(at: idx) == 0x06054B50 {
                eocdOffset = idx
                break
            }
        }
        guard let eocd = eocdOffset else {
            throw NSError(domain: "PanadoraScan", code: 3002, userInfo: [NSLocalizedDescriptionKey: "Không tìm thấy bảng mục lục ZIP."])
        }

        let totalEntries = Int(bytes.readLE16(at: eocd + 10))
        var cdCursor = Int(bytes.readLE32(at: eocd + 16))
        var results: [Entry] = []

        for _ in 0..<totalEntries {
            guard cdCursor + 46 <= bytes.count, bytes.readLE32(at: cdCursor) == 0x02014B50 else { break }
            let method = bytes.readLE16(at: cdCursor + 10)
            let compSize = Int(bytes.readLE32(at: cdCursor + 20))
            let uncompSize = Int(bytes.readLE32(at: cdCursor + 24))
            let nameLen = Int(bytes.readLE16(at: cdCursor + 28))
            let extraLen = Int(bytes.readLE16(at: cdCursor + 30))
            let commentLen = Int(bytes.readLE16(at: cdCursor + 32))
            let localOffset = Int(bytes.readLE32(at: cdCursor + 42))

            let nameStart = cdCursor + 46
            guard nameStart + nameLen <= bytes.count else { break }
            let path = String(data: bytes.subdata(in: nameStart..<(nameStart + nameLen)), encoding: .utf8) ?? ""
            cdCursor = nameStart + nameLen + extraLen + commentLen

            if path.isEmpty || path.hasSuffix("/") { continue }
            guard localOffset + 30 <= bytes.count, bytes.readLE32(at: localOffset) == 0x04034B50 else { continue }
            let lNameLen = Int(bytes.readLE16(at: localOffset + 26))
            let lExtraLen = Int(bytes.readLE16(at: localOffset + 28))
            let dataStart = localOffset + 30 + lNameLen + lExtraLen
            guard dataStart + compSize <= bytes.count else { continue }

            let slice = bytes.subdata(in: dataStart..<(dataStart + compSize))
            if method == 0 {
                results.append(Entry(path: path, data: slice))
            } else if method == 8 {
                if let inflated = inflateRawDeflate(slice, expectedSize: uncompSize) {
                    results.append(Entry(path: path, data: inflated))
                }
            }
        }
        return results
    }

    private static func inflateRawDeflate(_ compressed: Data, expectedSize: Int) -> Data? {
        if compressed.isEmpty { return Data() }
        var stream = z_stream()
        guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            return nil
        }
        defer { inflateEnd(&stream) }

        let chunkSize = max(expectedSize, 16384)
        var output = Data(capacity: chunkSize)

        return compressed.withUnsafeBytes { inBuf -> Data? in
            guard let inBase = inBuf.bindMemory(to: Bytef.self).baseAddress else { return nil }
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: inBase)
            stream.avail_in = uInt(compressed.count)

            var buffer = [UInt8](repeating: 0, count: 32768)
            repeat {
                let status = buffer.withUnsafeMutableBytes { outBuf -> Int32 in
                    stream.next_out = outBuf.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(outBuf.count)
                    return zlib.inflate(&stream, Z_NO_FLUSH)
                }
                let produced = 32768 - Int(stream.avail_out)
                if produced > 0 {
                    output.append(buffer, count: produced)
                }
                if status == Z_STREAM_END {
                    return output
                }
                if status != Z_OK {
                    return nil
                }
            } while stream.avail_out == 0
            return output
        }
    }

    private static func computeCRC32(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { rawBuffer -> UInt32 in
            guard let base = rawBuffer.bindMemory(to: Bytef.self).baseAddress else { return 0 }
            let initial = zlib.crc32(0, nil, 0)
            return UInt32(zlib.crc32(initial, base, uInt(data.count)))
        }
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    mutating func appendLE(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    func readLE16(at offset: Int) -> UInt16 {
        let b0 = UInt16(self[offset])
        let b1 = UInt16(self[offset + 1]) << 8
        return b0 | b1
    }

    func readLE32(at offset: Int) -> UInt32 {
        let b0 = UInt32(self[offset])
        let b1 = UInt32(self[offset + 1]) << 8
        let b2 = UInt32(self[offset + 2]) << 16
        let b3 = UInt32(self[offset + 3]) << 24
        return b0 | b1 | b2 | b3
    }
}
