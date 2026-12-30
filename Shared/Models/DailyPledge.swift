import Foundation

nonisolated enum PledgeKind: String, Codable, Sendable {
    case avoidMerchant
    case avoidCategory
    case underDailyLimit
}

nonisolated enum PledgeStatus: String, Codable, Sendable {
    case active
    case won
    case missed
}

nonisolated struct DailyPledge: Codable, Equatable, Sendable {
    var dateKey: String           // "yyyy-MM-dd"
    var title: String             // e.g. "No Zomato today"
    var reason: String            // e.g. "Zomato was ₹1,744 across 4 orders"
    var kind: PledgeKind
    var targetMerchant: String?
    var targetCategoryRaw: String?
    var targetLimit: Double?
    var status: PledgeStatus
    var actualSpend: Double?
    var praiseMessage: String?
    var engineUsed: String
}

nonisolated struct PledgeBadge: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let title: String
    let symbol: String
    let requiredWins: Int

    static let catalog: [PledgeBadge] = [
        PledgeBadge(id: "first", title: "First Win", symbol: "star.fill", requiredWins: 1),
        PledgeBadge(id: "spark3", title: "3-Day Spark", symbol: "flame.fill", requiredWins: 3),
        PledgeBadge(id: "week7", title: "7-Day Habit", symbol: "trophy.fill", requiredWins: 7),
        PledgeBadge(id: "fort14", title: "14-Day Pro", symbol: "crown.fill", requiredWins: 14),
        PledgeBadge(id: "month30", title: "30-Day Master", symbol: "medal.fill", requiredWins: 30),
    ]
}

nonisolated struct DayRecord: Codable, Equatable, Sendable {
    let dateKey: String
    let status: PledgeStatus
}

/// Persisted in App Group UserDefaults as JSON so both the app and WidgetKit read it with zero DB overhead.
nonisolated struct PledgeState: Codable, Equatable, Sendable {
    var activePledge: DailyPledge?
    var pendingCelebration: DailyPledge?   // yesterday's result waiting to be shown/praised
    var currentStreak: Int = 0
    var longestStreak: Int = 0
    var totalWins: Int = 0
    var xp: Int = 0
    var history: [DayRecord] = []          // newest-last, capped to 30 days
    var unlockedBadgeIDs: [String] = []

    static let storageKey = "dailyPledgeStateV1"

    var level: Int { (xp / 150) + 1 }
    var xpIntoLevel: Int { xp % 150 }
    var xpForNextLevel: Int { 150 }
    var levelProgress: Double { Double(xpIntoLevel) / Double(xpForNextLevel) }

    var levelTitle: String {
        switch level {
        case 1: "Mindful Starter"
        case 2: "Habit Builder"
        case 3: "Smart Saver"
        case 4: "Budget Pro"
        default: "Finance Master"
        }
    }

    var unlockedBadges: [PledgeBadge] {
        PledgeBadge.catalog.filter { unlockedBadgeIDs.contains($0.id) }
    }

    static func load() -> PledgeState {
        guard let data = AppSettings.defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(PledgeState.self, from: data) else {
            return PledgeState()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            AppSettings.defaults.set(data, forKey: Self.storageKey)
        }
    }
}
