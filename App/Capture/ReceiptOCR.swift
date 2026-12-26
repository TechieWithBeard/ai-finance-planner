import CoreGraphics
import ImageIO
import UIKit
import Vision

/// On-device OCR with Apple Vision (runs on the Neural Engine). Returns reading-order lines.
enum ReceiptOCR {
    static func recognizeLines(in image: UIImage) async throws -> [String] {
        guard let cgImage = image.normalizedCGImage() else { return [] }

        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = [Locale.Language(identifier: "en-IN"), Locale.Language(identifier: "en-US")]

        let observations = try await request.perform(on: cgImage)
        let items: [(text: String, rect: CGRect)] = observations.compactMap { obs in
            guard let candidate = obs.topCandidates(1).first else { return nil }
            return (candidate.string, obs.boundingBox.cgRect)
        }
        return groupIntoLines(items)
    }

    /// Receipts often split "Total ...... 450.00" into two observations. Merge boxes that share a baseline.
    static func groupIntoLines(_ items: [(text: String, rect: CGRect)]) -> [String] {
        // Vision uses a bottom-left origin: higher midY = closer to top.
        let sorted = items.sorted { $0.rect.midY > $1.rect.midY }
        var lines: [[(text: String, rect: CGRect)]] = []
        for item in sorted {
            if let lastIndex = lines.indices.last,
               let reference = lines[lastIndex].first,
               abs(reference.rect.midY - item.rect.midY) < max(reference.rect.height, item.rect.height) * 0.5 {
                lines[lastIndex].append(item)
            } else {
                lines.append([item])
            }
        }
        return lines.map { line in
            line.sorted { $0.rect.minX < $1.rect.minX }.map(\.text).joined(separator: "  ")
        }
    }
}

extension UIImage {
    /// Redraws the image upright so Vision gets correct orientation, and caps resolution for speed.
    func normalizedCGImage(maxDimension: CGFloat = 2200) -> CGImage? {
        let scale = min(1, maxDimension / max(size.width, size.height))
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let rendered = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
        return rendered.cgImage
    }

    /// JPEG suitable for storing alongside the entry.
    func compressedForStorage() -> Data? {
        guard let cg = normalizedCGImage(maxDimension: 1400) else { return nil }
        return UIImage(cgImage: cg).jpegData(compressionQuality: 0.6)
    }
}
