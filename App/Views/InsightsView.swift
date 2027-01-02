import Charts
import SwiftData
import SwiftUI

struct InsightsView: View {
    @Query(sort: \LedgerEntry.date, order: .reverse) private var entries: [LedgerEntry]
    @Query private var goals: [BudgetGoal]
    @Environment(AppRouter.self) private var router

    @State private var coachResult: CoachResult?
    @State private var isLoadingAdvice = false

    private var goalSnapshots: [GoalSnapshot] {
        goals.map { GoalSnapshot(monthKey: $0.monthKey, category: $0.category, limit: $0.limit) }
    }

    private var snapshot: InsightsSnapshot {
        InsightsCalculator.compute(entries: entries.map(\.snapshot), goals: goalSnapshots)
    }

    private var currentMonthSummary: MonthSummary {
        BudgetCalculator.summary(for: .now, entries: entries.map(\.snapshot), goals: goalSnapshots)
    }

    var body: some View {
        let snapshot = snapshot
        NavigationStack {
            ScrollView {
                VStack(spacing: DS.Spacing.md) {
                    aiCoachCard(snapshot)
                    timeOfDayCard(snapshot)
                    monthlyTrendCard(snapshot)
                    topSpendingCard(snapshot)
                }
                .padding(.horizontal, DS.Spacing.md)
                .padding(.bottom, 96)
            }
            .background(DS.Palette.canvas)
            .navigationTitle("Insights")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { router.sheet = .ask } label: {
                        Image(systemName: "sparkles")
                    }
                    .accessibilityLabel("Ask AI")
                }
            }
        }
    }

    // MARK: - AI Coach

    private func aiCoachCard(_ snapshot: InsightsSnapshot) -> some View {
        DSCard(radius: DS.Radius.lg) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack {
                    Label("AI Coach", systemImage: "sparkles")
                        .font(DS.Typography.sectionTitle)
                        .foregroundStyle(DS.Palette.brand)
                    Spacer()
                    if snapshot.hasEnoughOverallData {
                        Button {
                            Task { await loadAdvice(snapshot) }
                        } label: {
                            if isLoadingAdvice {
                                ProgressView().controlSize(.small)
                            } else {
                                Text(coachResult?.advice == nil ? "Get tips" : "Refresh")
                                    .font(.caption.bold())
                            }
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                        .disabled(isLoadingAdvice)
                    }
                }

                if !snapshot.hasEnoughOverallData {
                    learningView(
                        title: "I'm still learning your habits",
                        detail: "Log at least \(InsightsSnapshot.minEntriesForInsights) expenses (\(snapshot.debitCount) so far) and I'll generate personalized on-device tips.",
                        progress: Double(snapshot.debitCount) / Double(InsightsSnapshot.minEntriesForInsights)
                    )
                } else if let advice = coachResult?.advice {
                    Text(advice.headline)
                        .font(.subheadline.bold())
                        .foregroundStyle(.primary)
                    ForEach(Array(advice.tips.enumerated()), id: \.offset) { index, tip in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .top, spacing: DS.Spacing.xs) {
                                Text("\(index + 1)")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.white)
                                    .frame(width: 20, height: 20)
                                    .background(DS.Palette.brand, in: .circle)
                                Text(tip.suggestion)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                            }
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: "info.circle")
                                    .font(.caption2)
                                    .foregroundStyle(DS.Palette.brand)
                                    .padding(.top, 2)
                                Text("Why: \(tip.why)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.leading, 28)
                        }
                    }
                    if let engine = coachResult?.engineUsed {
                        Text("Generated on device · \(engine) · based on verified Swift totals")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else if let err = coachResult?.error {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(DS.Palette.caution)
                } else {
                    Text("Tap **Get tips** to analyze your top categories, merchants, and peak spending hours on device.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Time of day

    private func timeOfDayCard(_ snapshot: InsightsSnapshot) -> some View {
        DSCard(radius: DS.Radius.lg) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                DSSectionHeader(title: "When you spend")
                if !snapshot.hasEnoughTimeData {
                    learningView(
                        title: "Still learning your daily rhythm",
                        detail: "Need \(InsightsSnapshot.minTimedForTimeChart) expenses with timestamps (\(snapshot.timedEntryCount) so far). Date-only bank SMS are excluded so results stay accurate.",
                        progress: Double(snapshot.timedEntryCount) / Double(InsightsSnapshot.minTimedForTimeChart)
                    )
                } else {
                    if let peak = snapshot.peakTime {
                        Text("Most spending happens in the **\(peak.bucket.title.lowercased())** (\(peak.bucket.rangeLabel)) — \(Money.format(peak.total)).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Chart(snapshot.timeBuckets) { item in
                        BarMark(
                            x: .value("Time", item.bucket.title),
                            y: .value("Spent", item.total)
                        )
                        .foregroundStyle(
                            item.bucket == snapshot.peakTime?.bucket ? DS.Palette.brand : DS.Palette.info.opacity(0.55)
                        )
                        .cornerRadius(8)
                    }
                    .chartYAxis {
                        AxisMarks { v in
                            AxisValueLabel {
                                if let d = v.as(Double.self) { Text(Money.format(d, compact: true)) }
                            }
                        }
                    }
                    .frame(height: 165)

                    HStack(spacing: DS.Spacing.xs) {
                        ForEach(snapshot.timeBuckets) { item in
                            VStack(spacing: 2) {
                                Image(systemName: item.bucket.symbol)
                                    .font(.caption2)
                                    .foregroundStyle(item.bucket == snapshot.peakTime?.bucket ? DS.Palette.brand : .secondary)
                                Text("\(item.count)x")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Month-wise trend

    private func monthlyTrendCard(_ snapshot: InsightsSnapshot) -> some View {
        DSCard(radius: DS.Radius.lg) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                DSSectionHeader(title: "Month-wise spending")
                if !snapshot.hasEnoughMonthlyData {
                    learningView(
                        title: "Still learning monthly trends",
                        detail: "Once you have spending across \(InsightsSnapshot.minMonthsForTrendChart)+ months (\(snapshot.activeMonthCount) active so far), your trend chart will unlock here.",
                        progress: Double(snapshot.activeMonthCount) / Double(InsightsSnapshot.minMonthsForTrendChart)
                    )
                } else {
                    Chart(snapshot.monthlyTrend) { point in
                        BarMark(
                            x: .value("Month", point.label),
                            y: .value("Spent", point.spent)
                        )
                        .foregroundStyle(
                            (point.goal != nil && point.spent > point.goal!) ? DS.Palette.over : DS.Palette.brand
                        )
                        .cornerRadius(8)

                        if let goal = point.goal {
                            RuleMark(y: .value("Limit", goal))
                                .foregroundStyle(DS.Palette.over.opacity(0.45))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        }
                    }
                    .chartYAxis {
                        AxisMarks { v in
                            AxisValueLabel {
                                if let d = v.as(Double.self) { Text(Money.format(d, compact: true)) }
                            }
                        }
                    }
                    .frame(height: 165)
                }
            }
        }
    }

    // MARK: - Top spending

    private func topSpendingCard(_ snapshot: InsightsSnapshot) -> some View {
        DSCard(radius: DS.Radius.lg) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                DSSectionHeader(title: "Where you spend the most")
                if snapshot.topCategories.isEmpty {
                    Text("Your top categories and merchants will show up here as soon as you log expenses.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(snapshot.topCategories) { item in
                        if let cat = item.category {
                            NavigationLink {
                                CategoryReviewView(category: cat)
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: DS.Spacing.xs) {
                                        DSCategoryIcon(category: cat, size: 28)
                                        Text(item.name).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                                        Text("\(Int((item.share * 100).rounded()))%")
                                            .font(.caption2.bold())
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text(Money.format(item.total))
                                            .font(.subheadline.bold())
                                            .monospacedDigit()
                                            .foregroundStyle(.primary)
                                        Image(systemName: "chevron.right")
                                            .font(.caption2.bold())
                                            .foregroundStyle(.tertiary)
                                    }
                                    ProgressView(value: min(item.share, 1))
                                        .tint(cat.color)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !snapshot.topMerchants.isEmpty {
                        Divider().padding(.vertical, 4)
                        Text("Top merchants")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        ForEach(snapshot.topMerchants) { m in
                            HStack {
                                Text(m.name).font(.subheadline).lineLimit(1)
                                Text("· \(m.count)x").font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Text(Money.format(m.total))
                                    .font(.subheadline.weight(.semibold))
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
    }

    private func learningView(title: String, detail: String, progress: Double) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            HStack(spacing: 8) {
                Image(systemName: "brain.head.profile")
                    .font(.title3)
                    .foregroundStyle(DS.Palette.brand)
                Text(title)
                    .font(.subheadline.bold())
            }
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
            ProgressView(value: min(max(progress, 0.05), 1))
                .tint(DS.Palette.brand)
        }
        .padding(.vertical, 4)
    }

    private func loadAdvice(_ snapshot: InsightsSnapshot) async {
        isLoadingAdvice = true
        defer { isLoadingAdvice = false }
        coachResult = await InsightsCoach.generateAdvice(from: snapshot, currentMonth: currentMonthSummary)
    }
}
