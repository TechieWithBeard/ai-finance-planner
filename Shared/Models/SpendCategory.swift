import SwiftUI

/// Spending categories used across the app, widgets and AI extraction.
nonisolated enum SpendCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case food
    case groceries
    case shopping
    case transport
    case fuel
    case bills
    case rent
    case entertainment
    case health
    case travel
    case education
    case transfers
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .food: "Food & Dining"
        case .groceries: "Groceries"
        case .shopping: "Shopping"
        case .transport: "Transport"
        case .fuel: "Fuel"
        case .bills: "Bills & Utilities"
        case .rent: "Rent"
        case .entertainment: "Entertainment"
        case .health: "Health"
        case .travel: "Travel"
        case .education: "Education"
        case .transfers: "Transfers"
        case .other: "Other"
        }
    }

    var shortTitle: String {
        switch self {
        case .food: "Food"
        case .bills: "Bills"
        default: title
        }
    }

    var symbol: String {
        switch self {
        case .food: "fork.knife"
        case .groceries: "cart.fill"
        case .shopping: "bag.fill"
        case .transport: "car.fill"
        case .fuel: "fuelpump.fill"
        case .bills: "bolt.fill"
        case .rent: "house.fill"
        case .entertainment: "popcorn.fill"
        case .health: "cross.case.fill"
        case .travel: "airplane"
        case .education: "book.fill"
        case .transfers: "arrow.left.arrow.right"
        case .other: "square.grid.2x2.fill"
        }
    }

    var color: Color {
        switch self {
        case .food: .orange
        case .groceries: .green
        case .shopping: .pink
        case .transport: .blue
        case .fuel: .brown
        case .bills: .yellow
        case .rent: .indigo
        case .entertainment: .purple
        case .health: .red
        case .travel: .cyan
        case .education: .teal
        case .transfers: .gray
        case .other: .secondary
        }
    }

    /// Lenient initialiser used for LLM output ("Food & Dining", "groceries", "Utilities"...).
    init(fuzzy raw: String) {
        let s = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = SpendCategory(rawValue: s) { self = exact; return }
        if let match = SpendCategory.allCases.first(where: { $0.title.lowercased() == s }) { self = match; return }
        let aliases: [(String, SpendCategory)] = [
            ("dining", .food), ("restaurant", .food), ("food", .food), ("cafe", .food),
            ("grocer", .groceries), ("supermarket", .groceries),
            ("util", .bills), ("electric", .bills), ("bill", .bills), ("recharge", .bills),
            ("taxi", .transport), ("cab", .transport), ("transport", .transport),
            ("petrol", .fuel), ("fuel", .fuel), ("diesel", .fuel),
            ("medic", .health), ("pharma", .health), ("hospital", .health),
            ("movie", .entertainment), ("subscription", .entertainment),
            ("flight", .travel), ("hotel", .travel), ("travel", .travel),
            ("shop", .shopping), ("cloth", .shopping), ("electronics", .shopping),
            ("school", .education), ("course", .education), ("rent", .rent),
            ("transfer", .transfers),
        ]
        self = aliases.first(where: { s.contains($0.0) })?.1 ?? .other
    }
}

nonisolated enum EntryKind: String, Codable, CaseIterable, Sendable {
    case debit
    case credit

    var title: String { self == .debit ? "Expense" : "Income" }
}

nonisolated enum EntrySource: String, Codable, CaseIterable, Sendable {
    case manual
    case sms
    case receipt
    case shortcut

    var title: String {
        switch self {
        case .manual: "Manual"
        case .sms: "Bank SMS"
        case .receipt: "Bill scan"
        case .shortcut: "Siri / Shortcut"
        }
    }

    var symbol: String {
        switch self {
        case .manual: "hand.tap.fill"
        case .sms: "message.fill"
        case .receipt: "doc.text.viewfinder"
        case .shortcut: "wand.and.stars"
        }
    }
}
