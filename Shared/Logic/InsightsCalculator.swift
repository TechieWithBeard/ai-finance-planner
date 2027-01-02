import Foundation

nonisolated enum TimeOfDayBucket: String, CaseIterable, Identifiable, Sendable {
    case morning
    case afternoon
    case evening
    case night

    var id: String { rawValue }

    var title: String {
        switch self {
        case .morning: "Morning"
        case .afternoon: "Afternoon"
        case .evening: "Evening"
        case .night: "Night"
        }
    }

    var rangeLabel: String {
        switch self {
        case .morning: "5 AM–12 PM"
        case .afternoon: "12–5 PM"
        case .evening: "5–10 PM"
        case .night: "10 PM–5 AM"
        }
    }

    var symbol: String {
        switch self {
        case .morning: "sunrise.fill"
        case .afternoon: "sun.max.fill"
        case .evening: "sunset.fill"
        case .night: "moon.stars.fill"
        }
    }

    static func bucket(for hour: Int) -> TimeOfDayBucket {
        switch hour {
        case 5..<12: .morning
        case 12..<17: .afternoon
        case 17..<22: .evening
        default: .night
        }
    }
}

nonisolated struct TimeSpend: Identifiable, Sendable {
    let bucket: TimeOfDayBucket
    let total: Double
    let count: Int
    var id: String { bucket.rawValue }
}

nonisolated struct MonthTrendPoint: Identifiable, Sendable {
    let monthKey: String
    let monthStart: Date
    let label: String
    let spent: Double
    let goal: Double?
    var id: String { monthKey }
}

nonisolated struct SpendRank: Identifiable, Sendable {
    let name: String
    let total: Double
    let count: Int
    let share: Double // 0...1
    let category: SpendCategory?
    var id: String { name }
}

nonisolated struct InsightsSnapshot: Sendable {
    let totalSpent: Double
    let debitCount: Int
    let timedEntryCount: Int
    let activeMonthCount: Int
    let timeBuckets: [TimeSpend]
    let monthlyTrend: [MonthTrendPoint]
    let topCategories: [SpendRank]
    let topMerchants: [SpendRank]
    let peakTime: TimeSpend?
    let peakTimeTopCategory: SpendCategory?

    static let minEntriesForInsights = 3
    static let minTimedForTimeChart = 5
    static let minMonthsForTrendChart = 2

    var hasEnoughOverallData: Bool { debitCount >= Self.minEntriesForInsights }
    var hasEnoughTimeData: Bool { timedEntryCount >= Self.minTimedForTimeChart }
    var hasEnoughMonthlyData: Bool { activeMonthCount >= Self.minMonthsForTrendChart }
}

/// Pure deterministic analytics engine. AI never calculates totals or rankings.
nonisolated enum InsightsCalculator {
    static func compute(
        entries: [EntrySnapshot],
        goals: [GoalSnapshot],
        calendar: Calendar = .current,
        now: Date = .now
    ) -> InsightsSnapshot {
        let debits = entries.filter { !$0.isExcluded && $0.kind == .debit && $0.amount > 0 }
        let totalSpent = debits.reduce(0.0) { $0 + $1.amount }

        // Time-of-day buckets (exclude exact 00:00:00 date-only SMS/receipt entries so Night isn't skewed).
        var bucketTotals: [TimeOfDayBucket: Double] = [:]
        var bucketCounts: [TimeOfDayBucket: Int] = [:]
        var bucketCatTotals: [TimeOfDayBucket: [SpendCategory: Double]] = [:]
        var timedCount = 0

        for e in debits {
            let comps = calendar.dateComponents([.hour, .minute, .second], from: e.date)
            if comps.hour == 0 && comps.minute == 0 && comps.second == 0 {
                continue
            }
            timedCount += 1
            let b = TimeOfDayBucket.bucket(for: comps.hour ?? 12)
            bucketTotals[b, default: 0] += e.amount
            bucketCounts[b, default: 0] += 1
            bucketCatTotals[b, default: [:]][e.category, default: 0] += e.amount
        }

        let timeBuckets = TimeOfDayBucket.allCases.map {
            TimeSpend(bucket: $0, total: bucketTotals[$0] ?? 0, count: bucketCounts[$0] ?? 0)
        }
        let peakTime = timeBuckets.filter { $0.total > 0 }.max { $0.total < $1.total }
        let peakTimeTopCategory: SpendCategory? = peakTime.flatMap { peak in
            bucketCatTotals[peak.bucket]?.max(by: { $0.value < $1.value })?.key
        }

        // Month-wise trend (last 6 months including current).
        let labelFmt = DateFormatter()
        labelFmt.dateFormat = "MMM"
        var trend: [MonthTrendPoint] = []
        var activeMonths = 0

        for offset in stride(from: -5, through: 0, by: 1) {
            guard let mDate = calendar.date(byAdding: .month, value: offset, to: now),
                  let interval = calendar.dateInterval(of: .month, for: mDate) else { continue }
            let key = MonthKey.key(for: mDate, calendar: calendar)
            let spent = debits.filter { $0.date >= interval.start && $0.date < interval.end }
                .reduce(0.0) { $0 + $1.amount }
            if spent > 0 { activeMonths += 1 }
            let resolvedGoal = BudgetCalculator.resolveGoals(for: key, goals: goals)[nil] ?? nil
            trend.append(MonthTrendPoint(
                monthKey: key,
                monthStart: interval.start,
                label: labelFmt.string(from: mDate),
                spent: spent,
                goal: resolvedGoal
            ))
        }

        // Top categories
        var catTotals: [SpendCategory: (Double, Int)] = [:]
        for e in debits {
            let cur = catTotals[e.category] ?? (0, 0)
            catTotals[e.category] = (cur.0 + e.amount, cur.1 + 1)
        }
        let topCategories: [SpendRank] = catTotals
            .map { cat, val in
                SpendRank(
                    name: cat.title,
                    total: val.0,
                    count: val.1,
                    share: totalSpent > 0 ? val.0 / totalSpent : 0,
                    category: cat
                )
            }
            .sorted { $0.total > $1.total }
            .prefix(5)
            .map { $0 }

        // Top merchants
        var merchantTotals: [String: (Double, Int, SpendCategory)] = [:]
        for e in debits {
            let name = e.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let cur = merchantTotals[name] ?? (0, 0, e.category)
            merchantTotals[name] = (cur.0 + e.amount, cur.1 + 1, cur.2)
        }
        let topMerchants: [SpendRank] = merchantTotals
            .map { name, val in
                SpendRank(
                    name: name,
                    total: val.0,
                    count: val.1,
                    share: totalSpent > 0 ? val.0 / totalSpent : 0,
                    category: val.2
                )
            }
            .sorted { $0.total > $1.total }
            .prefix(5)
            .map { $0 }

        return InsightsSnapshot(
            totalSpent: totalSpent,
            debitCount: debits.count,
            timedEntryCount: timedCount,
            activeMonthCount: activeMonths,
            timeBuckets: timeBuckets,
            monthlyTrend: trend,
            topCategories: topCategories,
            topMerchants: topMerchants,
            peakTime: peakTime,
            peakTimeTopCategory: peakTimeTopCategory
        )
    }
}
