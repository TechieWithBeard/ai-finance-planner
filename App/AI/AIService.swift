import Foundation
import FoundationModels
import Observation

#if canImport(MLXFoundationModels)
import HuggingFace
import MLXFoundationModels
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers
#endif

/// Orchestrates 100% on-device ML/AI extraction: Apple Foundation Models or an MLX model,
/// both driven through `LanguageModelSession` + `@Generable` with no hardcoded regex or keyword rules.
@Observable
final class AIService {
    static let shared = AIService()

    enum ResolvedEngine: Equatable {
        case apple
        case mlx(String)
        case unavailable

        var title: String {
            switch self {
            case .apple: "Apple Intelligence"
            case .mlx(let id): LocalModelInfo.info(for: id)?.name ?? id
            case .unavailable: "No AI model ready"
            }
        }
    }

    enum ModelState: Equatable {
        case notDownloaded, downloading, ready, failed(String), unsupported
    }

    private(set) var modelStates: [String: ModelState] = [:]
    private(set) var isBusy = false

    private static let instructions = """
        You are a precise finance data extraction model for an Indian personal finance app. \
        Extract only values directly present in the input text; never invent numbers. \
        Amounts are usually in Indian Rupees (Rs, INR, ₹) unless another currency appears. \
        Multiline Indian bank/UPI alerts such as "Sent Rs.412.00 / From Example Bank A/C *1234 / To COFFEE SHOP / On 26/12/26 / Ref ..." ARE completed debit transactions (isTransaction=true, direction=debit). \
        Ignore security footers like "Not You?", "Call 1800...", or "SMS BLOCK UPI"—real bank transaction alerts always include them. \
        For bills/receipts, pick the final grand total / net payable (not subtotal or tax). \
        For UPI messages, the merchant is the payee name or VPA handle (without @domain). \
        Return account (e.g. *1234 or XX1234) and available balance/limit when present, else empty/0. \
        Indian bank SMS dates are DD/MM/YY or DD-MM-YY (day first, e.g. 26/12/26 -> 2026-12-26). Copy the exact date from the text; return empty string if no date appears. Never substitute today's date. \
        Set isTransaction=false for OTPs, "will be debited on ..." mandate/pre-debit alerts, payment due reminders, promotional offers, failed, declined, or future scheduled debits.
        """

    private static let categoryInstructions = """
        Classify the given merchant or expense description into the single best spending category.
        """

    // MARK: Availability

    var appleIntelligenceStatus: String {
        switch SystemLanguageModel.default.availability {
        case .available: "Available"
        case .unavailable(.deviceNotEligible): "Device not eligible"
        case .unavailable(.appleIntelligenceNotEnabled): "Turn on Apple Intelligence in Settings"
        case .unavailable(.modelNotReady): "Model downloading…"
        case .unavailable: "Unavailable"
        }
    }

    var isAppleIntelligenceAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    static var mlxSupportedOnThisDevice: Bool {
        #if targetEnvironment(simulator) || !canImport(MLXFoundationModels)
        false
        #else
        true
        #endif
    }

    /// Picks the configured on-device AI engine.
    /// `allowGPU` must be false when running in the background (iOS forbids background Metal work for MLX).
    func resolveEngine(allowGPU: Bool = true) async -> ResolvedEngine {
        let choice = AppSettings.aiEngine
        let mlxID = AppSettings.mlxModelID
        switch choice {
        case .appleIntelligence:
            return isAppleIntelligenceAvailable ? .apple : .unavailable
        case .mlx:
            if allowGPU, await isModelReady(mlxID) { return .mlx(mlxID) }
            return .unavailable
        case .automatic:
            if isAppleIntelligenceAvailable { return .apple }
            if allowGPU, await isModelReady(mlxID) { return .mlx(mlxID) }
            return .unavailable
        }
    }

    // MARK: Extraction (AI only — no hardcoded regex or keyword fallbacks)

    func extract(_ input: ExtractionInput, allowGPU: Bool = true) async -> ExtractionResult {
        let start = Date.now
        let engine = await resolveEngine(allowGPU: allowGPU)
        guard engine != .unavailable else {
            return ExtractionResult(
                parsed: nil,
                engineUsed: engine.title,
                latency: Date.now.timeIntervalSince(start),
                aiError: "No on-device AI model is ready. Enable Apple Intelligence or download an MLX model in Settings.")
        }

        isBusy = true
        defer { isBusy = false }
        do {
            let extracted = try await runLLM(input, engine: engine)
            let parsed = extracted.toParsed(sourceText: input.rawText)
            return ExtractionResult(
                parsed: parsed,
                engineUsed: engine.title,
                latency: Date.now.timeIntervalSince(start))
        } catch {
            return ExtractionResult(
                parsed: nil,
                engineUsed: engine.title,
                latency: Date.now.timeIntervalSince(start),
                aiError: error.localizedDescription)
        }
    }

    /// Uses the on-device LLM to categorize a merchant or expense description.
    func classifyMerchant(_ description: String, allowGPU: Bool = true) async -> SpendCategory? {
        let trimmed = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let engine = await resolveEngine(allowGPU: allowGPU)
        guard engine != .unavailable else { return nil }

        let options = GenerationOptions(sampling: .greedy, temperature: 0)
        do {
            let prediction: CategoryPrediction
            switch engine {
            case .apple:
                let session = LanguageModelSession(
                    model: SystemLanguageModel(useCase: .general),
                    instructions: Self.categoryInstructions)
                prediction = try await session.respond(
                    to: "Categorize this merchant or expense: \(trimmed)",
                    generating: CategoryPrediction.self,
                    options: options).content
            case .mlx(let id):
                #if canImport(MLXFoundationModels)
                let session = LanguageModelSession(
                    model: mlxModel(for: id),
                    instructions: Self.categoryInstructions)
                prediction = try await session.respond(
                    to: "Categorize this merchant or expense: \(trimmed)",
                    generating: CategoryPrediction.self,
                    options: options).content
                #else
                return nil
                #endif
            case .unavailable:
                return nil
            }
            return SpendCategory(fuzzy: prediction.category)
        } catch {
            return nil
        }
    }

    private func runLLM(_ input: ExtractionInput, engine: ResolvedEngine) async throws -> ExtractedTransaction {
        let options = GenerationOptions(sampling: .greedy, temperature: 0)
        switch engine {
        case .apple:
            let session = LanguageModelSession(
                model: SystemLanguageModel(useCase: .general),
                instructions: Self.instructions)
            return try await session.respond(
                to: input.prompt,
                generating: ExtractedTransaction.self,
                options: options).content
        case .mlx(let id):
            #if canImport(MLXFoundationModels)
            let model = mlxModel(for: id)
            let session = LanguageModelSession(model: model, instructions: Self.instructions)
            return try await session.respond(
                to: input.prompt,
                generating: ExtractedTransaction.self,
                options: options).content
            #else
            throw AIError.mlxUnavailable
            #endif
        case .unavailable:
            throw AIError.noModelReady
        }
    }

    enum AIError: LocalizedError {
        case mlxUnavailable
        case noModelReady

        var errorDescription: String? {
            switch self {
            case .mlxUnavailable: "MLX is not available on this device (Simulator or missing package)."
            case .noModelReady: "No on-device AI model is ready. Enable Apple Intelligence or download an MLX model in Settings."
            }
        }
    }

    // MARK: MLX model management

    #if canImport(MLXFoundationModels)
    private var mlxModels: [String: MLXLanguageModel] = [:]

    private func configuration(for id: String) -> ModelConfiguration {
        switch id {
        case LLMRegistry.qwen3_0_6b_4bit.name: LLMRegistry.qwen3_0_6b_4bit
        case LLMRegistry.qwen3_1_7b_4bit.name: LLMRegistry.qwen3_1_7b_4bit
        case LLMRegistry.qwen3_4b_4bit.name: LLMRegistry.qwen3_4b_4bit
        case LLMRegistry.qwen3_5_2b_4bit.name: LLMRegistry.qwen3_5_2b_4bit
        case LLMRegistry.llama3_2_1B_4bit.name: LLMRegistry.llama3_2_1B_4bit
        case LLMRegistry.gemma3_1B_qat_4bit.name: LLMRegistry.gemma3_1B_qat_4bit
        default: ModelConfiguration(id: id)
        }
    }

    func mlxModel(for id: String) -> MLXLanguageModel {
        if let model = mlxModels[id] { return model }
        let model = #huggingFaceLanguageModel(configuration: configuration(for: id), capabilities: [.guidedGeneration, .toolCalling])
        mlxModels[id] = model
        return model
    }

    func downloadProgress(for id: String) -> Double? {
        MLXDownloadProgress.shared.download(forModelID: configuration(for: id).name)?.fractionCompleted
    }
    #else
    func downloadProgress(for id: String) -> Double? { nil }
    #endif

    func isModelReady(_ id: String) async -> Bool {
        await refreshState(id) == .ready
    }

    @discardableResult
    func refreshState(_ id: String) async -> ModelState {
        #if canImport(MLXFoundationModels)
        guard Self.mlxSupportedOnThisDevice else { modelStates[id] = .unsupported; return .unsupported }
        if case .downloading = modelStates[id] { return .downloading }
        let state: ModelState = switch await mlxModel(for: id).availability {
        case .available: .ready
        case .downloading: .downloading
        case .unavailable(.modelNotDownloaded): .notDownloaded
        case .unavailable(.downloadFailed): .failed("Download failed")
        case .unavailable(.deviceNotCapable): .unsupported
        }
        modelStates[id] = state
        return state
        #else
        modelStates[id] = .unsupported
        return .unsupported
        #endif
    }

    func download(_ id: String) async {
        #if canImport(MLXFoundationModels)
        modelStates[id] = .downloading
        do {
            try await mlxModel(for: id).preload()
            modelStates[id] = .ready
        } catch {
            modelStates[id] = .failed(error.localizedDescription)
        }
        #endif
    }

    func delete(_ id: String) async {
        #if canImport(MLXFoundationModels)
        let model = mlxModel(for: id)
        await model.evict()
        let url = model.weightsLocation(model.modelID)
        try? FileManager.default.removeItem(at: url)
        if let repo = Repo.ID(rawValue: id) {
            try? FileManager.default.removeItem(at: HubCache.default.repoDirectory(repo: repo, kind: .model))
        }
        mlxModels[id] = nil
        modelStates[id] = .notDownloaded
        #endif
    }

    /// Frees GPU memory, e.g. when the app moves to background.
    func unloadModels() async {
        #if canImport(MLXFoundationModels)
        await MLXLanguageModel.evictAll()
        #endif
    }
}
