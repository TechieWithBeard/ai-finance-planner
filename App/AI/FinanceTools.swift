import Foundation
import FoundationModels
import SwiftData

/// Shared thread-safe recorder so the UI can show the exact agents, tools, and matched entries used for an answer.
@MainActor
final class AgentTraceRecorder {
    private(set) var steps: [String] = []
    private(set) var toolsUsed: [String] = []
    private(set) var matchedIDs: [UUID] = []

    func logStep(_ step: String) {
        if !steps.contains(step) { steps.append(step) }
    }

    func logTool(_ name: String, entryIDs: [UUID] = []) {
        if !toolsUsed.contains(name) { toolsUsed.append(name) }
        for id in entryIDs where !matchedIDs.contains(id) {
            matchedIDs.append(id)
        }
    }
}

/// Pure value-type snapshot of the user's ledger passed into `Tool` implementations
/// so tools run safely and deterministically off the main actor.
nonisolated struct LedgerSnapshot: Sendable {
    struct Row: Sendable {
        let id: UUID
        let amount: Double
        let kind: EntryKind
        let category: SpendCategory
        let merchant: String
        let note: String
        let date: Date
        var displayTitle: String { merchant.isEmpty ? category.title : merchant }
    }

    let rows: [Row]
    let goals: [GoalSnapshot]

    func filtered(timeframe: String, direction: String = "debit", calendar: Calendar = .current, now: Date = .now) -> [Row] {
        let interval: DateInterval? = switch timeframe {
        case "today": calendar.dateInterval(of: .day, for: now)
        case "this_week": calendar.dateInterval(of: .weekOfYear, for: now)
        case "this_month": calendar.dateInterval(of: .month, for: now)
        case "last_month":
            calendar.date(byAdding: .month, value: -1, to: now).flatMap { calendar.dateInterval(of: .month, for: $0) }
        default: nil
        }
        return rows.filter { r in
            if let interval, !interval.contains(r.date) { return false }
            if direction == "debit", r.kind != .debit { return false }
            if direction == "credit", r.kind != .credit { return false }
            return true
        }
    }
}

// MARK: - Tool 1: Category Breakdown (Exact Swift Math)

nonisolated struct SpendByCategoryTool: Tool {
    let name = "spend_by_category"
    let description = "Returns EVERY spending category ranked from highest to lowest total spend with exact amounts, counts, and percentage share. Use this for 'where is my least/most spending?' or category comparisons."

    let snapshot: LedgerSnapshot
    let recorder: AgentTraceRecorder

    @Generable
    struct Arguments {
        @Guide(description: "Time window: today, this_week, this_month, last_month, or all_time.", .anyOf(["today", "this_week", "this_month", "last_month", "all_time"]))
        var timeframe: String
    }

    func call(arguments: Arguments) async throws -> String {
        let items = snapshot.filtered(timeframe: arguments.timeframe, direction: "debit")
        let totalAll = items.reduce(0.0) { $0 + $1.amount }
        let grouped = Dictionary(grouping: items, by: \.category)
        let ranked = grouped
            .map { cat, list in (cat: cat, list: list, total: list.reduce(0.0) { $0 + $1.amount }) }
            .sorted { $0.total > $1.total }

        let ids = items.map(\.id)
        await MainActor.run { recorder.logTool(name, entryIDs: ids) }

        guard !ranked.isEmpty else { return "No expenses found for \(arguments.timeframe)." }
        let lines = ranked.map { entry in
            let pct = totalAll > 0 ? Int((entry.total / totalAll * 100).rounded()) : 0
            return "- \(entry.cat.title): \(Money.format(entry.total)) (\(pct)%, \(entry.list.count)x)"
        }
        let highest = ranked.first!
        let lowest = ranked.last!
        return """
        Timeframe: \(arguments.timeframe) | Total spent: \(Money.format(totalAll))
        Highest category: \(highest.cat.title) (\(Money.format(highest.total)))
        Lowest category: \(lowest.cat.title) (\(Money.format(lowest.total)))
        All categories:
        \(lines.joined(separator: "\n"))
        """
    }
}

// MARK: - Tool 2: Top & Bottom Merchants

nonisolated struct TopMerchantsTool: Tool {
    let name = "merchants_breakdown"
    let description = "Returns merchants ranked by total spend with their exact category, amount, and visit count. Use this to identify repeat habits or top/least merchants."

    let snapshot: LedgerSnapshot
    let recorder: AgentTraceRecorder

    @Generable
    struct Arguments {
        @Guide(description: "Time window: today, this_week, this_month, last_month, or all_time.", .anyOf(["today", "this_week", "this_month", "last_month", "all_time"]))
        var timeframe: String
    }

    func call(arguments: Arguments) async throws -> String {
        let items = snapshot.filtered(timeframe: arguments.timeframe, direction: "debit")
        let grouped = Dictionary(grouping: items, by: \.displayTitle)
        let ranked = grouped
            .map { name, list in (name: name, cat: list.first?.category.title ?? "Other", list: list, total: list.reduce(0.0) { $0 + $1.amount }) }
            .sorted { $0.total > $1.total }

        let topIDs = ranked.prefix(8).flatMap { $0.list.map(\.id) }
        await MainActor.run { recorder.logTool(name, entryIDs: topIDs) }

        guard !ranked.isEmpty else { return "No merchant transactions found for \(arguments.timeframe)." }
        let lines = ranked.prefix(12).map { m in
            "- \(m.name) [\(m.cat)]: \(Money.format(m.total)) (\(m.list.count)x)"
        }
        return "Merchants for \(arguments.timeframe) (highest to lowest):\n" + lines.joined(separator: "\n")
    }
}

// MARK: - Tool 3: Monthly Budget Summary

nonisolated struct MonthlySummaryTool: Tool {
    let name = "monthly_budget_summary"
    let description = "Returns the current month's exact spent, income, budget limit, remaining amount, days left, safe daily spend, and status."

    let snapshot: LedgerSnapshot
    let recorder: AgentTraceRecorder

    @Generable
    struct Arguments {
        @Guide(description: "Pass 'this_month' or 'last_month'.", .anyOf(["this_month", "last_month"]))
        var month: String
    }

    func call(arguments: Arguments) async throws -> String {
        let cal = Calendar.current
        let targetDate = arguments.month == "last_month"
            ? (cal.date(byAdding: .month, value: -1, to: .now) ?? .now)
            : .now
        let entrySnapshots = snapshot.rows.map { EntrySnapshot(amount: $0.amount, kind: $0.kind, category: $0.category, merchant: $0.merchant, date: $0.date) }
        let s = BudgetCalculator.summary(for: targetDate, entries: entrySnapshots, goals: snapshot.goals)

        await MainActor.run { recorder.logTool(name) }

        let statusLabel: String = switch s.status {
        case .noGoal: "No goal set"
        case .onTrack: "On track"
        case .caution: "Slow down"
        case .over: "Over budget"
        }
        var parts = [
            "Month: \(s.monthKey)",
            "Total spent: \(Money.format(s.spent))",
            "Total income: \(Money.format(s.income))",
            "Transactions: \(s.transactionCount)",
            "Projected spend: \(Money.format(s.projectedSpend.rounded()))",
            "Days left: \(s.daysLeft)",
            "Status: \(statusLabel)",
        ]
        if let goal = s.goal { parts.append("Budget limit: \(Money.format(goal))") }
        if let rem = s.remaining { parts.append("Remaining: \(Money.format(rem))") }
        if let safe = s.dailySafeToSpend { parts.append("Safe per day: \(Money.format(safe.rounded()))") }
        return parts.joined(separator: "\n")
    }
}

// MARK: - Tool 4: Time-of-Day Breakdown

nonisolated struct TimeOfDayTool: Tool {
    let name = "time_of_day_breakdown"
    let description = "Returns exact spending grouped by Morning (5 AM–12 PM), Afternoon (12–5 PM), Evening (5–10 PM), and Night (10 PM–5 AM). Excludes date-only SMS entries."

    let snapshot: LedgerSnapshot
    let recorder: AgentTraceRecorder

    @Generable
    struct Arguments {
        @Guide(description: "Always pass 'all_time' or 'this_month'.", .anyOf(["this_month", "all_time"]))
        var timeframe: String
    }

    func call(arguments: Arguments) async throws -> String {
        let entrySnapshots = snapshot.filtered(timeframe: arguments.timeframe, direction: "debit")
            .map { EntrySnapshot(amount: $0.amount, kind: $0.kind, category: $0.category, merchant: $0.merchant, date: $0.date) }
        let insights = InsightsCalculator.compute(entries: entrySnapshots, goals: snapshot.goals)

        await MainActor.run { recorder.logTool(name) }

        guard insights.hasEnoughTimeData else {
            return "Still learning daily rhythm: only \(insights.timedEntryCount) timestamped expenses found (need at least 5)."
        }
        let lines = insights.timeBuckets.map { b in
            "- \(b.bucket.title) (\(b.bucket.rangeLabel)): \(Money.format(b.total)) (\(b.count)x)"
        }
        let peak = insights.peakTime.map { "\($0.bucket.title) (\($0.bucket.rangeLabel)): \(Money.format($0.total))" } ?? "None"
        return "Peak window: \(peak)\n" + lines.joined(separator: "\n")
    }
}

// MARK: - Tool 5: Semantic Vector Search (NLEmbedding + vDSP)

nonisolated struct VectorSearchTool: Tool {
    let name = "vector_search_transactions"
    let description = "Searches transactions semantically using the local NLEmbedding + vDSP vector store. Best for fuzzy queries like 'coffee', 'snacks', 'ice cream', 'takeout', or a specific merchant/note."

    let snapshot: LedgerSnapshot
    let recorder: AgentTraceRecorder

    @Generable
    struct Arguments {
        @Guide(description: "Short keyword or fuzzy topic to search for (e.g. 'coffee', 'Zomato', 'gas', 'ice cream').")
        var query: String

        @Guide(description: "Time window: today, this_week, this_month, last_month, or all_time.", .anyOf(["today", "this_week", "this_month", "last_month", "all_time"]))
        var timeframe: String
    }

    func call(arguments: Arguments) async throws -> String {
        let q = arguments.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidates = snapshot.filtered(timeframe: arguments.timeframe, direction: "all")
        let candidateIDs = Set(candidates.map(\.id))

        let hitIDs = await MainActor.run { () -> Set<UUID> in
            let hits = LocalVectorStore.search(query: q, context: SharedStore.container.mainContext, minScore: 0.30, limit: 60)
            return Set(hits.map(\.entryID))
        }

        let qLower = q.lowercased()
        let matches = candidates.filter { r in
            (hitIDs.contains(r.id) && candidateIDs.contains(r.id))
                || r.merchant.localizedCaseInsensitiveContains(qLower)
                || r.note.localizedCaseInsensitiveContains(qLower)
                || r.category.title.localizedCaseInsensitiveContains(qLower)
        }

        let ids = matches.map(\.id)
        await MainActor.run { recorder.logTool(name, entryIDs: ids) }

        guard !matches.isEmpty else { return "No transactions matched '\(q)' in \(arguments.timeframe)." }
        let debitTotal = matches.filter { $0.kind == .debit }.reduce(0.0) { $0 + $1.amount }
        let lines = matches.prefix(15).map { r in
            let notePart = r.note.isEmpty ? "" : " (note: \(r.note))"
            return "- \(r.displayTitle) [\(r.category.title)]: \(Money.format(r.amount))\(notePart)"
        }
        return "Matched \(matches.count) transactions for '\(q)' (debit sum: \(Money.format(debitTotal))):\n" + lines.joined(separator: "\n")
    }
}
