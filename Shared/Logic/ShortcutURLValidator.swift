import Foundation

/// Allowlist validator for user-provided Shortcut share URLs.
nonisolated enum ShortcutURLValidator {
    static let allowedHosts: Set<String> = ["www.icloud.com", "icloud.com"]

    static func validatedURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              let host = components.host?.lowercased(),
              allowedHosts.contains(host),
              components.path.hasPrefix("/shortcuts/"),
              components.path.count > "/shortcuts/".count,
              let url = components.url else {
            return nil
        }
        return url
    }
}
