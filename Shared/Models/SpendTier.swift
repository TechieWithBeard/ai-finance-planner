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

    /// Tiers assignable by AI or user overrides.
    static var assignableCases: [SpendTier] { [.essential, .subscription, .discretionary] }

    var title: String {
        switch self {
        case .essential: "Essential"
        case .subscription: "Subscription"
        case .discretionary: "Discretionary"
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
