import Foundation

enum ZipHelper {
    /// Đóng gói một thư mục thành file .zip chuẩn bằng NSFileCoordinator của iOS.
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
}
