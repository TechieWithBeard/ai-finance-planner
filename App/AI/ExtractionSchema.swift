import Foundation
import FoundationModels

/// Schema the on-device LLM must fill. Used with both Apple's model and MLX models via
/// `LanguageModelSession(model:)`, so output is grammar-constrained to valid values.
@Generable(description: "A single financial transaction extracted from a bank SMS or a bill/receipt.")
nonisolated struct ExtractedTransaction {
    @Guide(description: "True for any completed payment, sent money, debit, spend, purchase, credit, or receipt—including multiline bank alerts like 'Sent Rs.X From A/C ... To ...'. Security footers like 'Not You? Call ...' or 'SMS BLOCK UPI' are normal on real transactions and still mean true. False ONLY for OTPs, upcoming bill reminders, marketing offers, or failed/declined transactions.")
    var isTransaction: Bool

    @Guide(description: "The final total amount actually paid or received, as a plain number without currency symbols or commas. For bills use the grand total / net payable, not subtotal or tax.")
    var amount: Double

    @Guide(description: "debit if money left the user's account, credit if money came in.", .anyOf(["debit", "credit"]))
    var direction: String

    @Guide(description: "Short merchant, shop or payee name in Title Case, e.g. 'Swiggy', 'Reliance Fresh'. Empty string if unknown.")
    var merchant: String

    @Guide(description: "Best spending category.", .anyOf(SpendCategory.allCases.map(\.rawValue)))
    var category: String

    @Guide(description: "Exact transaction date from the text converted to YYYY-MM-DD. Indian bank SMS use DD/MM/YY or DD-MM-YY (day first, e.g. 26/12/26 -> 2026-12-26, 05/12/26 -> 2026-12-05). Never guess or invent today's date; return empty string if no date appears in the text.")
    var date: String

    @Guide(description: "Masked account or card hint such as XX1234, or empty string if not present.")
    var account: String

    @Guide(description: "Available balance or credit limit as a plain number if present, otherwise 0.")
    var balance: Double
}

@Generable(description: "Predicted spending category for a merchant or transaction description.")
nonisolated struct CategoryPrediction {
    @Guide(description: "Best spending category.", .anyOf(SpendCategory.allCases.map(\.rawValue)))
    var category: String
}

nonisolated enum ExtractionInput: Sendable {
    case sms(String)
    case receipt(lines: [String])

    var prompt: String {
        switch self {
        case .sms(let text):
            "Extract the transaction from this bank/UPI SMS:\n\"\"\"\n\(text)\n\"\"\""
        case .receipt(let lines):
            // Keep the prompt small for 0.6B–2B models: receipts can be long.
            "Extract the purchase from this OCR text of a bill/receipt (lines top to bottom):\n\"\"\"\n\(lines.prefix(80).joined(separator: "\n"))\n\"\"\""
        }
    }

    var rawText: String {
        switch self {
        case .sms(let text): text
        case .receipt(let lines): lines.joined(separator: "\n")
        }
    }
}

/// Final outcome returned by the on-device AI engine.
nonisolated struct ExtractionResult: Sendable {
    var parsed: ParsedTransaction?
    var engineUsed: String
    var latency: TimeInterval
    var aiError: String?
}

extension ExtractedTransaction {
    nonisolated func toParsed(sourceText: String? = nil, referenceDate: Date = .now, calendar: Calendar = .current) -> ParsedTransaction? {
        guard isTransaction, amount.isFinite, amount > 0 else { return nil }
        // Deterministic guard: reject future scheduled/mandate debit alerts even if the LLM slips.
        if let sourceText, Self.isFutureOrReminderText(sourceText) {
            return nil
        }
        let kind: EntryKind = direction == "credit" ? .credit : .debit
        let parsedDate = Self.parseDateString(date, referenceDate: referenceDate, calendar: calendar)
        // A completed transaction cannot be dated strictly after today.
        if let parsedDate, calendar.startOfDay(for: parsedDate) > calendar.startOfDay(for: referenceDate) {
            return nil
        }
        let trimmedMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAccount = account.trimmingCharacters(in: .whitespacesAndNewlines)
        let grounded: Bool = {
            guard let sourceText, !sourceText.isEmpty else { return true }
            return Self.isAmountGrounded(amount: amount, in: sourceText)
        }()
        return ParsedTransaction(
            amount: amount,
            kind: kind,
            merchant: trimmedMerchant.isEmpty ? nil : trimmedMerchant,
            date: parsedDate,
            account: trimmedAccount.isEmpty ? nil : trimmedAccount,
            balance: (balance.isFinite && balance > 0) ? balance : nil,
            category: SpendCategory(fuzzy: category),
            confidence: grounded ? 0.92 : 0.45)
    }

    /// Detects upcoming/scheduled/mandate debit alerts (e.g. "INR 299 will be debited on 03/01/2027").
    nonisolated static func isFutureOrReminderText(_ rawText: String) -> Bool {
        let lower = rawText.lowercased()
        let futurePhrases = [
            "will be debited",
            "will be charged",
            "will be deducted",
            "will be auto-debited",
            "will be auto debited",
            "to be debited",
            "scheduled debit",
            "scheduled for",
            "upcoming debit",
            "upcoming payment",
            "is due on",
            "bill is due",
            "payment due",
            "e-mandate",
            "standing instruction",
            "mandate alert",
        ]
        return futurePhrases.contains { lower.contains($0) }
    }

    /// Deterministic source-number grounding check to defend against LLM hallucination or prompt injection.
    /// Confirms the extracted amount actually appears inside the source SMS/OCR text (ignoring commas/currency symbols).
    nonisolated static func isAmountGrounded(amount: Double, in sourceText: String) -> Bool {
        guard amount.isFinite, amount > 0 else { return false }
        let normalizedSource = sourceText.replacingOccurrences(of: ",", with: "")
        let pattern = "\\d+(?:\\.\\d{1,2})?"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return true }
        let range = NSRange(normalizedSource.startIndex..., in: normalizedSource)
        let matches = regex.matches(in: normalizedSource, range: range)
        for match in matches {
            guard let swiftRange = Range(match.range, in: normalizedSource),
                  let candidate = Double(normalizedSource[swiftRange]) else { continue }
            if abs(candidate - amount) < 0.01 {
                return true
            }
        }
        return false
    }

    /// Parses YYYY-MM-DD and common Indian bank SMS date formats (day-first).
    nonisolated static func parseDateString(_ raw: String, referenceDate: Date = .now, calendar: Calendar = .current) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let formats = [
            "yyyy-MM-dd",
            "dd/MM/yyyy", "dd/MM/yy",
            "dd-MM-yyyy", "dd-MM-yy",
            "dd-MMM-yyyy", "dd-MMM-yy",
            "dd MMM yyyy", "dd MMM yy",
        ]
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        for fmt in formats {
            f.dateFormat = fmt
            if let d = f.date(from: trimmed) {
                let delta = d.timeIntervalSince(referenceDate)
                if delta < 30 * 86_400 && delta > -400 * 86_400 {
                    return d
                }
            }
        }
        return nil
    }
}
