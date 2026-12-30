import Foundation
import FoundationModels
import SwiftData

#if canImport(MLXFoundationModels)
import MLXFoundationModels
#endif

/// Structured query emitted by the on-device LLM.
/// The LLM **never** does math — pure Swift executes this filter and computes exact totals.
@Generable(description: "A structured spending query parsed from a user's natural-language question.")
nonisolated struct SpendQuery {
    @Guide(description: "Optional fuzzy merchant/item search phrase (e.g. 'coffee', 'Swiggy', 'uber'). MUST be empty string for general questions like 'where is my least/most spending', 'biggest expense', or whole-category totals.")
    var semanticTopic: String

    @Guide(description: "Optional category raw value filter, or empty string for all categories.", .anyOf([""] + SpendCategory.allCases.map(\.rawValue)))
    var categoryFilter: String

    @Guide(description: "Transaction direction to include.", .anyOf(["debit", "credit", "all"]))
    var direction: String

    @Guide(description: "Time window to inspect.", .anyOf(["today", "this_week", "this_month", "last_month", "all_time"]))
    var timeframe: String

    @Guide(description: "How to summarize the matching entries. Use least_category/top_category for 'where is my least/most spending'. Use min/max for smallest/largest single transaction.", .anyOf(["sum", "average", "count", "max", "min", "top_category", "least_category", "top_merchant", "least_merchant", "list"]))
    var aggregation: String
}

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

enum FinanceQueryEngine {
    private static let queryInstructions = """
        Convert the user's question about their personal spending into a structured SpendQuery. \
        Pick the closest timeframe ('today', 'this_week', 'this_month', 'last_month', 'all_time'). \
        Use 'least_category' for "where is my least spending?" / "lowest category", and 'top_category' for "where do I spend the most?" / "highest category". \
        Use 'least_merchant' / 'top_merchant' when asking about merchants/places specifically. \
        Use 'min' for the single smallest expense and 'max' for the single largest expense. \
        For ranking/min/max questions, ALWAYS leave semanticTopic and categoryFilter EMPTY. \
        Default direction to 'debit' unless the user asks about income, salary, credits, or everything.
        """

    private static let phraseInstructions = """
        Write one concise, friendly sentence summarizing the verified financial figure provided. \
        Never change, round away, or invent numbers—use the exact formatted value given.
        """

    @MainActor
    static func ask(_ question: String, context: ModelContext) async -> FinanceQueryAnswer {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return FinanceQueryAnswer(question: question, headlineValue: "—", summaryText: "", matchedEntries: [], engineUsed: "—", usedVectorSearch: false, error: "Enter a question first.")
        }

        // Keep vector index fresh before searching.
        _ = LocalVectorStore.syncIndex(context: context)

        let engine = await AIService.shared.resolveEngine()
        guard engine != .unavailable else {
            // Fallback to pure vector similarity search if no LLM is ready yet.
            let hits = LocalVectorStore.search(query: trimmed, context: context)
            let hitIDs = Set(hits.map(\.entryID))
            let all = (try? context.fetch(FetchDescriptor<LedgerEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
            let matched = all.filter { hitIDs.contains($0.id) }
            let total = matched.filter { $0.kind == .debit }.reduce(0) { $0 + $1.amount }
            return FinanceQueryAnswer(
                question: trimmed,
                headlineValue: Money.format(total),
                summaryText: "No AI model ready — showing \(matched.count) vector-matched entries via NLEmbedding + vDSP.",
                matchedEntries: matched,
                engineUsed: "Vector search only",
                usedVectorSearch: true,
                error: nil
            )
        }

        do {
            let query = try await parseQuery(trimmed, engine: engine)
            let (filtered, usedVector) = execute(query, context: context)
            let (headline, displayEntries, labelContext) = computeResult(aggregation: query.aggregation, entries: filtered)
            let fallbackText = labelContext ?? defaultSummary(query: query, matched: displayEntries, headline: headline)
            let phrased = (try? await phraseAnswer(question: trimmed, headline: headline, detail: fallbackText, engine: engine)) ?? fallbackText

            return FinanceQueryAnswer(
                question: trimmed,
                headlineValue: headline,
                summaryText: phrased,
                matchedEntries: displayEntries,
                engineUsed: engine.title,
                usedVectorSearch: usedVector,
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
                error: error.localizedDescription
            )
        }
    }

    // MARK: - Step 1: LLM -> Structured Query

    private static func parseQuery(_ question: String, engine: AIService.ResolvedEngine) async throws -> SpendQuery {
        let options = GenerationOptions(sampling: .greedy, temperature: 0)
        switch engine {
        case .apple:
            let session = LanguageModelSession(model: SystemLanguageModel(useCase: .general), instructions: queryInstructions)
            return try await session.respond(to: question, generating: SpendQuery.self, options: options).content
        case .mlx(let id):
            #if canImport(MLXFoundationModels)
            let session = LanguageModelSession(model: AIService.shared.mlxModel(for: id), instructions: queryInstructions)
            return try await session.respond(to: question, generating: SpendQuery.self, options: options).content
            #else
            throw AIService.AIError.mlxUnavailable
            #endif
        case .unavailable:
            throw AIService.AIError.noModelReady
        }
    }

    // MARK: - Step 2: Deterministic Filter + Vector Match

    @MainActor
    private static func execute(_ query: SpendQuery, context: ModelContext) -> ([LedgerEntry], Bool) {
        let all = (try? context.fetch(FetchDescriptor<LedgerEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        let interval = dateInterval(for: query.timeframe)

        var filtered = all.filter { entry in
            if let interval, !interval.contains(entry.date) { return false }
            if query.direction == "debit", entry.kind != .debit { return false }
            if query.direction == "credit", entry.kind != .credit { return false }
            if !query.categoryFilter.isEmpty, entry.categoryRaw != query.categoryFilter { return false }
            return true
        }

        // Ignore semanticTopic for ranking/min/max queries so vector search doesn't narrow to the wrong category.
        let rankingAggs: Set<String> = ["least_category", "top_category", "least_merchant", "top_merchant", "min", "max"]
        let topic = query.semanticTopic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !topic.isEmpty, !rankingAggs.contains(query.aggregation) else { return (filtered, false) }

        // Combine case-insensitive substring match with vDSP cosine similarity hits.
        let vectorHits = LocalVectorStore.search(query: topic, context: context, minScore: 0.30, limit: 100)
        let vectorIDs = Set(vectorHits.map(\.entryID))
        let topicLower = topic.lowercased()
        filtered = filtered.filter { entry in
            vectorIDs.contains(entry.id)
                || entry.merchant.localizedCaseInsensitiveContains(topicLower)
                || entry.note.localizedCaseInsensitiveContains(topicLower)
                || entry.category.title.localizedCaseInsensitiveContains(topicLower)
        }
        return (filtered, true)
    }

    private static func dateInterval(for timeframe: String, calendar: Calendar = .current, now: Date = .now) -> DateInterval? {
        switch timeframe {
        case "today":
            return calendar.dateInterval(of: .day, for: now)
        case "this_week":
            return calendar.dateInterval(of: .weekOfYear, for: now)
        case "this_month":
            return calendar.dateInterval(of: .month, for: now)
        case "last_month":
            guard let prev = calendar.date(byAdding: .month, value: -1, to: now) else { return nil }
            return calendar.dateInterval(of: .month, for: prev)
        default:
            return nil
        }
    }

    // MARK: - Step 3: Exact Swift Math & Grouping (Zero LLM arithmetic)

    private static func computeResult(aggregation: String, entries: [LedgerEntry]) -> (headline: String, entries: [LedgerEntry], detail: String?) {
        guard !entries.isEmpty else {
            return (aggregation == "count" ? "0" : Money.format(0), [], "No matching transactions found.")
        }
        switch aggregation {
        case "count":
            return ("\(entries.count)", entries, "Found \(entries.count) matching transactions.")
        case "average":
            let sum = entries.reduce(0.0) { $0 + $1.amount }
            let avg = Money.format(sum / Double(entries.count))
            return (avg, entries, "Average spend is \(avg) across \(entries.count) transactions.")
        case "max":
            guard let top = entries.max(by: { $0.amount < $1.amount }) else { return (Money.format(0), [], nil) }
            let val = Money.format(top.amount)
            return (val, [top], "Largest single expense is \(val) at \(top.displayTitle) (\(top.category.title)).")
        case "min":
            guard let low = entries.min(by: { $0.amount < $1.amount }) else { return (Money.format(0), [], nil) }
            let val = Money.format(low.amount)
            return (val, [low], "Smallest single expense is \(val) at \(low.displayTitle) (\(low.category.title)).")
        case "top_category", "least_category":
            let grouped = Dictionary(grouping: entries, by: \.category)
            let ranked = grouped.map { cat, list in
                (cat: cat, list: list, total: list.reduce(0.0) { $0 + $1.amount })
            }
            guard let pick = (aggregation == "top_category"
                              ? ranked.max(by: { $0.total < $1.total })
                              : ranked.min(by: { $0.total < $1.total })) else { return (Money.format(0), [], nil) }
            let val = Money.format(pick.total)
            let label = aggregation == "top_category" ? "Highest" : "Lowest"
            return ("\(pick.cat.shortTitle) · \(val)", pick.list, "\(label) spending category is \(pick.cat.title) at \(val) across \(pick.list.count) \(pick.list.count == 1 ? "transaction" : "transactions").")
        case "top_merchant", "least_merchant":
            let withName = entries.filter { !$0.merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            let grouped = Dictionary(grouping: withName.isEmpty ? entries : withName, by: \.displayTitle)
            let ranked = grouped.map { name, list in
                (name: name, list: list, total: list.reduce(0.0) { $0 + $1.amount })
            }
            guard let pick = (aggregation == "top_merchant"
                              ? ranked.max(by: { $0.total < $1.total })
                              : ranked.min(by: { $0.total < $1.total })) else { return (Money.format(0), [], nil) }
            let val = Money.format(pick.total)
            let label = aggregation == "top_merchant" ? "Top" : "Lowest"
            return ("\(pick.name) · \(val)", pick.list, "\(label) merchant is \(pick.name) at \(val) across \(pick.list.count) \(pick.list.count == 1 ? "transaction" : "transactions").")
        default:
            let sum = entries.reduce(0.0) { $0 + $1.amount }
            return (Money.format(sum), entries, nil)
        }
    }

    private static func defaultSummary(query: SpendQuery, matched: [LedgerEntry], headline: String) -> String {
        if matched.isEmpty { return "No matching transactions found." }
        return "Found \(matched.count) matching \(matched.count == 1 ? "transaction" : "transactions") — exact total: \(headline)."
    }

    // MARK: - Step 4: LLM Phrasing of Verified Output

    private static func phraseAnswer(question: String, headline: String, detail: String, engine: AIService.ResolvedEngine) async throws -> String {
        let prompt = "Question: \(question)\nVerified fact: \(detail) (headline: \(headline))."
        switch engine {
        case .apple:
            let session = LanguageModelSession(model: SystemLanguageModel(useCase: .general), instructions: phraseInstructions)
            return try await session.respond(to: prompt).content
        case .mlx(let id):
            #if canImport(MLXFoundationModels)
            let session = LanguageModelSession(model: AIService.shared.mlxModel(for: id), instructions: phraseInstructions)
            return try await session.respond(to: prompt).content
            #else
            throw AIService.AIError.mlxUnavailable
            #endif
        case .unavailable:
            throw AIService.AIError.noModelReady
        }
    }
}
