import Foundation

nonisolated enum Money {
    static func format(_ value: Double, code: String = AppSettings.currencyCode, compact: Bool = false) -> String {
        if compact, abs(value) >= 1000 {
            return value.formatted(
                .currency(code: code)
                .notation(.compactName)
                .precision(.fractionLength(0...1))
                .locale(locale(for: code))
            )
        }
        return value.formatted(
            .currency(code: code)
            .precision(.fractionLength(value.rounded() == value ? 0 : 2))
            .locale(locale(for: code))
        )
    }

    static func symbol(code: String = AppSettings.currencyCode) -> String {
        locale(for: code).currencySymbol ?? code
    }

    private static func locale(for code: String) -> Locale {
        code == "INR" ? Locale(identifier: "en_IN") : .current
    }

    /// Parses "1,23,456.78" / "₹ 450" / "Rs.99" into a Double.
    static func parse(_ text: String) -> Double? {
        let cleaned = text.filter { $0.isNumber || $0 == "." }
        guard !cleaned.isEmpty else { return nil }
        return Double(cleaned)
    }
}
