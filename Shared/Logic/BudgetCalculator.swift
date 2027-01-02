import Foundation

nonisolated enum BudgetStatus: Sendable {
    case noGoal, onTrack, caution, over
}

nonisolated struct CategorySpend: Sendable, Identifiable, Hashable {
    var category: SpendCategory
    var spent: Double
    var limit: Double?
    var id: String { category.rawValue }
    var progress: Double { guard let limit, limit > 0 else { return 0 }; return spent / limit }
}

nonisolated struct MonthSummary: Sendable {
    var monthKey: String
    var monthStart: Date
    var spent: Double
    var income: Double
    var goal: Double?
    var categories: [CategorySpend]
    var daysInMonth: Int
    var dayOfMonth: Int
    var transactionCount: Int
    var todaySpent: Double

    var daysLeft: Int { max(daysInMonth - dayOfMonth + 1, 1) }
    var remaining: Double? { goal.map { $0 - spent } }
    var progress: Double { guard let goal, goal > 0 else { return 0 }; return spent / goal }

    /// How much can be spent per day for the rest of the month (including today) to stay on goal.
    var dailySafeToSpend: Double? {
        guard let remaining else { return nil }
        return max(remaining, 0) / Double(daysLeft)
    }

    /// Linear projection of month-end spend based on spend so far.
    var projectedSpend: Double {
        guard dayOfMonth > 0 else { return spent }
        return spent / Double(dayOfMonth) * Double(daysInMonth)
    }

    /// Fraction of the month elapsed, used to compare against spend progress.
    var timeProgress: Double { Double(dayOfMonth) / Double(daysInMonth) }

    var status: BudgetStatus {
        guard let goal, goal > 0 else { return .noGoal }
        if spent > goal { return .over }
        if progress > 0.85 || projectedSpend > goal * 1.05 { return .caution }
        return .onTrack
    }

    static func empty(for date: Date = .now) -> MonthSummary {
        MonthSummary(monthKey: MonthKey.key(for: date), monthStart: date, spent: 0, income: 0, goal: nil,
                     categories: [], daysInMonth: 30, dayOfMonth: 1, transactionCount: 0, todaySpent: 0)
    }
}

nonisolated enum BudgetCalculator {
    /// Resolves the goal for a month: exact month first, otherwise the latest earlier month (goals roll over).
    static func resolveGoals(for monthKey: String, goals: [GoalSnapshot]) -> [SpendCategory?: Double] {
        var result: [SpendCategory?: Double] = [:]
        let grouped = Dictionary(grouping: goals.filter { $0.monthKey <= monthKey }, by: \.category)
        for (category, list) in grouped {
            if let latest = list.max(by: { $0.monthKey < $1.monthKey }) {
                result[category] = latest.limit
            }
        }
        return result
    }

    static func summary(
        for date: Date,
        entries: [EntrySnapshot],
        goals: [GoalSnapshot],
        calendar: Calendar = .current,
        now: Date = .now
    ) -> MonthSummary {
        let key = MonthKey.key(for: date, calendar: calendar)
        let interval = calendar.dateInterval(of: .month, for: date)!
        let monthEntries = entries.filter { !$0.isExcluded && $0.date >= interval.start && $0.date < interval.end }
        let debits = monthEntries.filter { $0.kind == .debit }
        let spent = debits.reduce(0) { $0 + $1.amount }
        let income = monthEntries.filter { $0.kind == .credit }.reduce(0) { $0 + $1.amount }
        let resolved = resolveGoals(for: key, goals: goals)

        var byCategory: [SpendCategory: Double] = [:]
        for e in debits { byCategory[e.category, default: 0] += e.amount }
        // Include categories that have a limit even with zero spend.
        for case let (cat?, _) in resolved where byCategory[cat] == nil { byCategory[cat] = 0 }

        let categories: [CategorySpend] = byCategory
            .map { (cat, value) in
                CategorySpend(category: cat, spent: value, limit: resolved[cat])
            }
            .sorted { lhs, rhs in
                if lhs.spent == rhs.spent {
                    return lhs.category.title < rhs.category.title
                }
                return lhs.spent > rhs.spent
            }

        let daysInMonth = calendar.range(of: .day, in: .month, for: date)?.count ?? 30
        let isCurrentMonth = calendar.isDate(now, equalTo: date, toGranularity: .month)
        let isPast = interval.end <= now
        let dayOfMonth = isCurrentMonth ? calendar.component(.day, from: now) : (isPast ? daysInMonth : 1)
        let todaySpent = isCurrentMonth
            ? debits.filter { calendar.isDate($0.date, inSameDayAs: now) }.reduce(0) { $0 + $1.amount }
            : 0

        return MonthSummary(
            monthKey: key,
            monthStart: interval.start,
            spent: spent,
            income: income,
            goal: resolved[nil] ?? nil,
            categories: categories,
            daysInMonth: daysInMonth,
            dayOfMonth: dayOfMonth,
            transactionCount: monthEntries.count,
            todaySpent: todaySpent
        )
    }
}
