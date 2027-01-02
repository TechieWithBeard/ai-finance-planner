import Foundation
import SwiftUI

/// Second classification axis distinguishing *how essential or flexible* a spend is
/// inside any category (e.g., Electricity = Essential vs. Netflix / Gemini = Subscription
/// inside `Bills & Utilities`).
nonisolated enum SpendTier: String, Codable, CaseIterable, Identifiable, Sendable {
    case essential
    case subscription
    case discretionary
    case unclassified

    var id: String { rawValue }

    /// Categories where separating essential vs. optional/subscription spending genuinely helps.
    /// Fixed or pass-through categories (Fuel, Rent, Transfers) stay clean without tier clutter.
    static func supportsReview(for category: SpendCategory) -> Bool {
        switch category {
        case .fuel, .rent, .transfers:
            false
        default:
            true
        }
    }

    /// Tiers assignable by AI or user overrides for a given category.
    /// Avoids showing irrelevant options like "Subscription" inside Groceries or Fuel.
    static func assignableCases(for category: SpendCategory) -> [SpendTier] {
        switch category {
        case .bills, .entertainment, .education, .health, .other:
            [.essential, .subscription, .discretionary]
        case .groceries, .food, .shopping, .transport, .fuel, .rent, .travel, .transfers:
            [.essential, .discretionary]
        }
    }

    static func reviewSubtitle(for category: SpendCategory) -> String {
        switch category {
        case .bills:
            "Separate must-have utilities (electricity, broadband, mobile) from reviewable subscriptions (Netflix, Gemini)."
        case .entertainment:
            "Separate ongoing streaming or gaming subscriptions from one-off outings and tickets."
        case .education:
            "Separate essential tuition or courses from optional books, apps, or learning subscriptions."
        case .health:
            "Separate essential medical or pharmacy needs from ongoing wellness or gym plans."
        case .groceries:
            "Separate everyday staples from optional snack or convenience orders inside Groceries."
        case .food:
            "Separate regular meals from optional delivery or treat orders inside Food & Dining."
        case .shopping:
            "Separate practical replacements and needs from impulse or lifestyle buys inside Shopping."
        case .transport:
            "Separate regular work commutes from optional cab rides inside Transport."
        case .fuel:
            "Separate regular commute fuel from optional road-trip or weekend fill-ups."
        case .rent:
            "Mark core housing rent or maintenance vs. optional add-ons."
        case .travel:
            "Separate necessary work or family trips from optional leisure travel."
        case .transfers:
            "Separate fixed family or loan transfers from discretionary personal transfers."
        case .other:
            "Separate essential needs from reviewable subscriptions or optional spending inside Other."
        }
    }

    var title: String {
        switch self {
        case .essential: "Essential"
        case .subscription: "Subscription"
        case .discretionary: "Optional"
        case .unclassified: "Unclassified"
        }
    }

    var shortHint: String {
        switch self {
        case .essential: "Must-have"
        case .subscription: "Reviewable"
        case .discretionary: "Optional"
        case .unclassified: "Needs review"
        }
    }

    var symbol: String {
        switch self {
        case .essential: "bolt.shield.fill"
        case .subscription: "repeat.circle.fill"
        case .discretionary: "sparkles"
        case .unclassified: "questionmark.circle"
        }
    }

    var color: Color {
        switch self {
        case .essential: .blue
        case .subscription: .purple
        case .discretionary: .orange
        case .unclassified: .secondary
        }
    }

    init(fuzzy raw: String) {
        let lower = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = SpendTier(rawValue: lower) { self = exact; return }
        if lower.contains("essent") || lower.contains("util") || lower.contains("need") || lower.contains("must") {
            self = .essential
        } else if lower.contains("sub") || lower.contains("recurr") || lower.contains("stream") || lower.contains("plan") {
            self = .subscription
        } else if lower.contains("discret") || lower.contains("opt") || lower.contains("life") || lower.contains("want") {
            self = .discretionary
        } else {
            self = .unclassified
        }
    }
}

nonisolated struct MerchantClassification: Codable, Sendable, Equatable {
    var tier: SpendTier
    var sublabel: String
    var isUserOverride: Bool
}

/// Lightweight local persistence for merchant-level tier & sub-label classifications.
/// Stored in the App Group `UserDefaults` so zero SwiftData schema migration is required in Phase 1.
nonisolated enum MerchantClassificationStore {
    private static let key = "merchantClassifications_v1"

    static func normalizedKey(for merchant: String) -> String {
        merchant.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func loadAll() -> [String: MerchantClassification] {
        guard let data = AppSettings.defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([String: MerchantClassification].self, from: data) else {
            return [:]
        }
        return decoded
    }

    static func saveAll(_ map: [String: MerchantClassification]) {
        guard let data = try? JSONEncoder().encode(map) else { return }
        AppSettings.defaults.set(data, forKey: key)
    }

    static func classification(for merchant: String, in map: [String: MerchantClassification]? = nil) -> MerchantClassification? {
        let lookup = map ?? loadAll()
        return lookup[normalizedKey(for: merchant)]
    }

    /// Saves a user override — AI reviews will always respect this and never overwrite it.
    static func setUserOverride(merchant: String, tier: SpendTier, sublabel: String? = nil) {
        let k = normalizedKey(for: merchant)
        guard !k.isEmpty else { return }
        var map = loadAll()
        let existingLabel = map[k]?.sublabel ?? ""
        map[k] = MerchantClassification(
            tier: tier,
            sublabel: sublabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? existingLabel,
            isUserOverride: true
        )
        saveAll(map)
    }

    /// Saves AI-inferred tags only for merchants that do NOT already have a user override.
    static func applyAIClassifications(_ tags: [(merchant: String, tier: SpendTier, sublabel: String)]) {
        var map = loadAll()
        for tag in tags {
            let k = normalizedKey(for: tag.merchant)
            guard !k.isEmpty else { continue }
            if map[k]?.isUserOverride == true { continue }
            map[k] = MerchantClassification(
                tier: tag.tier,
                sublabel: tag.sublabel.trimmingCharacters(in: .whitespacesAndNewlines),
                isUserOverride: false
            )
        }
        saveAll(map)
    }
}
