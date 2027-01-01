import ImageIO
import Social
import UIKit
import UniformTypeIdentifiers

/// Minimal Share Extension: validates & downsamples the shared photo/screenshot,
/// writes it to the App Group mailbox with file protection, and opens `financeplanner://scan-shared`.
final class ShareViewController: UIViewController {
    private let appGroupID = "group.com.techiewithbeard.financeplanner"
    private let pendingFileName = "pending_shared_bill.jpg"
    private let maxInputBytes = 20 * 1024 * 1024 // 20 MB cap
    private let maxPixelDimension: CGFloat = 2048
    private var didStart = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground.withAlphaComponent(0.01)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didStart else { return }
        didStart = true
        handleSharedItem()
    }

    private func handleSharedItem() {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {
            close()
            return
        }

        let providers = items.compactMap(\.attachments).flatMap { $0 }
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }) else {
            close()
            return
        }

        provider.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) { [weak self] item, _ in
            guard let self else { return }
            let rawData = Self.extractData(from: item, maxBytes: self.maxInputBytes)
            guard let rawData, rawData.count <= self.maxInputBytes else {
                DispatchQueue.main.async { self.close() }
                return
            }

            let safeJPEG = Self.downsampledJPEG(from: rawData, maxPixelDimension: self.maxPixelDimension)
            DispatchQueue.main.async {
                guard let safeJPEG,
                      let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: self.appGroupID) else {
                    self.close()
                    return
                }
                let targetURL = containerURL.appendingPathComponent(self.pendingFileName)
                do {
                    try safeJPEG.write(to: targetURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                    self.openHostApp(url: URL(string: "financeplanner://scan-shared")!)
                } catch {
                    self.close()
                }
            }
        }
    }

    nonisolated private static func extractData(from item: NSSecureCoding?, maxBytes: Int) -> Data? {
        if let url = item as? URL {
            guard url.isFileURL else { return nil }
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            if let size = attrs?[.size] as? Int, size > maxBytes { return nil }
            return try? Data(contentsOf: url, options: .mappedIfSafe)
        }
        if let image = item as? UIImage {
            return image.jpegData(compressionQuality: 0.85)
        }
        if let data = item as? Data {
            return data
        }
        return nil
    }

    /// Downsamples via ImageIO without decoding the full bitmap into memory (avoids Share Extension OOM).
    nonisolated private static func downsampledJPEG(from data: Data, maxPixelDimension: CGFloat) -> Data? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelDimension,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.85)
    }

    private func openHostApp(url: URL) {
        // Walk the responder chain for a public `UIApplication` instance (no private selectors).
        var responder: UIResponder? = self
        while let current = responder {
            if let app = current as? UIApplication {
                app.open(url, options: [:]) { [weak self] _ in
                    self?.close()
                }
                return
            }
            responder = current.next
        }
        // Fallback: ask the extension host to open the URL using the public API.
        extensionContext?.open(url) { [weak self] _ in
            self?.close()
        }
    }

    private func close() {
        extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
    }
}
