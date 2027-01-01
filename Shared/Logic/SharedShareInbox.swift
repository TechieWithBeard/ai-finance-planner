import Foundation
import UIKit

/// Tiny App-Group mailbox used by `FinanceShareExtension` to hand off a shared
/// photo/screenshot to the main app for Vision OCR + on-device AI extraction.
nonisolated enum SharedShareInbox {
    static let fileName = "pending_shared_bill.jpg"
    static let maxByteSize = 20 * 1024 * 1024 // 20 MB safety cap
    static let defaultMaxAge: TimeInterval = 10 * 60 // 10 minutes

    static var pendingURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: SharedStore.appGroup)?
            .appendingPathComponent(fileName)
    }

    static func save(imageData: Data) -> Bool {
        guard imageData.count <= maxByteSize, let url = pendingURL else { return false }
        do {
            try imageData.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            return false
        }
    }

    /// Reads and immediately deletes the temporary shared image so no stale bill remains in the App Group.
    static func consumePendingImage() -> UIImage? {
        guard let url = pendingURL else { return nil }
        defer { try? FileManager.default.removeItem(at: url) }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let fileSize = attrs[.size] as? Int,
              fileSize > 0, fileSize <= maxByteSize,
              let data = try? Data(contentsOf: url),
              let image = UIImage(data: data) else {
            return nil
        }
        return image
    }

    /// Deletes any abandoned shared bill image older than `maxAge`.
    static func pruneStaleIfNeeded(maxAge: TimeInterval = defaultMaxAge) {
        guard let url = pendingURL,
              let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modified = attrs[.modificationDate] as? Date,
              Date.now.timeIntervalSince(modified) > maxAge else {
            return
        }
        try? FileManager.default.removeItem(at: url)
    }
}
