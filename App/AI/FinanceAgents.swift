import Foundation
import FoundationModels
import SwiftData

#if canImport(MLXFoundationModels)
import MLXFoundationModels
#endif

/// Verified result computed deterministically in Swift from SwiftData + LocalVectorStore.
struct FinanceQueryAnswer: Identifiable {
    let id = UUID()
    let question: String
    let headlineValue: String
    let summaryText: String
    let matchedEntries: [LedgerEntry]
    let engineUsed: String
    let usedVectorSearch: Bool
    var agentSteps: [String] = []
    var toolsUsed: [String] = []
    let error: String?
}

/// Routing decision made by the `RouterAgent`.
@Generable(description: "Selects which specialist finance agents should run for a user question.")
nonisolated struct AgentRoute {
    @Guide(description: "True when the question asks for totals, least/most spending, categories, merchants, budgets, or time-of-day trends.")
    var needsAnalyticsAgent: Bool

    @Guide(description: "True when the question searches for a specific merchant, item, fuzzy topic (like 'coffee' or 'ice cream'), or note.")
    var needsSearchAgent: Bool

    @Guide(description: "Short 3-5 word reason explaining why these agents were chosen.")
    var reason: String
}

/// Multi-agent on-device orchestrator:
///   1. RouterAgent    → chooses specialist agent(s)
///   2. AnalyticsAgent → calls `spend_by_category`, `merchants_breakdown`, `monthly_budget_summary`, `time_of_day_breakdown`
///   3. SearchAgent    → calls `vector_search_transactions` (NLEmbedding + vDSP)
///   4. AdvisorAgent   → synthesizes ONLY verified tool facts into a concise, accurate answer
enum FinanceAgentOrchestrator {
    @MainActor
    static func run(
        question: String,
        context: ModelContext,
        onStatus: (@MainActor (String, String, [String]) -> Void)? = nil
    ) async -> FinanceQueryAnswer {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return FinanceQueryAnswer(
                question: question,
                headlineValue: "—",
                summaryText: "",
                matchedEntries: [],
                engineUsed: "—",
                usedVectorSearch: false,
                agentSteps: [],
                toolsUsed: [],
                error: "Enter a question first."
            )
        }

        // Sync local vector embeddings incrementally before agents run.
        onStatus?("Syncing index", "Updating local NLEmbedding + vDSP vector store…", [])
        _ = LocalVectorStore.syncIndex(context: context)

        let allEntries = (try? context.fetch(FetchDescriptor<LedgerEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        let activeEntries = allEntries.filter { !$0.isExcluded }
        let byID = Dictionary(uniqueKeysWithValues: activeEntries.map { ($0.id, $0) })
        let snapshot = LedgerSnapshot(
            rows: activeEntries.map {
                LedgerSnapshot.Row(
                    id: $0.id, amount: $0.amount, kind: $0.kind, category: $0.category,
                    merchant: $0.merchant, note: $0.note, date: $0.date
                )
            },
            goals: context.allGoalSnapshots()
        )

        let recorder = AgentTraceRecorder()
        let engine = await AIService.shared.resolveEngine()

        guard engine != .unavailable else {
            // Pure vector fallback when no LLM is available.
            let hits = LocalVectorStore.search(query: trimmed, context: context)
            let matched = hits.compactMap { byID[$0.entryID] }
            let total = matched.filter { $0.kind == .debit }.reduce(0.0) { $0 + $1.amount }
            return FinanceQueryAnswer(
                question: trimmed,
                headlineValue: Money.format(total),
                summaryText: "No AI model ready — showing \(matched.count) vector-matched entries via NLEmbedding + vDSP.",
                matchedEntries: matched,
                engineUsed: "Vector search only",
                usedVectorSearch: true,
                agentSteps: ["Search"],
                toolsUsed: ["vector_search_transactions"],
                error: nil
            )
        }

        do {
            // --- 1. Router Agent ---
            recorder.logStep("Router")
            onStatus?("RouterAgent", "Understanding your question & picking specialist agents…", recorder.steps)
            let route = try await routeQuestion(trimmed, engine: engine)
            let runAnalytics = route.needsAnalyticsAgent || !route.needsSearchAgent
            let runSearch = route.needsSearchAgent

            var collectedFacts: [String] = []

            // --- 2. Analytics Agent (Tool-Calling) ---
            if runAnalytics {
                recorder.logStep("Analytics")
                onStatus?("AnalyticsAgent", "Calling exact Swift tools (categories, merchants, budget, time)…", recorder.steps)
                let analyticsOutput = try await runAnalyticsAgent(trimmed, snapshot: snapshot, recorder: recorder, engine: engine)
                collectedFacts.append("ANALYTICS AGENT FINDINGS:\n\(analyticsOutput)")
            }

            // --- 3. Search Agent (Vector Tool-Calling) ---
            if runSearch {
                recorder.logStep("Search")
                onStatus?("SearchAgent", "Running local NLEmbedding + vDSP semantic vector search…", recorder.steps)
                let searchOutput = try await runSearchAgent(trimmed, snapshot: snapshot, recorder: recorder, engine: engine)
                collectedFacts.append("SEARCH AGENT FINDINGS:\n\(searchOutput)")
            }

            // --- 4. Advisor Agent (Strict Grounded Synthesis) ---
            recorder.logStep("Advisor")
            onStatus?("AdvisorAgent", "Synthesizing a concise answer from verified facts…", recorder.steps)
            let finalText = try await runAdvisorAgent(question: trimmed, facts: collectedFacts.joined(separator: "\n\n"), engine: engine)

            let matchedEntries = recorder.matchedIDs.compactMap { byID[$0] }
            return FinanceQueryAnswer(
                question: trimmed,
                headlineValue: "",
                summaryText: finalText,
                matchedEntries: matchedEntries,
                engineUsed: engine.title,
                usedVectorSearch: recorder.toolsUsed.contains("vector_search_transactions"),
                agentSteps: recorder.steps,
                toolsUsed: recorder.toolsUsed,
                error: nil
            )
        } catch {
            return FinanceQueryAnswer(
                question: trimmed,
                headlineValue: "—",
                summaryText: "",
                matchedEntries: [],
                engineUsed: engine.title,
                usedVectorSearch: false,
                agentSteps: recorder.steps,
                toolsUsed: recorder.toolsUsed,
                error: error.localizedDescription
            )
        }
    }

    // MARK: - Agents

    private static func makeSession(instructions: String, tools: [any Tool] = [], engine: AIService.ResolvedEngine) throws -> LanguageModelSession {
        switch engine {
        case .apple:
            return LanguageModelSession(model: SystemLanguageModel(useCase: .general), tools: tools, instructions: instructions)
        case .mlx(let id):
            #if canImport(MLXFoundationModels)
            return LanguageModelSession(model: AIService.shared.mlxModel(for: id), tools: tools, instructions: instructions)
            #else
            throw AIService.AIError.mlxUnavailable
            #endif
        case .unavailable:
            throw AIService.AIError.noModelReady
        }
    }

    private static func routeQuestion(_ question: String, engine: AIService.ResolvedEngine) async throws -> AgentRoute {
        let instructions = """
            You route personal finance questions to specialist agents. \
            Set needsAnalyticsAgent=true for spending totals, least/most spending, categories, merchants, budgets, or time-of-day trends. \
            Set needsSearchAgent=true when the user mentions a specific merchant, item, fuzzy topic (like 'coffee', 'snacks', 'gas'), or note. \
            You may enable both for combined questions.
            """
        let session = try makeSession(instructions: instructions, engine: engine)
        return try await session.respond(
            to: question,
            generating: AgentRoute.self,
            options: GenerationOptions(sampling: .greedy, temperature: 0)
        ).content
    }

    private static func runAnalyticsAgent(
        _ question: String,
        snapshot: LedgerSnapshot,
        recorder: AgentTraceRecorder,
        engine: AIService.ResolvedEngine
    ) async throws -> String {
        let tools: [any Tool] = [
            SpendByCategoryTool(snapshot: snapshot, recorder: recorder),
            TopMerchantsTool(snapshot: snapshot, recorder: recorder),
            MonthlySummaryTool(snapshot: snapshot, recorder: recorder),
            TimeOfDayTool(snapshot: snapshot, recorder: recorder),
        ]
        let instructions = """
            You are the AnalyticsAgent. You MUST call the appropriate tool(s) to get exact verified numbers before answering. \
            For 'least spending' or 'most spending', call spend_by_category. \
            For merchant rankings or repeat habits, call merchants_breakdown. \
            For budget/remaining/income/safe-per-day, call monthly_budget_summary. \
            For morning/afternoon/evening/night patterns, call time_of_day_breakdown. \
            Return only the exact verified facts from tool outputs. Never invent or calculate sums yourself.
            """
        let session = try makeSession(instructions: instructions, tools: tools, engine: engine)
        return try await session.respond(to: question).content
    }

    private static func runSearchAgent(
        _ question: String,
        snapshot: LedgerSnapshot,
        recorder: AgentTraceRecorder,
        engine: AIService.ResolvedEngine
    ) async throws -> String {
        let tools: [any Tool] = [
            VectorSearchTool(snapshot: snapshot, recorder: recorder),
        ]
        let instructions = """
            You are the SearchAgent. Always call vector_search_transactions with the key topic/merchant from the user's question. \
            Report back ONLY the exact matched transactions and debit sum returned by the tool. Never invent numbers.
            """
        let session = try makeSession(instructions: instructions, tools: tools, engine: engine)
        return try await session.respond(to: question).content
    }

    private static func runAdvisorAgent(question: String, facts: String, engine: AIService.ResolvedEngine) async throws -> String {
        let instructions = """
            You are the AdvisorAgent. Answer the user's question directly in 1–3 crisp, friendly sentences \
            using ONLY the exact verified facts below. Never alter, invent, or recalculate any number, \
            and never misattribute a merchant to a different category than shown in [brackets].
            """
        let prompt = "Question: \(question)\n\n\(facts)"
        let session = try makeSession(instructions: instructions, engine: engine)
        return try await session.respond(to: prompt).content
    }
}
