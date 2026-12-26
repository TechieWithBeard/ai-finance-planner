import AppIntents
import Foundation
import SwiftData

/// Called by a Shortcuts personal automation whenever a bank/UPI SMS arrives.
/// Uses regex only so it is safe to run in the background without GPU access.
struct LogBankSMSIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Bank SMS"
    static let description = IntentDescription("Parses a bank or UPI SMS on device and logs the transaction to Finance Planner.")
    static let openAppWhenRun = false

    @Parameter(title: "SMS Message")
    var message: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = SharedStore.container.mainContext
        let outcome = try await Ingestor.ingestSMS(message, context: context, source: .sms)
        switch outcome {
        case .logged(let entry):
            let suffix = entry.needsReview ? " (flagged for review)" : ""
            return .result(dialog: "Logged \(Money.format(entry.amount)) at \(entry.displayTitle)\(suffix).")
        case .queuedForAI:
            return .result(dialog: "Saved SMS. It will be extracted with your on-device AI model when you open Finance Planner.")
        case .duplicate:
            return .result(dialog: "Already logged this message.")
        case .notATransaction:
            return .result(dialog: "Skipped — not a completed transaction.")
        }
    }
}

/// Quick Siri / Shortcuts expense logger.
struct LogExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Expense"
    static let description = IntentDescription("Adds a new expense to Finance Planner.")
    static let openAppWhenRun = false

    @Parameter(title: "Amount")
    var amount: Double

    @Parameter(title: "Merchant")
    var merchant: String

    @Parameter(title: "Category", default: "other")
    var category: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = SharedStore.container.mainContext
        let resolvedCategory: SpendCategory
        if category == "other" {
            resolvedCategory = await AIService.shared.classifyMerchant(merchant, allowGPU: false) ?? .other
        } else {
            resolvedCategory = SpendCategory(fuzzy: category)
        }
        let entry = LedgerEntry(
            amount: abs(amount),
            kind: .debit,
            category: resolvedCategory,
            merchant: merchant,
            source: .shortcut
        )
        context.insert(entry)
        try context.save()
        SharedStore.didChange()
        return .result(dialog: "Logged \(Money.format(abs(amount))) for \(entry.displayTitle).")
    }
}

/// Check current month spend from Siri or Shortcuts.
struct MonthSpendIntent: AppIntent {
    static let title: LocalizedStringResource = "Check Monthly Spend"
    static let description = IntentDescription("Tells you how much you have spent this month and what's left in your budget.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let summary = SharedStore.container.mainContext.monthSummary()
        if let remaining = summary.remaining {
            let statusText = remaining >= 0
                ? "\(Money.format(remaining)) left of your \(Money.format(summary.goal ?? 0)) goal."
                : "You're \(Money.format(abs(remaining))) over your goal."
            return .result(dialog: "You've spent \(Money.format(summary.spent)) this month. \(statusText)")
        }
        return .result(dialog: "You've spent \(Money.format(summary.spent)) this month across \(summary.transactionCount) transactions.")
    }
}

struct FinancePlannerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: MonthSpendIntent(),
            phrases: [
                "How much have I spent in \(.applicationName)",
                "Check my budget in \(.applicationName)",
            ],
            shortTitle: "Monthly spend",
            systemImageName: "chart.pie.fill"
        )
        AppShortcut(
            intent: LogExpenseIntent(),
            phrases: [
                "Log an expense in \(.applicationName)",
                "Add a spend in \(.applicationName)",
            ],
            shortTitle: "Log expense",
            systemImageName: "plus.circle.fill"
        )
    }
}
