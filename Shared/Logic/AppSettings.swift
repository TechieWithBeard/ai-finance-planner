import Foundation

/// Which on-device ML/AI engine performs extraction and categorization.
nonisolated enum AIEngineChoice: String, CaseIterable, Identifiable, Sendable {
    case automatic
    case appleIntelligence
    case mlx

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "Automatic (AI)"
        case .appleIntelligence: "Apple Intelligence"
        case .mlx: "MLX local model"
        }
    }

    var detail: String {
        switch self {
        case .automatic: "Uses Apple Intelligence if available, otherwise your downloaded MLX model. No hardcoded rules."
        case .appleIntelligence: "Apple's ~3B on-device Foundation Model. Zero download."
        case .mlx: "Open-weights model running locally on GPU via MLX. Requires a one-time download."
        }
    }
}

/// Style of the custom vector mascot shown beside budget rings and on widgets.
nonisolated enum MascotStyle: String, CaseIterable, Identifiable, Sendable {
    case minimal
    case boy
    case girl

    var id: String { rawValue }

    var title: String {
        switch self {
        case .minimal: "Buddy"
        case .boy: "Boy"
        case .girl: "Girl"
        }
    }
}

/// Settings shared between the app, intents and widget via App Group defaults.
nonisolated enum AppSettings {
    static var defaults: UserDefaults { UserDefaults(suiteName: SharedStore.appGroup) ?? .standard }

    enum Key {
        static let currencyCode = "currencyCode"
        static let aiEngine = "aiEngine"
        static let mlxModelID = "mlxModelID"
        static let onboarded = "onboarded"
        static let backgroundScanEnabled = "backgroundScanEnabled"
        static let backgroundScanChargingOnly = "backgroundScanChargingOnly"
        static let shortcutShareURL = "shortcutShareURL"
        static let dailyTipText = "dailyTipText"
        static let dailyTipDateKey = "dailyTipDateKey"
        static let dailyTipEngine = "dailyTipEngine"
        static let mascotStyle = "mascotStyle"
        static let appLockEnabled = "appLockEnabled"
    }

    static var currencyCode: String {
        get { defaults.string(forKey: Key.currencyCode) ?? "INR" }
        set { defaults.set(newValue, forKey: Key.currencyCode) }
    }

    static var aiEngine: AIEngineChoice {
        get { defaults.string(forKey: Key.aiEngine).flatMap(AIEngineChoice.init(rawValue:)) ?? .automatic }
        set { defaults.set(newValue.rawValue, forKey: Key.aiEngine) }
    }

    static var mlxModelID: String {
        get { defaults.string(forKey: Key.mlxModelID) ?? "mlx-community/Qwen3-1.7B-4bit" }
        set { defaults.set(newValue, forKey: Key.mlxModelID) }
    }

    static var backgroundScanEnabled: Bool {
        get { defaults.object(forKey: Key.backgroundScanEnabled) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.backgroundScanEnabled) }
    }

    static var backgroundScanChargingOnly: Bool {
        get { defaults.bool(forKey: Key.backgroundScanChargingOnly) }
        set { defaults.set(newValue, forKey: Key.backgroundScanChargingOnly) }
    }

    static var shortcutShareURL: String {
        get { defaults.string(forKey: Key.shortcutShareURL) ?? "" }
        set { defaults.set(newValue, forKey: Key.shortcutShareURL) }
    }

    static var dailyTipText: String {
        get { defaults.string(forKey: Key.dailyTipText) ?? "" }
        set { defaults.set(newValue, forKey: Key.dailyTipText) }
    }

    static var dailyTipDateKey: String {
        get { defaults.string(forKey: Key.dailyTipDateKey) ?? "" }
        set { defaults.set(newValue, forKey: Key.dailyTipDateKey) }
    }

    static var dailyTipEngine: String {
        get { defaults.string(forKey: Key.dailyTipEngine) ?? "" }
        set { defaults.set(newValue, forKey: Key.dailyTipEngine) }
    }

    static var mascotStyle: MascotStyle {
        get { defaults.string(forKey: Key.mascotStyle).flatMap(MascotStyle.init(rawValue:)) ?? .boy }
        set { defaults.set(newValue.rawValue, forKey: Key.mascotStyle) }
    }

    static var appLockEnabled: Bool {
        get { defaults.bool(forKey: Key.appLockEnabled) }
        set { defaults.set(newValue, forKey: Key.appLockEnabled) }
    }

    /// Returns today's cached AI tip if it was generated today.
    static var todaysTip: String? {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        guard dailyTipDateKey == fmt.string(from: .now), !dailyTipText.isEmpty else { return nil }
        return dailyTipText
    }
}
