import Foundation
import os
import SwiftData
import WidgetKit

/// SwiftData container stored in the App Group so the app, App Intents and widgets share one database.
nonisolated enum SharedStore {
    static let appGroup = "group.com.techiewithbeard.financeplanner"
    static let schema = Schema([LedgerEntry.self, BudgetGoal.self, TransactionEmbedding.self])
    private static let logger = Logger(subsystem: "com.techiewithbeard.financeplanner", category: "store")

    static let container: ModelContainer = makeContainer()

    private static func makeContainer() -> ModelContainer {
        let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
        if let groupURL {
            applyFileProtection(at: groupURL)
        }
        let config = ModelConfiguration(
            "FinancePlanner",
            schema: schema,
            groupContainer: groupURL != nil ? .identifier(appGroup) : .none
        )
        do {
            return try ModelContainer(
                for: schema,
                migrationPlan: FinanceMigrationPlan.self,
                configurations: config
            )
        } catch {
            logger.error("Persistent store failed to open; falling back to in-memory store.")
            let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            if let fallback = try? ModelContainer(for: schema, configurations: memory) {
                return fallback
            }
            fatalError("Failed to create even an in-memory SwiftData ModelContainer.")
        }
    }

    private static func applyFileProtection(at directoryURL: URL) {
        let fm = FileManager.default
        try? fm.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: directoryURL.path)
        let dbSupport = directoryURL.appendingPathComponent("Library/Application Support", isDirectory: true)
        if fm.fileExists(atPath: dbSupport.path) {
            try? fm.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: dbSupport.path)
        }
    }

    /// Minimizes lingering raw bank SMS PII in the shared App Group container.
    /// Keeps `rawText` for 24h so duplicate Shortcuts triggers are still caught, then clears it on confirmed entries.
    static func pruneOldRawTexts(context: ModelContext, olderThan seconds: TimeInterval = 86_400) {
        let cutoff = Date.now.addingTimeInterval(-seconds)
        let descriptor = FetchDescriptor<LedgerEntry>(
            predicate: #Predicate { $0.rawText != nil && !$0.needsReview && $0.createdAt < cutoff }
        )
        guard let old = try? context.fetch(descriptor), !old.isEmpty else { return }
        for entry in old {
            entry.rawText = nil
        }
        do {
            try context.save()
        } catch {
            logger.error("Failed to save after pruning expired rawText records.")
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
        guard let interval = calendar.dateInterval(of: .month, for: date) else {
            return .empty(for: date)
        }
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
