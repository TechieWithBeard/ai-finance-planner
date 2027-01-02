import Foundation

/// Pure deterministic evaluator for daily pledges, streaks, XP, and badges.
/// Never relies on the LLM to decide whether a user kept their pledge.
nonisolated enum PledgeEngine {
    static func dateKey(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1)
    }

    /// Evaluates the active pledge if its date is before today, updating streak, XP, history, and badges.
    /// Returns true if state changed and should be saved.
    static func evaluateIfDue(
        state: inout PledgeState,
        entries: [EntrySnapshot],
        calendar: Calendar = .current,
        now: Date = .now
    ) -> Bool {
        let today = dateKey(for: now, calendar: calendar)
        guard var pledge = state.activePledge, pledge.status == .active else { return false }
        guard pledge.dateKey < today else { return false }

        // Gather all debit entries from that pledge's calendar day.
        let dayEntries = entries.filter {
            !$0.isExcluded && $0.kind == .debit && dateKey(for: $0.date, calendar: calendar) == pledge.dateKey
        }

        let (won, actualSpend): (Bool, Double) = {
            switch pledge.kind {
            case .avoidMerchant:
                let target = (pledge.targetMerchant ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let hits = dayEntries.filter {
                    !target.isEmpty && $0.merchant.lowercased().contains(target)
                }
                let sum = hits.reduce(0.0) { $0 + $1.amount }
                return (hits.isEmpty, sum)
            case .avoidCategory:
                let targetRaw = pledge.targetCategoryRaw ?? ""
                let hits = dayEntries.filter { $0.category.rawValue == targetRaw }
                let sum = hits.reduce(0.0) { $0 + $1.amount }
                return (hits.isEmpty, sum)
            case .underDailyLimit:
                let limit = pledge.targetLimit ?? 0
                let sum = dayEntries.reduce(0.0) { $0 + $1.amount }
                return (sum <= limit, sum)
            }
        }()

        pledge.actualSpend = actualSpend
        pledge.status = won ? .won : .missed

        if won {
            state.currentStreak += 1
            state.longestStreak = max(state.longestStreak, state.currentStreak)
            state.totalWins += 1
            let bonus = min(state.currentStreak * 10, 50)
            state.xp += 50 + bonus
            pledge.praiseMessage = praiseCopy(for: pledge, streak: state.currentStreak)
            for badge in PledgeBadge.catalog where state.totalWins >= badge.requiredWins {
                if !state.unlockedBadgeIDs.contains(badge.id) {
                    state.unlockedBadgeIDs.append(badge.id)
                }
            }
        } else {
            state.currentStreak = 0
            pledge.praiseMessage = "Fresh start today! You kept \(state.totalWins) pledges so far—ready for a new win?"
        }

        // Record in 30-day rolling history.
        state.history.removeAll { $0.dateKey == pledge.dateKey }
        state.history.append(DayRecord(dateKey: pledge.dateKey, status: pledge.status))
        if state.history.count > 30 {
            state.history = Array(state.history.suffix(30))
        }

        state.pendingCelebration = pledge
        state.activePledge = nil
        return true
    }

    /// Returns the last 7 day statuses (oldest → newest) for the habit dot strip.
    static func last7Days(state: PledgeState, calendar: Calendar = .current, now: Date = .now) -> [(label: String, status: PledgeStatus?)] {
        let dayFmt = DateFormatter()
        dayFmt.dateFormat = "E"
        let lookup = Dictionary(uniqueKeysWithValues: state.history.map { ($0.dateKey, $0.status) })
        return (0..<7).reversed().compactMap { offset -> (String, PledgeStatus?)? in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: now) else { return nil }
            let key = dateKey(for: date, calendar: calendar)
            let letter = String(dayFmt.string(from: date).prefix(1))
            let status = lookup[key] ?? (state.activePledge?.dateKey == key ? .active : nil)
            return (letter, status)
        }
    }

    private static func praiseCopy(for pledge: DailyPledge, streak: Int) -> String {
        switch streak {
        case 1:
            return "Awesome! You crushed “\(pledge.title)” — your first win is locked in!"
        case 2...6:
            return "Streak on fire! \(streak) days strong after keeping “\(pledge.title)”."
        default:
            return "Unstoppable! \(streak)-day habit streak — you kept “\(pledge.title)”!"
        }
    }
}
