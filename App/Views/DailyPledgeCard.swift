import SwiftUI

/// Gamified daily pledge card with yesterday's praise/celebration burst, flame streak,
/// 7-day habit dot strip, XP level bar, and unlocked badge pills.
struct DailyPledgeCard: View {
    @Binding var state: PledgeState
    @State private var celebrateBurst = false
    @State private var bounceTrigger = 0

    var body: some View {
        VStack(spacing: DS.Spacing.sm) {
            if let celebration = state.pendingCelebration {
                celebrationBanner(celebration)
            }
            if let pledge = state.activePledge {
                activePledgeView(pledge)
            }
        }
    }

    // MARK: - Yesterday's Praise / Soft Reset Banner

    private func celebrationBanner(_ result: DailyPledge) -> some View {
        let won = result.status == .won
        let accent = won ? DS.Palette.onTrack : DS.Palette.caution

        return DSCard(radius: DS.Radius.lg, padding: DS.Spacing.md) {
            ZStack {
                if won && celebrateBurst {
                    SparkleBurstView(color: accent)
                }
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    HStack(spacing: DS.Spacing.xs) {
                        Image(systemName: won ? "trophy.fill" : "arrow.clockwise.heart.fill")
                            .font(.title3.bold())
                            .foregroundStyle(accent)
                            .padding(8)
                            .background(accent.opacity(0.16), in: .circle)
                            .symbolEffect(.bounce, value: bounceTrigger)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(won ? "Pledge Complete! 🎉" : "Yesterday's Check-in")
                                .font(.subheadline.bold())
                                .foregroundStyle(accent)
                            Text(result.praiseMessage ?? "")
                                .font(.caption)
                                .foregroundStyle(.primary)
                        }
                        Spacer()
                        if won {
                            Text("+\(50 + min(state.currentStreak * 10, 50)) XP")
                                .font(.caption2.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(accent.opacity(0.16), in: .capsule)
                                .foregroundStyle(accent)
                        }
                    }

                    HStack {
                        Spacer()
                        Button(won ? "Claim & continue" : "Start fresh") {
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.78)) {
                                state.pendingCelebration = nil
                                state.save()
                            }
                        }
                        .font(.caption.bold())
                        .buttonStyle(.borderedProminent)
                        .tint(accent)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                    }
                }
            }
        }
        .sensoryFeedback(.success, trigger: bounceTrigger)
        .onAppear {
            if won {
                bounceTrigger += 1
                withAnimation(.easeOut(duration: 0.8)) {
                    celebrateBurst = true
                }
            }
        }
    }

    // MARK: - Today's Active Pledge

    private func activePledgeView(_ pledge: DailyPledge) -> some View {
        DSCard(radius: DS.Radius.lg, padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(alignment: .top) {
                    HStack(spacing: DS.Spacing.xs) {
                        Image(systemName: icon(for: pledge.kind))
                            .font(.subheadline.bold())
                            .foregroundStyle(DS.Palette.brand)
                            .padding(8)
                            .background(DS.Palette.brand.opacity(0.14), in: .circle)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("TODAY'S PLEDGE")
                                .font(.caption2.bold())
                                .foregroundStyle(DS.Palette.brand)
                            Text(pledge.title)
                                .font(.headline.bold())
                                .foregroundStyle(.primary)
                        }
                    }
                    Spacer()
                    // Streak pill
                    HStack(spacing: 3) {
                        Image(systemName: "flame.fill")
                            .font(.caption2.bold())
                            .foregroundStyle(state.currentStreak > 0 ? DS.Palette.caution : .secondary)
                        Text("\(state.currentStreak)d")
                            .font(.caption.bold())
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background((state.currentStreak > 0 ? DS.Palette.caution : Color.secondary).opacity(0.15), in: .capsule)
                    .foregroundStyle(state.currentStreak > 0 ? DS.Palette.caution : .secondary)
                }

                Text(pledge.reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                // 7-day habit dot strip
                let days = PledgeEngine.last7Days(state: state)
                HStack(spacing: 6) {
                    ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                        VStack(spacing: 3) {
                            ZStack {
                                Circle()
                                    .fill(dotFill(for: day.status))
                                    .frame(width: 24, height: 24)
                                if day.status == .won {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(.white)
                                } else if day.status == .active {
                                    Circle()
                                        .fill(DS.Palette.brand)
                                        .frame(width: 8, height: 8)
                                } else if day.status == .missed {
                                    Image(systemName: "minus")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Text(day.label)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 2)

                // Level & XP progress bar
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Lv.\(state.level) · \(state.levelTitle)")
                            .font(.caption2.bold())
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("\(state.xpIntoLevel)/\(state.xpForNextLevel) XP")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    ProgressView(value: state.levelProgress)
                        .tint(DS.Palette.brand)
                }

                // Unlocked badges row
                if !state.unlockedBadges.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(state.unlockedBadges) { badge in
                                Label(badge.title, systemImage: badge.symbol)
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(DS.Palette.caution.opacity(0.14), in: .capsule)
                                    .foregroundStyle(DS.Palette.caution)
                            }
                        }
                    }
                }
            }
        }
    }

    private func icon(for kind: PledgeKind) -> String {
        switch kind {
        case .avoidMerchant: "hand.raised.fill"
        case .avoidCategory: "shield.checkmark.fill"
        case .underDailyLimit: "target"
        }
    }

    private func dotFill(for status: PledgeStatus?) -> Color {
        switch status {
        case .won: DS.Palette.onTrack
        case .active: DS.Palette.brand.opacity(0.18)
        case .missed: Color.secondary.opacity(0.18)
        case nil: Color.secondary.opacity(0.10)
        }
    }
}

/// Lightweight pure-SwiftUI floating sparkle burst for pledge wins.
private struct SparkleBurstView: View {
    let color: Color
    @State private var spread = false

    private let vectors: [(CGFloat, CGFloat, CGFloat)] = [
        (-70, -34, 14), (72, -30, 12), (-44, 38, 10), (50, 34, 13), (0, -48, 11), (86, 6, 9), (-86, 8, 9),
    ]

    var body: some View {
        ZStack {
            ForEach(Array(vectors.enumerated()), id: \.offset) { _, v in
                Image(systemName: "sparkle")
                    .font(.system(size: v.2, weight: .bold))
                    .foregroundStyle(color.opacity(spread ? 0.0 : 0.9))
                    .offset(x: spread ? v.0 : 0, y: spread ? v.1 : 0)
                    .scaleEffect(spread ? 1.3 : 0.4)
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeOut(duration: 1.0)) {
                spread = true
            }
        }
    }
}
