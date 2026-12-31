import Social
import UIKit
import UniformTypeIdentifiers

/// Minimal Share Extension: saves the shared photo/screenshot into the App Group mailbox
/// and deep-links straight into `financeplanner://scan-shared` for OCR + AI extraction.
final class ShareViewController: UIViewController {
    private let appGroupID = "group.com.techiewithbeard.financeplanner"
    private let pendingFileName = "pending_shared_bill.jpg"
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
            let data: Data? = {
                if let url = item as? URL, let imgData = try? Data(contentsOf: url) {
                    return imgData
                }
                if let image = item as? UIImage {
                    return image.jpegData(compressionQuality: 0.85)
                }
                if let rawData = item as? Data {
                    return rawData
                }
                return nil
            }()

            DispatchQueue.main.async {
                guard let data,
                      let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: self.appGroupID) else {
                    self.close()
                    return
                }
                // Re-encode gently if it's a huge screenshot so memory stays low.
                let finalData = UIImage(data: data)?.jpegData(compressionQuality: 0.85) ?? data
                let targetURL = containerURL.appendingPathComponent(self.pendingFileName)
                try? finalData.write(to: targetURL, options: .atomic)
                self.openHostApp(url: URL(string: "financeplanner://scan-shared")!)
            }
        }
    }

    private func openHostApp(url: URL) {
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
        // Fallback selector for iOS extension hosts.
        let selector = sel_registerName("openURL:")
        responder = self
        while let current = responder {
            if current.responds(to: selector) {
                current.perform(selector, with: url)
                break
            }
            responder = current.next
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.close()
        }
    }

    private func close() {
        extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
    }
}
