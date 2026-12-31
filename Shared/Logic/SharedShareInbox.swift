import Foundation
import UIKit

/// Tiny App-Group mailbox used by `FinanceShareExtension` to hand off a shared
/// photo/screenshot to the main app for Vision OCR + on-device AI extraction.
nonisolated enum SharedShareInbox {
    static let fileName = "pending_shared_bill.jpg"

    static var pendingURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: SharedStore.appGroup)?
            .appendingPathComponent(fileName)
    }

    static func save(imageData: Data) -> Bool {
        guard let url = pendingURL else { return false }
        do {
            try imageData.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// Reads and immediately deletes the temporary shared image so no stale bill remains in the App Group.
    static func consumePendingImage() -> UIImage? {
        guard let url = pendingURL,
              let data = try? Data(contentsOf: url),
              let image = UIImage(data: data) else {
            return nil
        }
        try? FileManager.default.removeItem(at: url)
        return image
    }
}
