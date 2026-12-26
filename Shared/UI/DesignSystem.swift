import SwiftUI
import UIKit

/// Single source of truth for spacing, corner radii, adaptive WCAG-AA colors,
/// typography, and reusable UI components shared across the app and widgets.
enum DS {
    enum Spacing {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let sm: CGFloat = 12
        static let md: CGFloat = 16
        static let lg: CGFloat = 20
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    enum Radius {
        static let sm: CGFloat = 10
        static let md: CGFloat = 16
        static let lg: CGFloat = 22
        static let xl: CGFloat = 28
        static let pill: CGFloat = 999
    }

    /// Industry-validated fintech palette (Slate + Emerald + Amber + Red + Royal Blue)
    /// tuned for WCAG AA contrast in both Light and Dark Mode.
    /// Marked `nonisolated` because SwiftUI's `AsyncRenderer` resolves dynamic colors off the main actor.
    nonisolated enum Palette {
        static let canvas = dynamic(light: 0xF4F6F9, dark: 0x0B0F14)
        static let card = dynamic(light: 0xFFFFFF, dark: 0x141B23)
        static let hairline = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.10)
                : UIColor(red: 0.06, green: 0.09, blue: 0.16, alpha: 0.08)
        })

        static let brand = dynamic(light: 0x0D7C66, dark: 0x2DD4BF)
        static let brandDeep = dynamic(light: 0x0B5345, dark: 0x14B8A6)
        static let onTrack = dynamic(light: 0x15803D, dark: 0x4ADE80)
        static let caution = dynamic(light: 0xB45309, dark: 0xFBBF24)
        static let over = dynamic(light: 0xDC2626, dark: 0xF87171)
        static let info = dynamic(light: 0x1D4ED8, dark: 0x60A5FA)
        static let accentPurple = dynamic(light: 0x6D28D9, dark: 0xA78BFA)

        static func widgetBackdrop(for scheme: ColorScheme) -> LinearGradient {
            if scheme == .dark {
                return LinearGradient(
                    colors: [
                        Color(hex: 0x0B1220),
                        Color(hex: 0x0D2E33),
                        Color(hex: 0x091A22),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            } else {
                return LinearGradient(
                    colors: [
                        Color(hex: 0xE6F4F1),
                        Color(hex: 0xDCEAF7),
                        Color(hex: 0xEDF2F7),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }

        private static func dynamic(light: UInt32, dark: UInt32) -> Color {
            Color(UIColor { traits in
                traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
            })
        }
    }

    enum Typography {
        static let heroAmount = Font.system(size: 28, weight: .bold, design: .rounded)
        static let widgetAmount = Font.system(size: 22, weight: .bold, design: .rounded)
        static let cardTitle = Font.system(.headline, design: .rounded, weight: .semibold)
        static let sectionTitle = Font.system(.headline, design: .rounded, weight: .bold)
        static let metricValue = Font.system(.subheadline, design: .rounded, weight: .bold)
        static let metricLabel = Font.caption.weight(.medium)
        static let badge = Font.system(.caption2, design: .rounded, weight: .bold)
    }
}

nonisolated private extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0
        )
    }
}

nonisolated private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: 1.0
        )
    }
}

// MARK: - Mood / Status Helpers

extension BudgetStatus {
    var color: Color {
        switch self {
        case .noGoal: DS.Palette.brand
        case .onTrack: DS.Palette.onTrack
        case .caution: DS.Palette.caution
        case .over: DS.Palette.over
        }
    }

    var label: String {
        switch self {
        case .noGoal: "No goal set"
        case .onTrack: "On track"
        case .caution: "Slow down"
        case .over: "Over budget"
        }
    }

    var symbol: String {
        switch self {
        case .noGoal: "target"
        case .onTrack: "checkmark.seal.fill"
        case .caution: "exclamationmark.triangle.fill"
        case .over: "flame.fill"
        }
    }

    /// Friendly mascot mood glyph used on the ring and widgets.
    var mascotEmoji: String {
        switch self {
        case .noGoal: "🎯"
        case .onTrack: "✨"
        case .caution: "⚡"
        case .over: "🔥"
        }
    }

    var cheerText: String {
        switch self {
        case .noGoal: "Set a goal to start tracking"
        case .onTrack: "Nice pace! Keep it up"
        case .caution: "Getting close to your limit"
        case .over: "Time to pause spending"
        }
    }
}

// MARK: - Reusable Components

struct DSCard<Content: View>: View {
    var radius: CGFloat = DS.Radius.lg
    var padding: CGFloat = DS.Spacing.md
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.Palette.card, in: .rect(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(DS.Palette.hairline, lineWidth: 1)
            }
    }
}

struct DSSectionHeader: View {
    let title: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(DS.Typography.sectionTitle)
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DS.Palette.brand)
            }
        }
    }
}

struct DSStatusBadge: View {
    let status: BudgetStatus
    var compact: Bool = false

    var body: some View {
        HStack(spacing: DS.Spacing.xxs) {
            Image(systemName: status.symbol)
                .font(compact ? .caption2.bold() : .caption.bold())
                .symbolEffect(.bounce, value: status)
            Text(status.label)
                .font(compact ? DS.Typography.badge : .caption.weight(.bold))
        }
        .foregroundStyle(status.color)
        .padding(.horizontal, compact ? DS.Spacing.xs : 10)
        .padding(.vertical, compact ? 3 : 5)
        .background(status.color.opacity(0.14), in: .capsule)
        .animation(.spring(response: 0.4, dampingFraction: 0.65), value: status)
    }
}

struct DSMetricTile: View {
    let label: String
    let value: String
    var valueColor: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(DS.Typography.metricLabel)
                .foregroundStyle(.secondary)
            Text(value)
                .font(DS.Typography.metricValue)
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }
}

struct DSCategoryIcon: View {
    let category: SpendCategory
    var size: CGFloat = 38

    var body: some View {
        Image(systemName: category.symbol)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(category.color.gradient, in: .circle)
            .shadow(color: category.color.opacity(0.28), radius: 4, y: 2)
    }
}

struct DSQuickActionButton: View {
    let title: String
    let symbol: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: DS.Spacing.xxs + 2) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .frame(width: 40, height: 40)
                    .background(color.opacity(0.16), in: .circle)
                Text(title)
                    .font(.caption.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DS.Spacing.sm)
            .foregroundStyle(color)
            .background(DS.Palette.card, in: .rect(cornerRadius: DS.Radius.md, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                    .strokeBorder(DS.Palette.hairline, lineWidth: 1)
            }
        }
        .buttonStyle(DSBounceButtonStyle())
    }
}

struct DSBounceButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .animation(.spring(response: 0.28, dampingFraction: 0.62), value: configuration.isPressed)
    }
}

/// Cute expressive status chip for widgets & hero card that gently wobbles on status changes.
struct DSWidgetMascot: View {
    let status: BudgetStatus
    var size: CGFloat = 24
    var animateTrigger: Bool = false

    @State private var bob = false

    var body: some View {
        ZStack {
            Circle()
                .fill(status.color.opacity(0.18))
            Text(status.mascotEmoji)
                .font(.system(size: size * 0.62))
                .rotationEffect(.degrees(bob ? 8 : -8))
                .scaleEffect(bob ? 1.12 : 0.96)
        }
        .frame(width: size, height: size)
        .shadow(color: status.color.opacity(0.35), radius: 5, y: 2)
        .onAppear {
            guard animateTrigger else { return }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                bob = true
            }
        }
        .onChange(of: status) { _, _ in
            withAnimation(.spring(response: 0.35, dampingFraction: 0.45)) {
                bob.toggle()
            }
        }
    }
}
