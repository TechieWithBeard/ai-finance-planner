import Foundation
import FoundationModels

#if canImport(MLXFoundationModels)
import MLXFoundationModels
#endif

@Generable(description: "Classification of one merchant inside a spending category.")
nonisolated struct CategoryMerchantTag {
    @Guide(description: "Exact merchant name copied verbatim from the provided list.")
    var merchant: String

    @Guide(description: "Nature of this spend: essential (must-have utility like electricity, water, gas, broadband, rent, fuel, health), subscription (optional recurring service like Netflix, Spotify, Google Play, Gemini, cloud plans), or discretionary (optional one-off or lifestyle spend).", .anyOf(["essential", "subscription", "discretionary"]))
    var tier: String

    @Guide(description: "Short 1–2 word sub-label (e.g. 'Electricity', 'Broadband', 'Streaming', 'AI Tool', 'Coffee', 'Groceries').")
    var sublabel: String
}

@Generable(description: "AI review breaking down merchants inside a single spending category into essential, subscription, or discretionary.")
nonisolated struct CategoryReviewOutput {
    @Guide(description: "One crisp headline summarizing what drives spending inside this category (max 14 words).")
    var headline: String

    @Guide(description: "One entry for EVERY merchant listed in the prompt.")
    var items: [CategoryMerchantTag]

    @Guide(description: "0 to 2 short, practical review tips targeting ONLY subscription or discretionary items. Never tell the user to cut essential utilities like electricity, water, gas, or rent.")
    var tips: [CoachTip]
}

struct CategoryReviewResult: Sendable {
    let headline: String?
    let tips: [CoachTip]
    let engineUsed: String
    let error: String?
}

struct CategoryMerchantSummary: Identifiable, Sendable {
    let merchant: String
    let total: Double
    let count: Int
    var tier: SpendTier
    var sublabel: String
    var isUserOverride: Bool
    var id: String { merchant.lowercased() }
}

/// Deterministic category aggregator + on-device AI reviewer that separates
/// essential utilities (e.g. electricity bill) from optional subscriptions (e.g. Netflix, Gemini)
/// inside any single `SpendCategory`.
enum CategoryReviewer {
    private static let instructions = """
        You review spending inside a single category for an Indian personal finance app.
        Strict rules:
        - Classify EVERY merchant in the list into:
          • essential: must-have utilities/needs (electricity, BESCOM, water, gas, LPG, broadband, Jio/Airtel mobile plan, rent, fuel, hospital, pharmacy, school fees)
          • subscription: optional recurring services (Netflix, Prime, Hotstar, Spotify, YouTube, Google Play, Gemini, OpenAI, iCloud, gym, software)
          • discretionary: optional lifestyle/one-off spending (cafes, food delivery, shopping, gaming, gadgets)
        - Give each merchant a short 1–2 word sublabel (e.g. 'Electricity', 'Streaming', 'AI Tool', 'Mobile Plan', 'Food Delivery').
        - Copy merchant names EXACTLY as provided.
        - Tips may ONLY target subscription or discretionary items. NEVER suggest cutting electricity, water, gas, rent, or essential bills.
        - Cite ONLY exact numbers from the provided list; never invent or calculate totals.
        """

    /// Pure deterministic merchant aggregation inside `category` merged with saved classifications.
    static func summarize(
        category: SpendCategory,
        entries: [EntrySnapshot],
        classifications: [String: MerchantClassification]? = nil
    ) -> [CategoryMerchantSummary] {
        let map = classifications ?? MerchantClassificationStore.loadAll()
        let filtered = entries.filter { !$0.isExcluded && $0.kind == .debit && $0.category == category && $0.amount > 0 }
        let grouped = Dictionary(grouping: filtered) { e in
            let m = e.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            return m.isEmpty ? "Unnamed \(category.shortTitle)" : m
        }
        return grouped.map { name, list in
            let sum = list.reduce(0.0) { $0 + $1.amount }
            let info = MerchantClassificationStore.classification(for: name, in: map)
            return CategoryMerchantSummary(
                merchant: name,
                total: sum,
                count: list.count,
                tier: info?.tier ?? .unclassified,
                sublabel: info?.sublabel ?? "",
                isUserOverride: info?.isUserOverride ?? false
            )
        }
        .sorted { $0.total > $1.total }
    }

    /// Runs pure-Swift totals grouped by `SpendTier`.
    static func tierTotals(from merchants: [CategoryMerchantSummary]) -> [(tier: SpendTier, total: Double)] {
        var totals: [SpendTier: Double] = [:]
        for m in merchants {
            totals[m.tier, default: 0] += m.total
        }
        return [SpendTier.essential, .subscription, .discretionary, .unclassified]
            .compactMap { tier in
                guard let val = totals[tier], val > 0 else { return nil }
                return (tier, val)
            }
    }

    static func review(
        category: SpendCategory,
        merchants: [CategoryMerchantSummary]
    ) async -> CategoryReviewResult {
        guard !merchants.isEmpty else {
            return CategoryReviewResult(headline: nil, tips: [], engineUsed: "—", error: "No expenses in this category yet.")
        }

        let engine = await AIService.shared.resolveEngine()
        guard engine != .unavailable else {
            return CategoryReviewResult(
                headline: nil,
                tips: [],
                engineUsed: engine.title,
                error: "Enable Apple Intelligence or download an MLX model in Settings to run AI review."
            )
        }

        let listText = merchants.prefix(15).map { m in
            let overrideNote = m.isUserOverride ? " [user-confirmed: \(m.tier.title)]" : ""
            return "- \(m.merchant): \(Money.format(m.total)) (\(m.count)x)\(overrideNote)"
        }.joined(separator: "\n")

        let allowedTiers = SpendTier.assignableCases(for: category)
        let allowedText = allowedTiers.map(\.rawValue).joined(separator: ", ")
        let categoryTotal = merchants.reduce(0.0) { $0 + $1.total }
        let prompt = """
            Category: \(category.title)
            Allowed tiers for this category: \(allowedText)
            Verified total: \(Money.format(categoryTotal))
            Merchants:
            \(listText)
            Classify every merchant using ONLY the allowed tiers and provide a crisp headline plus 0–2 review tips (ONLY for subscription or discretionary items).
            """

        do {
            let options = GenerationOptions(sampling: .greedy, temperature: 0)
            let output: CategoryReviewOutput
            switch engine {
            case .apple:
                let session = LanguageModelSession(model: SystemLanguageModel(useCase: .general), instructions: instructions)
                output = try await session.respond(to: prompt, generating: CategoryReviewOutput.self, options: options).content
            case .mlx(let id):
                #if canImport(MLXFoundationModels)
                let session = LanguageModelSession(model: AIService.shared.mlxModel(for: id), instructions: instructions)
                output = try await session.respond(to: prompt, generating: CategoryReviewOutput.self, options: options).content
                #else
                throw AIService.AIError.mlxUnavailable
                #endif
            case .unavailable:
                throw AIService.AIError.noModelReady
            }

            let tags = output.items.map { item -> (merchant: String, tier: SpendTier, sublabel: String) in
                let rawTier = SpendTier(fuzzy: item.tier)
                // Clamp AI output to this category's valid tiers (e.g., never mark Blinkit as "Subscription").
                let safeTier = allowedTiers.contains(rawTier) ? rawTier : .discretionary
                return (merchant: item.merchant, tier: safeTier, sublabel: item.sublabel)
            }
            MerchantClassificationStore.applyAIClassifications(tags)

            return CategoryReviewResult(
                headline: output.headline,
                tips: output.tips,
                engineUsed: engine.title,
                error: nil
            )
        } catch {
            return CategoryReviewResult(headline: nil, tips: [], engineUsed: engine.title, error: error.localizedDescription)
        }
    }
}
