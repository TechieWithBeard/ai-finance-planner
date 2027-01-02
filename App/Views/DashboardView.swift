import Charts
import SwiftData
import SwiftUI

struct DashboardView: View {
    @Environment(AppRouter.self) private var router
    @Query(sort: \LedgerEntry.date, order: .reverse) private var entries: [LedgerEntry]
    @Query private var goals: [BudgetGoal]
    @State private var monthOffset = 0
    @State private var editing: LedgerEntry?
    @State private var pledgeState = PledgeState.load()

    private var monthDate: Date {
        Calendar.current.date(byAdding: .month, value: monthOffset, to: .now) ?? .now
    }

    private var monthEntries: [LedgerEntry] {
        let interval = Calendar.current.dateInterval(of: .month, for: monthDate)!
        return entries.filter { interval.contains($0.date) }
    }

    private var summary: MonthSummary {
        BudgetCalculator.summary(
            for: monthDate,
            entries: monthEntries.map(\.snapshot),
            goals: goals.map { GoalSnapshot(monthKey: $0.monthKey, category: $0.category, limit: $0.limit) })
    }

    private var reviewCount: Int { entries.filter(\.needsReview).count }

    var body: some View {
        let summary = summary
        NavigationStack {
            ScrollView {
                VStack(spacing: DS.Spacing.md) {
                    monthPicker
                    HeroCard(summary: summary)
                    QuickActions()
                    if pledgeState.activePledge != nil || pledgeState.pendingCelebration != nil {
                        DailyPledgeCard(state: $pledgeState)
                    } else if let tip = AppSettings.todaysTip {
                        DailyTipCard(tip: tip, engine: AppSettings.dailyTipEngine)
                    }
                    if reviewCount > 0 { reviewBanner }
                    if !monthEntries.isEmpty { PaceChart(entries: monthEntries.map(\.snapshot), summary: summary) }
                    CategoryBreakdown(categories: summary.categories)
                    recentSection
                }
                .padding(.horizontal, DS.Spacing.md)
                .padding(.bottom, 96) // clear floating Liquid Glass tab bar cleanly
            }
            .background(DS.Palette.canvas)
            .navigationTitle("Overview")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { router.sheet = .ask } label: {
                        Image(systemName: "sparkles")
                    }
                    .accessibilityLabel("Ask AI")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Scan a bill", systemImage: "doc.text.viewfinder") { router.sheet = .scan }
                        Button("Paste bank SMS", systemImage: "message") { router.sheet = .pasteSMS }
                        Button("Ask your spends", systemImage: "sparkles") { router.sheet = .ask }
                        Button("Add manually", systemImage: "square.and.pencil") { router.sheet = .add }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(item: $editing) { entry in
                NavigationStack { EntryEditorView(draft: EntryDraft(entry: entry), existing: entry) }
            }
            .onAppear { pledgeState = PledgeState.load() }
            .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
                pledgeState = PledgeState.load()
            }
        }
    }

    private var monthPicker: some View {
        HStack {
            Button { withAnimation { monthOffset -= 1 } } label: { Image(systemName: "chevron.left") }
            Spacer()
            Text(monthDate, format: .dateTime.month(.wide).year())
                .font(DS.Typography.cardTitle)
            Spacer()
            Button { withAnimation { monthOffset += 1 } } label: { Image(systemName: "chevron.right") }
                .disabled(monthOffset >= 0)
        }
        .buttonStyle(.borderless)
        .padding(.top, DS.Spacing.xxs)
    }

    private var reviewBanner: some View {
        Button { router.tab = .activity } label: {
            Label("\(reviewCount) auto-captured \(reviewCount == 1 ? "entry needs" : "entries need") a quick review",
                  systemImage: "exclamationmark.bubble.fill")
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(DS.Spacing.md)
                .background(DS.Palette.caution.opacity(0.14), in: .rect(cornerRadius: DS.Radius.md, style: .continuous))
                .foregroundStyle(DS.Palette.caution)
        }
        .buttonStyle(DSBounceButtonStyle())
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            DSSectionHeader(title: "Recent", actionTitle: "See all") {
                router.tab = .activity
            }
            if monthEntries.isEmpty {
                DSCard {
                    VStack(spacing: DS.Spacing.xs) {
                        Image(systemName: "tray")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("No transactions yet").font(DS.Typography.cardTitle)
                        Text("Scan a bill, paste a bank SMS, or set up SMS automation in Settings.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DS.Spacing.md)
                }
            } else {
                DSCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(monthEntries.prefix(6)) { entry in
                            Button { editing = entry } label: { EntryRow(entry: entry) }
                                .buttonStyle(.plain)
                                .padding(.horizontal, DS.Spacing.md)
                                .padding(.vertical, DS.Spacing.sm - 2)
                            if entry.id != monthEntries.prefix(6).last?.id { Divider().padding(.leading, 64) }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Hero

private struct HeroCard: View {
    let summary: MonthSummary

    var body: some View {
        DSCard(radius: DS.Radius.xl, padding: DS.Spacing.lg) {
            HStack(spacing: DS.Spacing.lg) {
                ZStack {
                    SpendRing(
                        progress: summary.progress,
                        timeProgress: summary.timeProgress,
                        status: summary.status,
                        lineWidth: 15,
                        showMascot: false
                    )
                    VStack(spacing: 2) {
                        Text(Money.format(summary.spent, compact: true))
                            .font(DS.Typography.heroAmount)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                        if let goal = summary.goal {
                            Text("of \(Money.format(goal, compact: true))")
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text("spent").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(24)
                }
                .frame(width: 150, height: 150)

                VStack(alignment: .leading, spacing: DS.Spacing.xs + 2) {
                    DSStatusBadge(status: summary.status)
                        .fixedSize(horizontal: true, vertical: false)

                    HStack(alignment: .center, spacing: DS.Spacing.xs) {
                        VStack(alignment: .leading, spacing: DS.Spacing.xs + 2) {
                            if let remaining = summary.remaining {
                                DSMetricTile(label: remaining >= 0 ? "Left" : "Over by", value: Money.format(abs(remaining)))
                            }
                            if let daily = summary.dailySafeToSpend {
                                DSMetricTile(label: "Safe / day", value: Money.format(daily.rounded()))
                            }
                        }
                        Spacer(minLength: 0)
                        DSWidgetMascot(status: summary.status, size: 64, animateTrigger: true)
                    }

                    HStack(spacing: DS.Spacing.md) {
                        DSMetricTile(label: "Projected", value: Money.format(summary.projectedSpend.rounded(), compact: true))
                        DSMetricTile(label: "Days left", value: "\(summary.daysLeft)")
                    }
                }
            }
        }
    }
}

private struct DailyTipCard: View {
    let tip: String
    let engine: String

    var body: some View {
        DSCard(radius: DS.Radius.md, padding: DS.Spacing.sm) {
            HStack(alignment: .top, spacing: DS.Spacing.xs) {
                Image(systemName: "lightbulb.fill")
                    .font(.subheadline)
                    .foregroundStyle(DS.Palette.caution)
                    .padding(7)
                    .background(DS.Palette.caution.opacity(0.14), in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tip of the day")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                    Text(tip)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

private struct QuickActions: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        HStack(spacing: DS.Spacing.sm) {
            DSQuickActionButton(title: "Scan bill", symbol: "doc.text.viewfinder", color: DS.Palette.info) {
                router.sheet = .scan
            }
            DSQuickActionButton(title: "Paste SMS", symbol: "message.fill", color: DS.Palette.onTrack) {
                router.sheet = .pasteSMS
            }
            DSQuickActionButton(title: "Add", symbol: "plus", color: DS.Palette.accentPurple) {
                router.sheet = .add
            }
        }
    }
}

// MARK: - Pace chart

private struct PaceChart: View {
    let entries: [EntrySnapshot]
    let summary: MonthSummary

    private struct Point: Identifiable {
        let day: Int
        let total: Double
        var id: Int { day }
    }

    private var points: [Point] {
        var perDay: [Int: Double] = [:]
        for e in entries where e.kind == .debit {
            perDay[Calendar.current.component(.day, from: e.date), default: 0] += e.amount
        }
        var running = 0.0
        return (1...summary.dayOfMonth).map { day in
            running += perDay[day] ?? 0
            return Point(day: day, total: running)
        }
    }

    var body: some View {
        DSCard(radius: DS.Radius.lg) {
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                DSSectionHeader(title: "Spending pace")
                Chart {
                    ForEach(points) { p in
                        AreaMark(x: .value("Day", p.day), y: .value("Spent", p.total))
                            .foregroundStyle(summary.status.color.opacity(0.16).gradient)
                        LineMark(x: .value("Day", p.day), y: .value("Spent", p.total))
                            .foregroundStyle(summary.status.color)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .interpolationMethod(.monotone)
                    }
                    if let goal = summary.goal {
                        LineMark(x: .value("Day", 1), y: .value("Ideal", goal / Double(summary.daysInMonth)), series: .value("s", "ideal"))
                            .foregroundStyle(.secondary.opacity(0.7))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        LineMark(x: .value("Day", summary.daysInMonth), y: .value("Ideal", goal), series: .value("s", "ideal"))
                            .foregroundStyle(.secondary.opacity(0.7))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        RuleMark(y: .value("Limit", goal))
                            .foregroundStyle(DS.Palette.over.opacity(0.55))
                            .annotation(position: .top, alignment: .leading) {
                                Text("Budget limit").font(.caption2.bold()).foregroundStyle(DS.Palette.over)
                            }
                    }
                }
                .chartXScale(domain: 1...summary.daysInMonth)
                .chartYAxis { AxisMarks { v in AxisValueLabel { if let d = v.as(Double.self) { Text(Money.format(d, compact: true)) } } } }
                .frame(height: 155)
            }
        }
    }
}

// MARK: - Categories

private struct CategoryBreakdown: View {
    let categories: [CategorySpend]

    var body: some View {
        DSCard(radius: DS.Radius.lg) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                DSSectionHeader(title: "By category")
                if categories.isEmpty {
                    Text("Spending by category will appear here.").font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(categories) { item in
                    NavigationLink {
                        CategoryReviewView(category: item.category)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: DS.Spacing.xs) {
                                DSCategoryIcon(category: item.category, size: 28)
                                Text(item.category.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                                Spacer()
                                Text(Money.format(item.spent)).font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(.primary)
                                if let limit = item.limit {
                                    Text("/ \(Money.format(limit, compact: true))").font(.caption).foregroundStyle(.secondary)
                                }
                                Image(systemName: "chevron.right")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.tertiary)
                            }
                            if let limit = item.limit, limit > 0 {
                                ProgressView(value: min(item.progress, 1))
                                    .tint(item.progress > 1 ? DS.Palette.over : item.progress > 0.85 ? DS.Palette.caution : item.category.color)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Row

struct EntryRow: View {
    let entry: LedgerEntry

    var body: some View {
        HStack(spacing: DS.Spacing.sm) {
            DSCategoryIcon(category: entry.category, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(entry.displayTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if entry.needsReview {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(DS.Palette.caution)
                    }
                    if entry.isExcluded {
                        Text("Excluded")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.14), in: .capsule)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 4) {
                    Image(systemName: entry.source.symbol)
                    if Self.isMidnight(entry.date) {
                        Text(entry.date, format: .dateTime.day().month(.abbreviated))
                    } else {
                        Text(entry.date, format: .dateTime.day().month(.abbreviated).hour().minute())
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Text((entry.kind == .credit ? "+" : "−") + Money.format(entry.amount))
                .font(.system(.subheadline, design: .rounded, weight: .bold))
                .monospacedDigit()
                .strikethrough(entry.isExcluded, color: .secondary)
                .foregroundStyle(entry.isExcluded ? .secondary : (entry.kind == .credit ? DS.Palette.onTrack : .primary))
        }
        .contentShape(.rect)
    }

    private static func isMidnight(_ date: Date) -> Bool {
        let comps = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        return comps.hour == 0 && comps.minute == 0 && comps.second == 0
    }
}
