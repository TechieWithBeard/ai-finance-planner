import Foundation

/// Structured transaction extracted from a bank/UPI SMS or bill/receipt by on-device AI.
nonisolated struct ParsedTransaction: Sendable, Equatable {
    var amount: Double
    var kind: EntryKind
    var merchant: String?
    var date: Date?
    var account: String?
    var balance: Double?
    var category: SpendCategory
    /// 0...1 — extraction confidence. Un-grounded amounts drop below review threshold and are flagged.
    var confidence: Double
}
