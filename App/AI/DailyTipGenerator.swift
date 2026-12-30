import Foundation
import FoundationModels
import SwiftData

#if canImport(MLXFoundationModels)
import MLXFoundationModels
#endif

@Generable(description: "One specific, verifiable daily spending pledge for a personal finance app.")
nonisolated struct GeneratedPledge {
    @Guide(description: "Short, motivating pledge title starting with an action (max 7 words), e.g. 'No Zomato today' or 'Stay under ₹500 today'.")
    var title: String

    @Guide(description: "Short factual reason citing exact numbers from the provided stats (max 15 words).")
    var reason: String

    @Guide(description: "Type of pledge that Swift code can automatically verify tomorrow.", .anyOf(["avoidMerchant", "avoidCategory", "underDailyLimit"]))
    var kind: String

    @Guide(description: "Exact merchant name ONLY if kind=avoidMerchant (must match one of the provided repeat merchants). Otherwise empty string.")
    var targetMerchant: String

    @Guide(description: "Exact category raw value ONLY if kind=avoidCategory. Otherwise empty string.", .anyOf([""] + SpendCategory.allCases.map(\.rawValue)))
    var targetCategory: String

    @Guide(description: "Positive rupee limit ONLY if kind=underDailyLimit. Otherwise 0.")
    var targetLimit: Double
}

/// Evaluates yesterday's pledge automatically and generates today's verifiable pledge + tip once per day.
enum DailyTipGenerator {
    private static let instructions = """
        You create ONE specific, achievable, verifiable daily spending pledge for today. \
        Rules:
        - Prefer `avoidMerchant` for a repeat discretionary merchant (2x+ orders, e.g. Zomato, Swiggy). Copy its EXACT name into targetMerchant.
        - NEVER pick essential categories (Rent, Bills & Utilities, Health, Education) or 1x merchants.
        - If no repeat discretionary merchant exists, use `underDailyLimit` set to the user's safe/day budget (or a sensible amount).
        - `title` must be crisp (max 7 words), e.g. "No Zomato today".
        - `reason` must cite ONLY verified numbers provided—never invent numbers.
        """

    private static var todayKey: String {
        PledgeEngine.dateKey(for: .now)
    }

    @MainActor
    static func refreshIfNeeded(context: ModelContext, force: Bool = false) async {
        let entries = (try? context.fetch(FetchDescriptor<LedgerEntry>()))?.map(\.snapshot) ?? []
        let goals = context.allGoalSnapshots()

        // 1. Always evaluate yesterday's pledge deterministically first (zero LLM involved).
        var state = PledgeState.load()
        if PledgeEngine.evaluateIfDue(state: &state, entries: entries) {
            state.save()
            SharedStore.didChange()
        }

        // 2. Skip regeneration if we already have today's active pledge (just polish its reason deterministically).
        if !force, var active = state.activePledge, active.dateKey == todayKey {
            let snapshot = InsightsCalculator.compute(entries: entries, goals: goals)
            let monthSummary = BudgetCalculator.summary(for: .now, entries: entries, goals: goals)
            let polished = deterministicReason(
                kind: active.kind,
                merchant: active.targetMerchant,
                categoryRaw: active.targetCategoryRaw,
                limit: active.targetLimit,
                snapshot: snapshot,
                monthSummary: monthSummary
            )
            if active.reason != polished {
                active.reason = polished
                state.activePledge = active
                state.save()
                SharedStore.didChange()
            }
            return
        }

        let snapshot = InsightsCalculator.compute(entries: entries, goals: goals)
        guard snapshot.hasEnoughOverallData else { return }

        let engine = await AIService.shared.resolveEngine()
        guard engine != .unavailable else { return }

        let monthSummary = BudgetCalculator.summary(for: .now, entries: entries, goals: goals)
        let repeatMerchants = snapshot.topMerchants
            .filter { $0.count >= 2 && $0.category != .bills && $0.category != .rent && $0.category != .fuel && $0.category != .groceries && $0.category != .health && $0.category != .education }
            .prefix(4)
            .map { "\($0.name) [\($0.category?.title ?? "Other")]: \(Money.format($0.total)) (\($0.count)x)" }
            .joined(separator: "; ")

        let safeDaily = monthSummary.dailySafeToSpend.map { Int($0.rounded()) } ?? 500
        let prompt = """
            Verified facts:
            - Repeat discretionary merchants (2x+): \(repeatMerchants.isEmpty ? "None" : repeatMerchants)
            - Top category: \(snapshot.topCategories.first?.name ?? "None") (\(Money.format(snapshot.topCategories.first?.total ?? 0)))
            - Safe daily spend: \(Money.format(Double(safeDaily)))
            - Days left in month: \(monthSummary.daysLeft)
            Create 1 verifiable pledge for today.
            """

        do {
            let options = GenerationOptions(sampling: .greedy, temperature: 0)
            let generated: GeneratedPledge
            switch engine {
            case .apple:
                let session = LanguageModelSession(model: SystemLanguageModel(useCase: .general), instructions: instructions)
                generated = try await session.respond(to: prompt, generating: GeneratedPledge.self, options: options).content
            case .mlx(let id):
                #if canImport(MLXFoundationModels)
                let session = LanguageModelSession(model: AIService.shared.mlxModel(for: id), instructions: instructions)
                generated = try await session.respond(to: prompt, generating: GeneratedPledge.self, options: options).content
                #else
                return
                #endif
            case .unavailable:
                return
            }

            let kind = PledgeKind(rawValue: generated.kind) ?? .underDailyLimit
            let cleanedMerchant = generated.targetMerchant.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalKind: PledgeKind
            let finalMerchant: String?
            let finalCategory: String?
            let finalLimit: Double?

            switch kind {
            case .avoidMerchant where !cleanedMerchant.isEmpty:
                finalKind = .avoidMerchant
                finalMerchant = cleanedMerchant
                finalCategory = nil
                finalLimit = nil
            case .avoidCategory where !generated.targetCategory.isEmpty:
                finalKind = .avoidCategory
                finalMerchant = nil
                finalCategory = generated.targetCategory
                finalLimit = nil
            default:
                finalKind = .underDailyLimit
                finalMerchant = nil
                finalCategory = nil
                finalLimit = generated.targetLimit > 0 ? generated.targetLimit : Double(safeDaily)
            }

            let pledge = DailyPledge(
                dateKey: todayKey,
                title: generated.title.trimmingCharacters(in: .whitespacesAndNewlines),
                reason: deterministicReason(
                    kind: finalKind,
                    merchant: finalMerchant,
                    categoryRaw: finalCategory,
                    limit: finalLimit,
                    snapshot: snapshot,
                    monthSummary: monthSummary
                ),
                kind: finalKind,
                targetMerchant: finalMerchant,
                targetCategoryRaw: finalCategory,
                targetLimit: finalLimit,
                status: .active,
                actualSpend: nil,
                praiseMessage: nil,
                engineUsed: engine.title
            )
            state.activePledge = pledge
            state.save()

            // Mirror concise pledge text into AppSettings so older widgets stay synced.
            AppSettings.dailyTipText = pledge.title
            AppSettings.dailyTipDateKey = todayKey
            AppSettings.dailyTipEngine = engine.title
            SharedStore.didChange()
        } catch {
            // Keep existing state safely on failure.
        }
    }

    /// Generates a clear, factually exact subtitle so the ~3B model never mashes unrelated numbers together.
    private static func deterministicReason(
        kind: PledgeKind,
        merchant: String?,
        categoryRaw: String?,
        limit: Double?,
        snapshot: InsightsSnapshot,
        monthSummary: MonthSummary
    ) -> String {
        switch kind {
        case .avoidMerchant:
            if let merchant,
               let match = snapshot.topMerchants.first(where: { $0.name.caseInsensitiveCompare(merchant) == .orderedSame }) {
                let orderWord = match.count == 1 ? "order" : "orders"
                return "You've spent \(Money.format(match.total)) at \(match.name) across \(match.count) \(orderWord) so far."
            }
            return "Take a break from \(merchant ?? "this merchant") for today."
        case .avoidCategory:
            if let raw = categoryRaw,
               let cat = SpendCategory(rawValue: raw),
               let match = snapshot.topCategories.first(where: { $0.category == cat }) {
                return "You've spent \(Money.format(match.total)) in \(cat.title) across \(match.count) transactions so far."
            }
            return "Pause spending in this category for today."
        case .underDailyLimit:
            if let remaining = monthSummary.remaining, remaining > 0 {
                return "Based on \(Money.format(remaining)) left across \(monthSummary.daysLeft) \(monthSummary.daysLeft == 1 ? "day" : "days")."
            }
            return "Keep today's spend under \(Money.format(limit ?? 0)) to stay mindful."
        }
    }
}
