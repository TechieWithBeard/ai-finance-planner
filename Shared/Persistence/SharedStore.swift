import Foundation
import SwiftData
import WidgetKit

/// SwiftData container stored in the App Group so the app, App Intents and widgets share one database.
nonisolated enum SharedStore {
    static let appGroup = "group.com.techiewithbeard.financeplanner"
    static let schema = Schema([LedgerEntry.self, BudgetGoal.self, TransactionEmbedding.self])

    static let container: ModelContainer = makeContainer()

    private static func makeContainer() -> ModelContainer {
        let hasGroup = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) != nil
        let config = ModelConfiguration(
            "FinancePlanner",
            schema: schema,
            groupContainer: hasGroup ? .identifier(appGroup) : .none
        )
        do {
            return try ModelContainer(for: schema, configurations: config)
        } catch {
            // Last resort so the app/widget never crashes on launch.
            let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            return try! ModelContainer(for: schema, configurations: memory)
        }
    }

    /// Call after any write so widgets refresh immediately.
    static func didChange() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}

nonisolated extension ModelContext {
    /// Fetches entry snapshots in `[start, end)`.
    func entries(from start: Date, to end: Date) -> [LedgerEntry] {
        let descriptor = FetchDescriptor<LedgerEntry>(
            predicate: #Predicate { $0.date >= start && $0.date < end },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        return (try? fetch(descriptor)) ?? []
    }

    func allGoalSnapshots() -> [GoalSnapshot] {
        let goals = (try? fetch(FetchDescriptor<BudgetGoal>())) ?? []
        return goals.map { GoalSnapshot(monthKey: $0.monthKey, category: $0.category, limit: $0.limit) }
    }

    /// Builds the summary for the month containing `date`.
    func monthSummary(for date: Date = .now, calendar: Calendar = .current) -> MonthSummary {
        let interval = calendar.dateInterval(of: .month, for: date)!
        let entries = entries(from: interval.start, to: interval.end).map(\.snapshot)
        return BudgetCalculator.summary(for: date, entries: entries, goals: allGoalSnapshots(), calendar: calendar)
    }

    /// Creates or updates a goal for a month (category nil = overall).
    func setGoal(_ limit: Double, category: SpendCategory?, monthKey: String) {
        let raw = category?.rawValue
        let descriptor = FetchDescriptor<BudgetGoal>(predicate: #Predicate { $0.monthKey == monthKey })
        let existing = ((try? fetch(descriptor)) ?? []).first { $0.categoryRaw == raw }
        if let existing {
            if limit <= 0 { delete(existing) } else { existing.limit = limit; existing.updatedAt = .now }
        } else if limit > 0 {
            insert(BudgetGoal(monthKey: monthKey, category: category, limit: limit))
        }
    }
}
