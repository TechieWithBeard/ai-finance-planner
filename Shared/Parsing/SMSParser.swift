import Foundation

/// Result of parsing a bank/UPI SMS or receipt text.
nonisolated struct ParsedTransaction: Sendable, Equatable {
    var amount: Double
    var kind: EntryKind
    var merchant: String?
    var date: Date?
    var account: String?
    var balance: Double?
    var category: SpendCategory
    /// 0...1 – how sure the parser is. Below `SMSParser.reviewThreshold` → "Needs review".
    var confidence: Double
}

/// Regex based parser tuned for Indian bank, card and UPI transaction alerts.
/// Runs instantly and without the GPU, so it is safe in App Intents launched by Shortcuts in the background.
nonisolated enum SMSParser {
    static let reviewThreshold = 0.75

    // MARK: Patterns

    private static let amountPattern = try! NSRegularExpression(
        pattern: #"(?:rs\.?|inr|₹|mrp)\s*:?\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)"#,
        options: [.caseInsensitive])

    private static let ignorePatterns: [String] = [
        "otp", "one time password", "verification code", "will be debited", "is due", "due on", "due date",
        "minimum amount due", "min amt due", "payment request", "requested money", "collect request",
        "e-mandate", "emandate", "auto-debit setup", "statement", "offer", "cashback up to", "win ",
        "pre-approved", "apply now", "loan of up to", "has been declined", "failed", "unsuccessful", "reversed",
    ]

    private static let debitWords = [
        "debited", "spent", "paid", "sent", "withdrawn", "withdrawal", "purchase", "purchased", "charged",
        "deducted", "debit", "txn of", "transaction of", "payment of", "used at", "used for", "dr.", " dr ",
        "transferred to", "trf to", "paid to",
    ]

    private static let creditWords = [
        "credited", "received", "deposited", "refund", "refunded", "cashback of", "cr.", " cr ", "added to",
        "credit of", "has been credited", "salary",
    ]

    private static let merchantPatterns: [NSRegularExpression] = [
        // UPI: "UPI/P2M/123456/SWIGGY" or "Info: UPI-1234-Zomato"
        #"upi[/\-][a-z0-9]+[/\-](?:[0-9]+[/\-])?([a-z][a-z0-9 .&'_-]{1,40}?)(?:[/\-]|\s|\.|$)"#,
        // "to VPA swiggy@icici" / "VPA zomato.payu@hdfc"
        #"vpa\s+([a-z0-9._-]{2,40})@"#,
        // "at AMAZON PAY on", "at SWIGGY via", "to Mr John Ref"
        #"\b(?:at|to|towards|for|@)\s+([A-Za-z0-9][A-Za-z0-9 .&'*_-]{1,40}?)(?=\s+(?:on|via|ref|refno|upi|using|from|avl|avbl|bal|dated|date|txn|trx|info|for)\b|\s*[.,;(]|\s*$)"#,
        // "Info: MERCHANT" / "Info:MERCHANT"
        #"info:?\s*([A-Za-z][A-Za-z0-9 .&'*_-]{1,40}?)(?=\s*[.,;]|\s+(?:avl|bal)|\s*$)"#,
    ].map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    private static let accountPattern = try! NSRegularExpression(
        pattern: #"(?:a/c|acct|account|ac|card)\s*(?:no\.?)?\s*(?:ending(?:\s+with)?|ending in)?\s*:?\s*([x*#]*\d{3,6})"#,
        options: [.caseInsensitive])

    private static let balancePattern = try! NSRegularExpression(
        pattern: #"(?:avl\.?\s*(?:bal|limit)|avbl\.?\s*(?:bal|limit)|available\s+(?:bal|balance|limit)|a/c\s*bal|bal(?:ance)?)\s*(?:is|:)?\s*(?:rs\.?|inr|₹)?\s*:?\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)"#,
        options: [.caseInsensitive])

    private static let datePattern = try! NSRegularExpression(
        pattern: #"\b(\d{1,2}[-/ ](?:\d{1,2}|[a-z]{3})[-/ ,]*\d{2,4}|\d{1,2}[a-z]{3}\d{2,4}|\d{4}-\d{2}-\d{2})\b"#,
        options: [.caseInsensitive])

    // MARK: API

    /// Returns `nil` when the message is not a completed transaction (OTP, reminders, promos…).
    static func parse(_ message: String, referenceDate: Date = .now) -> ParsedTransaction? {
        let text = message.replacingOccurrences(of: "\n", with: " ")
        let lower = text.lowercased()

        if ignorePatterns.contains(where: { lower.contains($0) }) { return nil }

        guard let amount = primaryAmount(in: text) else { return nil }

        var confidence = 0.4
        let kind: EntryKind
        if let k = detectKind(lower) {
            kind = k
            confidence += 0.25
        } else {
            kind = .debit
        }

        let merchant = extractMerchant(text)
        if merchant != nil { confidence += 0.25 }

        let account = firstCapture(accountPattern, in: text)
        if account != nil { confidence += 0.1 }

        let balance = firstCapture(balancePattern, in: text).flatMap(Money.parse)
        let date = firstCapture(datePattern, in: text).flatMap { parseDate($0, reference: referenceDate) }

        let category: SpendCategory
        if kind == .credit {
            category = .transfers
        } else if let m = merchant, let c = MerchantClassifier.classify(m) {
            category = c
        } else if let c = MerchantClassifier.classify(text) {
            category = c
        } else if lower.contains("atm") || lower.contains("withdrawn") {
            category = .other
        } else if lower.contains("upi") && merchant.map(looksLikePerson) == true {
            category = .transfers
        } else {
            category = .other
        }

        return ParsedTransaction(
            amount: amount, kind: kind, merchant: merchant, date: date, account: account,
            balance: balance, category: category, confidence: min(confidence, 1))
    }

    // MARK: Helpers

    /// First currency amount that is not a balance / limit figure.
    static func primaryAmount(in text: String) -> Double? {
        let ns = text as NSString
        let matches = amountPattern.matches(in: text, range: NSRange(location: 0, length: ns.length))
        for m in matches {
            let prefixStart = max(0, m.range.location - 28)
            let prefix = ns.substring(with: NSRange(location: prefixStart, length: m.range.location - prefixStart)).lowercased()
            if ["bal", "avl", "avbl", "available", "limit", "balance"].contains(where: { prefix.contains($0) }) {
                continue
            }
            if let value = Money.parse(ns.substring(with: m.range(at: 1))), value > 0 { return value }
        }
        return nil
    }

    static func detectKind(_ lower: String) -> EntryKind? {
        // "credit card" is a debit instrument, mask it before searching.
        let masked = lower
            .replacingOccurrences(of: "credit card", with: "cc")
            .replacingOccurrences(of: "debit card", with: "dc")
        func firstIndex(of words: [String]) -> String.Index? {
            words.compactMap { masked.range(of: $0)?.lowerBound }.min()
        }
        let d = firstIndex(of: debitWords)
        let c = firstIndex(of: creditWords)
        switch (d, c) {
        case let (d?, c?): return d <= c ? .debit : .credit
        case (_?, nil): return .debit
        case (nil, _?): return .credit
        default: return nil
        }
    }

    static func extractMerchant(_ text: String) -> String? {
        let ns = text as NSString
        for regex in merchantPatterns {
            for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                guard m.numberOfRanges > 1, m.range(at: 1).location != NSNotFound else { continue }
                let raw = ns.substring(with: m.range(at: 1))
                if let cleaned = cleanMerchant(raw) { return cleaned }
            }
        }
        return nil
    }

    private static let merchantStopWords: Set<String> = [
        "your", "you", "a/c", "ac", "account", "card", "rs", "inr", "upi", "the", "bank", "mobile", "beneficiary",
        "self", "linked", "xx", "no", "number", "credit", "debit", "wallet",
    ]

    static func cleanMerchant(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: CharacterSet(charactersIn: " .-_*/:,"))
        s = s.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        // Drop trailing reference numbers / VPA handles.
        s = s.replacingOccurrences(of: #"\s*[0-9]{4,}.*$"#, with: "", options: .regularExpression)
        if let at = s.firstIndex(of: "@") { s = String(s[..<at]) }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: " .-_*/:,"))
        let lower = s.lowercased()
        guard s.count >= 2,
              !merchantStopWords.contains(lower),
              !lower.hasPrefix("your "),
              !lower.hasPrefix("a/c"),
              lower.rangeOfCharacter(from: .letters) != nil
        else { return nil }
        // Title-case SHOUTY merchant names.
        if s == s.uppercased() { s = s.capitalized }
        return s
    }

    static func looksLikePerson(_ name: String) -> Bool {
        let words = name.split(separator: " ")
        return words.count >= 2 && words.count <= 4 && MerchantClassifier.classify(name) == nil
            && !name.lowercased().contains("pvt") && !name.lowercased().contains("ltd")
    }

    static func parseDate(_ raw: String, reference: Date) -> Date? {
        let formats = ["dd-MM-yy", "dd-MM-yyyy", "dd/MM/yy", "dd/MM/yyyy", "dd-MMM-yy", "dd-MMM-yyyy",
                       "dd MMM yy", "dd MMM yyyy", "ddMMMyy", "ddMMMyyyy", "yyyy-MM-dd", "dd MMM, yyyy", "d-M-yy"]
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        for format in formats {
            f.dateFormat = format
            if let d = f.date(from: raw) {
                // Reject absurd dates (OCR noise): keep within ~1 year past / 2 days future.
                let delta = d.timeIntervalSince(reference)
                if delta < 2 * 86_400, delta > -400 * 86_400 { return d }
            }
        }
        return nil
    }

    private static func firstCapture(_ regex: NSRegularExpression, in text: String) -> String? {
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges > 1, m.range(at: 1).location != NSNotFound else { return nil }
        return ns.substring(with: m.range(at: 1))
    }
}
