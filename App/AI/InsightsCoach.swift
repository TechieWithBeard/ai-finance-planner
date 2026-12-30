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

    @Guide(description: "Exactly 3 short, specific, actionable suggestions, each with a 'why' justification citing the verified stats.")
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
        - Use ONLY the exact numbers, categories, and relationships explicitly given in the stats.
        - NEVER claim a merchant belongs to a category other than the one shown in [brackets] next to it.
        - NEVER link a merchant to a time of day unless that link is explicitly stated.
        - Focus cutback tips ONLY on discretionary & REPEAT habits (count >= 2, like Food & Dining delivery).
        - NEVER tell the user to cut, batch, or "reduce to 1x" a merchant that is already 1x, or essential categories like Rent, Bills & Utilities (e.g. gas/electricity/internet), Health, or Education.
        - Do NOT invent savings targets (like "save ₹X" where ₹X is the total spend).
        - Each 'why' must cite only verified facts verbatim (no guessed causation).
        Keep each suggestion under 16 words and each 'why' under 20 words.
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

        let topCatsText = snapshot.topCategories.prefix(3)
            .map { "\($0.name): \(Money.format($0.total)) (\(Int(($0.share * 100).rounded()))% of spend, \($0.count)x)" }
            .joined(separator: "; ")
        let topMerchantsText = snapshot.topMerchants.prefix(4)
            .map { "\($0.name) [\($0.category?.title ?? "Other")]: \(Money.format($0.total)) (\($0.count)x)" }
            .joined(separator: "; ")
        let peakText: String = {
            guard let peak = snapshot.peakTime else { return "Not enough timed data yet" }
            let catHint = snapshot.peakTimeTopCategory.map { ", top category in this window: \($0.title)" } ?? ""
            return "\(peak.bucket.title) (\(peak.bucket.rangeLabel)): \(Money.format(peak.total)) across \(peak.count) txns\(catHint)"
        }()
        let goalText = currentMonth.goal.map { Money.format($0) } ?? "No monthly limit set"

        let prompt = """
            Verified spending facts (do not cross-link categories, merchants, or times unless stated here):
            - Total spent this month: \(Money.format(currentMonth.spent))
            - Monthly budget limit: \(goalText)
            - Total debit transactions: \(snapshot.debitCount)
            - Top categories: \(topCatsText.isEmpty ? "None" : topCatsText)
            - Top merchants with their exact category: \(topMerchantsText.isEmpty ? "None" : topMerchantsText)
            - Peak spending window: \(peakText)
            - Active months tracked: \(snapshot.activeMonthCount)
            Write 1 short headline and 3 realistic tips with strictly factual 'why' reasons.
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
