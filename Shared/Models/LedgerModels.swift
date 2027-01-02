import Foundation
import SwiftData

/// A single money movement (expense or income).
@Model
nonisolated final class LedgerEntry {
    var id: UUID = UUID()
    var amount: Double = 0
    var kindRaw: String = EntryKind.debit.rawValue
    var categoryRaw: String = SpendCategory.other.rawValue
    var merchant: String = ""
    var note: String = ""
    var date: Date = Date.now
    var sourceRaw: String = EntrySource.manual.rawValue
    var rawText: String?
    var accountHint: String?
    var needsReview: Bool = false
    var confidence: Double = 1
    var isExcluded: Bool = false
    var createdAt: Date = Date.now
    @Attribute(.externalStorage) var receiptImage: Data?

    init(
        amount: Double,
        kind: EntryKind = .debit,
        category: SpendCategory = .other,
        merchant: String = "",
        note: String = "",
        date: Date = .now,
        source: EntrySource = .manual,
        rawText: String? = nil,
        accountHint: String? = nil,
        needsReview: Bool = false,
        confidence: Double = 1,
        isExcluded: Bool = false,
        receiptImage: Data? = nil
    ) {
        self.amount = amount
        self.kindRaw = kind.rawValue
        self.categoryRaw = category.rawValue
        self.merchant = merchant
        self.note = note
        self.date = date
        self.sourceRaw = source.rawValue
        self.rawText = rawText
        self.accountHint = accountHint
        self.needsReview = needsReview
        self.confidence = confidence
        self.isExcluded = isExcluded
        self.receiptImage = receiptImage
    }

    var kind: EntryKind {
        get { EntryKind(rawValue: kindRaw) ?? .debit }
        set { kindRaw = newValue.rawValue }
    }

    var category: SpendCategory {
        get { SpendCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }

    var source: EntrySource {
        get { EntrySource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }

    var displayTitle: String { merchant.isEmpty ? category.title : merchant }

    var snapshot: EntrySnapshot {
        EntrySnapshot(amount: amount, kind: kind, category: category, merchant: merchant, date: date, isExcluded: isExcluded)
    }
}

/// A monthly spending limit. `categoryRaw == nil` means the overall monthly goal.
@Model
nonisolated final class BudgetGoal {
    var monthKey: String = MonthKey.current
    var categoryRaw: String?
    var limit: Double = 0
    var updatedAt: Date = Date.now

    init(monthKey: String, category: SpendCategory?, limit: Double) {
        self.monthKey = monthKey
        self.categoryRaw = category?.rawValue
        self.limit = limit
    }

    var category: SpendCategory? { categoryRaw.flatMap(SpendCategory.init(rawValue:)) }
}

/// Value type copy of an entry so pure logic (and tests) never touch SwiftData.
nonisolated struct EntrySnapshot: Sendable, Hashable {
    var amount: Double
    var kind: EntryKind
    var category: SpendCategory
    var merchant: String
    var date: Date
    var isExcluded: Bool = false
}

nonisolated struct GoalSnapshot: Sendable, Hashable {
    var monthKey: String
    var category: SpendCategory?
    var limit: Double
}

/// "yyyy-MM" keys used to bucket goals by month.
nonisolated enum MonthKey {
    static func key(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 2000, c.month ?? 1)
    }

    static var current: String { key(for: .now) }

    static func date(from key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: 1))
    }
}
