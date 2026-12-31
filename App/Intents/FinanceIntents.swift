import AppIntents
import Foundation
import SwiftData

/// Called by a Shortcuts personal automation whenever a bank/UPI SMS arrives.
/// Uses Apple Intelligence when available in the background (no MLX GPU); otherwise queues for foreground AI.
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

/// Check today's safe-to-spend limit from Siri or Shortcuts (pure deterministic Swift math).
struct SafeToSpendIntent: AppIntent {
    static let title: LocalizedStringResource = "Check Safe to Spend"
    static let description = IntentDescription("Tells you how much you can safely spend today to stay on track with your monthly budget.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let summary = SharedStore.container.mainContext.monthSummary()
        guard let daily = summary.dailySafeToSpend else {
            return .result(dialog: "No monthly budget limit is set yet. You've spent \(Money.format(summary.spent)) so far this month.")
        }
        if let remaining = summary.remaining, remaining < 0 {
            return .result(dialog: "You're \(Money.format(abs(remaining))) over budget this month with \(summary.daysLeft) day\(summary.daysLeft == 1 ? "" : "s") left.")
        }
        return .result(dialog: "You can safely spend \(Money.format(daily.rounded())) today. \(summary.daysLeft) day\(summary.daysLeft == 1 ? "" : "s") left in the month.")
    }
}

/// Check today's active Daily Pledge and streak from Siri or Shortcuts.
struct TodaysPledgeIntent: AppIntent {
    static let title: LocalizedStringResource = "Check Today's Pledge"
    static let description = IntentDescription("Reads your active daily spending pledge and current streak.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let state = PledgeState.load()
        let streakText = state.currentStreak > 0 ? " Your current streak is \(state.currentStreak) day\(state.currentStreak == 1 ? "" : "s")." : ""
        if let pledge = state.activePledge, pledge.status == .active {
            return .result(dialog: "Today's pledge is: \(pledge.title). \(pledge.reason)\(streakText)")
        }
        if let tip = AppSettings.todaysTip {
            return .result(dialog: "Today's tip is: \(tip).\(streakText)")
        }
        return .result(dialog: "No pledge is active yet today. Open Finance Planner to generate one.\(streakText)")
    }
}

/// Ask a natural-language spending question via Siri / Apple Intelligence using the 4-agent orchestrator.
struct AskFinanceIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Finance AI"
    static let description = IntentDescription("Answers a natural-language question about your spending using on-device AI agents and exact Swift math.")
    static let openAppWhenRun = false

    @Parameter(title: "Question")
    var question: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = SharedStore.container.mainContext
        let answer = await FinanceAgentOrchestrator.run(question: question, context: context)
        if let error = answer.error {
            return .result(dialog: "\(error)")
        }
        let spoken = answer.summaryText.isEmpty ? answer.headlineValue : answer.summaryText
        return .result(dialog: "\(spoken)")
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
            intent: SafeToSpendIntent(),
            phrases: [
                "How much can I spend today in \(.applicationName)",
                "Safe to spend in \(.applicationName)",
            ],
            shortTitle: "Safe to spend",
            systemImageName: "indianrupeesign.circle.fill"
        )
        AppShortcut(
            intent: TodaysPledgeIntent(),
            phrases: [
                "What is my pledge in \(.applicationName)",
                "Today's pledge in \(.applicationName)",
            ],
            shortTitle: "Today's pledge",
            systemImageName: "flame.fill"
        )
        AppShortcut(
            intent: AskFinanceIntent(),
            phrases: [
                "Ask \(.applicationName) about my spending",
                "Ask AI in \(.applicationName)",
            ],
            shortTitle: "Ask Finance AI",
            systemImageName: "sparkles"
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
