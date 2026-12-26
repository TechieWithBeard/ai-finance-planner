import Foundation

/// Curated list of open-weights models that fit on iPhone with MLX (4-bit quantised).
nonisolated struct LocalModelInfo: Identifiable, Hashable, Sendable {
    let id: String          // Hugging Face repo id
    let name: String
    let params: String
    let downloadGB: Double
    let minRAMGB: Int
    let note: String
    var recommended = false

    static let catalog: [LocalModelInfo] = [
        LocalModelInfo(id: "mlx-community/Qwen3-0.6B-4bit", name: "Qwen3 0.6B", params: "0.6B",
                       downloadGB: 0.35, minRAMGB: 4,
                       note: "Tiny and fast (~60 tok/s). Good for SMS, weaker on messy receipts."),
        LocalModelInfo(id: "mlx-community/Qwen3-1.7B-4bit", name: "Qwen3 1.7B", params: "1.7B",
                       downloadGB: 1.0, minRAMGB: 6,
                       note: "Best balance of accuracy and speed for receipts and SMS.", recommended: true),
        LocalModelInfo(id: "mlx-community/Qwen3.5-2B-4bit", name: "Qwen3.5 2B", params: "2B",
                       downloadGB: 1.3, minRAMGB: 8,
                       note: "Newer generation, stronger reasoning on long bills."),
        LocalModelInfo(id: "mlx-community/Llama-3.2-1B-Instruct-4bit", name: "Llama 3.2 1B", params: "1B",
                       downloadGB: 0.7, minRAMGB: 6,
                       note: "Solid English instruction following."),
        LocalModelInfo(id: "mlx-community/gemma-3-1b-it-qat-4bit", name: "Gemma 3 1B (QAT)", params: "1B",
                       downloadGB: 0.75, minRAMGB: 6,
                       note: "Quantisation-aware trained, accurate for its size."),
        LocalModelInfo(id: "mlx-community/Qwen3-4B-4bit", name: "Qwen3 4B", params: "4B",
                       downloadGB: 2.3, minRAMGB: 12,
                       note: "Highest accuracy. Pro models with 12 GB RAM only."),
    ]

    static func info(for id: String) -> LocalModelInfo? { catalog.first { $0.id == id } }

    static var deviceRAMGB: Double {
        Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
    }

    var fitsDevice: Bool { LocalModelInfo.deviceRAMGB + 0.5 >= Double(minRAMGB) }
}
