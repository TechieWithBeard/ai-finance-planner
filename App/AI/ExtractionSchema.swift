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

    @Guide(description: "Transaction date as YYYY-MM-DD, or empty string if not present.")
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
    nonisolated func toParsed() -> ParsedTransaction? {
        guard isTransaction, amount.isFinite, amount > 0 else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let kind: EntryKind = direction == "credit" ? .credit : .debit
        let parsedDate = f.date(from: date).flatMap { d -> Date? in
            let delta = d.timeIntervalSinceNow
            return (delta < 2 * 86_400 && delta > -400 * 86_400) ? d : nil
        }
        let trimmedMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAccount = account.trimmingCharacters(in: .whitespacesAndNewlines)
        return ParsedTransaction(
            amount: amount,
            kind: kind,
            merchant: trimmedMerchant.isEmpty ? nil : trimmedMerchant,
            date: parsedDate,
            account: trimmedAccount.isEmpty ? nil : trimmedAccount,
            balance: (balance.isFinite && balance > 0) ? balance : nil,
            category: SpendCategory(fuzzy: category),
            confidence: 0.92)
    }
}
