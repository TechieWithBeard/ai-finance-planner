import Foundation

/// Heuristic receipt parser used on Vision OCR output. The LLM refines it when available.
nonisolated enum ReceiptHeuristics {
    private static let totalKeywords = [
        "grand total", "net amount", "amount payable", "total payable", "net payable", "bill amount",
        "total amount", "amount due", "net total", "total due", "to pay", "total", "amount paid", "paid",
    ]
    private static let excludeKeywords = ["sub total", "subtotal", "sub-total", "total qty", "total items",
                                          "tax total", "total tax", "total savings", "you saved", "discount"]

    private static let numberPattern = try! NSRegularExpression(
        pattern: #"(?:₹|rs\.?|inr)?\s*([0-9]{1,3}(?:,[0-9]{2,3})+(?:\.[0-9]{1,2})?|[0-9]+\.[0-9]{2}|[0-9]{2,7})(?![0-9])"#,
        options: [.caseInsensitive])

    static func parse(lines: [String], referenceDate: Date = .now) -> ParsedTransaction? {
        let cleaned = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { return nil }

        var confidence = 0.2
        var amount: Double?

        // 1. Prefer amounts on lines with a "total"-like keyword (strongest keyword first, bottom-most line wins).
        outer: for keyword in totalKeywords {
            for (index, line) in cleaned.enumerated().reversed() {
                let lower = line.lowercased()
                guard lower.contains(keyword), !excludeKeywords.contains(where: { lower.contains($0) }) else { continue }
                if let value = amounts(in: line).last ?? cleaned[safe: index + 1].flatMap({ amounts(in: $0).last }) {
                    amount = value
                    confidence += 0.4
                    break outer
                }
            }
        }

        // 2. Otherwise fall back to the largest plausible money value.
        if amount == nil {
            amount = cleaned.flatMap { amounts(in: $0) }.filter { $0 < 1_000_000 }.max()
            if amount != nil { confidence += 0.15 }
        }
        guard let amount, amount > 0 else { return nil }

        let merchant = merchantName(from: cleaned)
        if merchant != nil { confidence += 0.2 }

        let joined = cleaned.joined(separator: " ")
        let date = dateIn(joined, reference: referenceDate)
        if date != nil { confidence += 0.1 }

        let category = merchant.flatMap(MerchantClassifier.classify) ?? MerchantClassifier.classify(joined) ?? .other
        if category != .other { confidence += 0.1 }

        return ParsedTransaction(amount: amount, kind: .debit, merchant: merchant, date: date, account: nil,
                                 balance: nil, category: category, confidence: min(confidence, 1))
    }

    static func amounts(in line: String) -> [Double] {
        let ns = line as NSString
        return numberPattern.matches(in: line, range: NSRange(location: 0, length: ns.length)).compactMap {
            let raw = ns.substring(with: $0.range(at: 1))
            // Skip things that look like years, phone numbers or GSTIN fragments.
            if raw.count >= 8, !raw.contains("."), !raw.contains(",") { return nil }
            return Money.parse(raw)
        }
    }

    /// The merchant is usually one of the first lines that is mostly letters.
    static func merchantName(from lines: [String]) -> String? {
        let skip = ["tax invoice", "invoice", "receipt", "bill", "gstin", "gst", "cash memo", "welcome", "tel",
                    "phone", "ph:", "date", "order", "table", "customer", "www.", "http", "fssai"]
        for line in lines.prefix(6) {
            let lower = line.lowercased()
            if skip.contains(where: { lower.hasPrefix($0) || lower == $0 }) { continue }
            let letters = line.filter(\.isLetter).count
            guard letters >= 3, Double(letters) / Double(max(line.count, 1)) > 0.55 else { continue }
            let name = line.trimmingCharacters(in: CharacterSet(charactersIn: " .-*:#"))
            return name == name.uppercased() ? name.capitalized : name
        }
        return nil
    }

    private static let datePattern = try! NSRegularExpression(
        pattern: #"\b(\d{1,2}[-/.](?:\d{1,2}|[a-z]{3})[-/.]\d{2,4}|\d{1,2}\s[a-z]{3}\s\d{2,4}|\d{4}-\d{2}-\d{2})\b"#,
        options: [.caseInsensitive])

    static func dateIn(_ text: String, reference: Date) -> Date? {
        let ns = text as NSString
        for m in datePattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let raw = ns.substring(with: m.range(at: 1)).replacingOccurrences(of: ".", with: "-")
            if let d = SMSParser.parseDate(raw, reference: reference) { return d }
        }
        return nil
    }
}

nonisolated extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
