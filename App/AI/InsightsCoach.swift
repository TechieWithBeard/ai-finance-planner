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
        You are a warm, practical personal finance coach. \
        You are given verified spending statistics computed by code—never invent or alter any number. \
        For each suggestion, provide a concise 'why' justification that cites the exact verified number (amount, percentage, merchant count, or peak time) behind your recommendation. \
        Keep each suggestion under 16 words and each 'why' under 22 words.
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
            .map { "\($0.name): \(Money.format($0.total)) (\(Int($0.share * 100))%)" }
            .joined(separator: ", ")
        let topMerchantsText = snapshot.topMerchants.prefix(3)
            .map { "\($0.name): \(Money.format($0.total)) (\($0.count)x)" }
            .joined(separator: ", ")
        let peakText = snapshot.peakTime.map { "\($0.bucket.title) (\($0.bucket.rangeLabel)): \(Money.format($0.total))" } ?? "Not enough timed data yet"
        let goalText = currentMonth.goal.map { Money.format($0) } ?? "No monthly limit set"

        let prompt = """
            Verified spending stats:
            - Current month spent: \(Money.format(currentMonth.spent))
            - Monthly budget limit: \(goalText)
            - Total expenses tracked: \(snapshot.debitCount)
            - Top categories: \(topCatsText.isEmpty ? "None" : topCatsText)
            - Top merchants: \(topMerchantsText.isEmpty ? "None" : topMerchantsText)
            - Peak time of day: \(peakText)
            - Months with data: \(snapshot.activeMonthCount)
            Provide 1 headline and 3 short actionable tips.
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
