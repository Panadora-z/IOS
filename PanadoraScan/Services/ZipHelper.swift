import Foundation
import zlib

enum ZipHelper {
    struct Entry {
        let path: String
        let data: Data
    }

    /// Tạo file ZIP chuẩn (Store method + CRC32) đặt toàn bộ entry ngay tại gốc archive (bắt buộc cho .docx / .xlsx).
    static func createZip(entries: [Entry], to destinationURL: URL) throws {
        var archive = Data()
        var centralDirectory = Data()

        for entry in entries {
            let nameData = Data(entry.path.utf8)
            let payload = entry.data
            let crc = computeCRC32(payload)
            let localHeaderOffset = UInt32(archive.count)
            let size = UInt32(payload.count)

            // Local file header
            archive.appendLE(UInt32(0x04034B50))
            archive.appendLE(UInt16(20)) // version needed
            archive.appendLE(UInt16(0x0800)) // UTF-8 filename flag
            archive.appendLE(UInt16(0)) // compression method: 0 (store)
            archive.appendLE(UInt16(0)) // mod time
            archive.appendLE(UInt16(0)) // mod date
            archive.appendLE(crc)
            archive.appendLE(size)
            archive.appendLE(size)
            archive.appendLE(UInt16(nameData.count))
            archive.appendLE(UInt16(0)) // extra length
            archive.append(nameData)
            archive.append(payload)

            // Central directory header
            centralDirectory.appendLE(UInt32(0x02014B50))
            centralDirectory.appendLE(UInt16(20)) // version made by
            centralDirectory.appendLE(UInt16(20)) // version needed
            centralDirectory.appendLE(UInt16(0x0800)) // UTF-8 flag
            centralDirectory.appendLE(UInt16(0)) // method: store
            centralDirectory.appendLE(UInt16(0)) // mod time
            centralDirectory.appendLE(UInt16(0)) // mod date
            centralDirectory.appendLE(crc)
            centralDirectory.appendLE(size)
            centralDirectory.appendLE(size)
            centralDirectory.appendLE(UInt16(nameData.count))
            centralDirectory.appendLE(UInt16(0)) // extra len
            centralDirectory.appendLE(UInt16(0)) // comment len
            centralDirectory.appendLE(UInt16(0)) // disk start
            centralDirectory.appendLE(UInt16(0)) // internal attrs
            centralDirectory.appendLE(UInt32(0)) // external attrs
            centralDirectory.appendLE(localHeaderOffset)
            centralDirectory.append(nameData)
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDirectory.count)
        let count = UInt16(entries.count)

        archive.append(centralDirectory)

        // End of central directory record
        archive.appendLE(UInt32(0x06054B50))
        archive.appendLE(UInt16(0)) // disk number
        archive.appendLE(UInt16(0)) // cd start disk
        archive.appendLE(count)
        archive.appendLE(count)
        archive.appendLE(cdSize)
        archive.appendLE(cdOffset)
        archive.appendLE(UInt16(0)) // comment length

        try? FileManager.default.removeItem(at: destinationURL)
        try archive.write(to: destinationURL, options: [.atomic])
    }

    /// Đóng gói một thư mục thành file .zip bằng NSFileCoordinator (dùng cho sao lưu thư viện).
    static func zipDirectory(_ directoryURL: URL, to destinationURL: URL) throws {
        var coordinatorError: NSError?
        var copyError: Error?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: directoryURL, options: .forUploading, error: &coordinatorError) { zippedURL in
            try? FileManager.default.removeItem(at: destinationURL)
            do {
                try FileManager.default.copyItem(at: zippedURL, to: destinationURL)
            } catch {
                copyError = error
            }
        }
        if let err = (coordinatorError as Error?) ?? copyError {
            throw err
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
}
