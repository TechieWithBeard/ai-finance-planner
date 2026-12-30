import Foundation
import FoundationModels

#if canImport(MLXFoundationModels)
import MLXFoundationModels
#endif

@Generable(description: "One actionable savings suggestion with its exact data-backed justification.")
nonisolated struct CoachTip {
    @Guide(description: "One short, specific, actionable suggestion (max 16 words).")
    var suggestion: String

    @Guide(description: "Short justification explaining WHY this tip matters using ONLY the exact verified numbers from the provided stats.")
    var why: String
}

@Generable(description: "Concise, practical personal finance coaching based on verified spending stats.")
nonisolated struct SpendingCoachAdvice {
    @Guide(description: "One short encouraging headline summarizing the user's spending pattern (max 12 words).")
    var headline: String

    @Guide(description: "1 to 3 short, specific, actionable suggestions—ONLY as many as genuinely supported by the provided actionable items. Never invent filler tips.")
    var tips: [CoachTip]
}

struct CoachResult: Sendable {
    let advice: SpendingCoachAdvice?
    let engineUsed: String
    let error: String?
}

/// Generates personalized savings tips strictly from Swift-computed `InsightsSnapshot` stats.
/// The LLM never computes sums or invents metrics.
enum InsightsCoach {
    private static let instructions = """
        You are a careful, practical personal finance coach. \
        Strict grounding rules:
        - Use ONLY the exact numbers, categories, and relationships explicitly given.
        - Write 1 to 3 tips—only for items listed under 'Actionable repeat habits' or 'Top discretionary category'. Never invent filler tips.
        - NEVER say a merchant is a "delivery" app or happened at a certain time of day unless explicitly written.
        - NEVER claim two different merchants are both "highest".
        - Keep each suggestion under 14 words and each 'why' under 18 words, citing only provided facts.
        """

    static func generateAdvice(from snapshot: InsightsSnapshot, currentMonth: MonthSummary) async -> CoachResult {
        guard snapshot.hasEnoughOverallData else {
            return CoachResult(
                advice: nil,
                engineUsed: "Still learning",
                error: nil
            )
        }

        let engine = await AIService.shared.resolveEngine()
        guard engine != .unavailable else {
            return CoachResult(
                advice: nil,
                engineUsed: engine.title,
                error: "Enable Apple Intelligence or download an MLX model in Settings to unlock AI tips."
            )
        }

        // Pre-filter in Swift: exclude essential categories & 1x merchants so the ~3B model never fabricates filler tips.
        let essential: Set<SpendCategory> = [.rent, .bills, .fuel, .groceries, .health, .education]
        let discretionaryCats = snapshot.topCategories
            .filter { guard let c = $0.category else { return false }; return !essential.contains(c) }
            .prefix(2)
        let repeatMerchants = snapshot.topMerchants
            .filter { $0.count >= 2 && ($0.category.map { !essential.contains($0) } ?? true) }
            .prefix(3)

        let topCatsText = discretionaryCats
            .map { "\($0.name): \(Money.format($0.total)) (\(Int(($0.share * 100).rounded()))% of spend, \($0.count)x)" }
            .joined(separator: "; ")
        let repeatText = repeatMerchants
            .map { "\($0.name) [\($0.category?.title ?? "Other")]: \(Money.format($0.total)) (\($0.count)x)" }
            .joined(separator: "; ")
        let peakText: String = {
            guard let peak = snapshot.peakTime else { return "Not enough timed data yet" }
            let catHint = snapshot.peakTimeTopCategory.map { ", top category in this window: \($0.title)" } ?? ""
            return "\(peak.bucket.title) (\(peak.bucket.rangeLabel)): \(Money.format(peak.total)) across \(peak.count) txns\(catHint)"
        }()
        let goalText = currentMonth.goal.map { Money.format($0) } ?? "No monthly limit set"

        let prompt = """
            Verified actionable spending facts (1x visits and essential bills/fuel/rent/health/education are intentionally excluded):
            - Total spent this month: \(Money.format(currentMonth.spent))
            - Monthly budget limit: \(goalText)
            - Top discretionary categories: \(topCatsText.isEmpty ? "None yet" : topCatsText)
            - Actionable repeat habits (2x+ visits only): \(repeatText.isEmpty ? "None yet" : repeatText)
            - Peak spending window (overall, NOT tied to any specific merchant): \(peakText)
            Provide 1 short headline and 1 to 3 strictly grounded tips.
            """

        do {
            let options = GenerationOptions(sampling: .greedy, temperature: 0)
            let advice: SpendingCoachAdvice
            switch engine {
            case .apple:
                let session = LanguageModelSession(model: SystemLanguageModel(useCase: .general), instructions: instructions)
                advice = try await session.respond(to: prompt, generating: SpendingCoachAdvice.self, options: options).content
            case .mlx(let id):
                #if canImport(MLXFoundationModels)
                let session = LanguageModelSession(model: AIService.shared.mlxModel(for: id), instructions: instructions)
                advice = try await session.respond(to: prompt, generating: SpendingCoachAdvice.self, options: options).content
                #else
                throw AIService.AIError.mlxUnavailable
                #endif
            case .unavailable:
                throw AIService.AIError.noModelReady
            }
            return CoachResult(advice: advice, engineUsed: engine.title, error: nil)
        } catch {
            return CoachResult(advice: nil, engineUsed: engine.title, error: error.localizedDescription)
        }
    }
}
