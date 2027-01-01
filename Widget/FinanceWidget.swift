import SwiftData
import SwiftUI
import WidgetKit

struct SpendTimelineEntry: TimelineEntry {
    let date: Date
    let summary: MonthSummary
}

struct SpendProvider: TimelineProvider {
    func placeholder(in context: Context) -> SpendTimelineEntry {
        SpendTimelineEntry(date: .now, summary: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (SpendTimelineEntry) -> Void) {
        let summary = context.isPreview ? .sample : SharedStore.container.mainContext.monthSummary()
        completion(SpendTimelineEntry(date: .now, summary: summary))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SpendTimelineEntry>) -> Void) {
        let summary = SharedStore.container.mainContext.monthSummary()
        let entry = SpendTimelineEntry(date: .now, summary: summary)
        // Refresh every hour so "days left", "safe/day", and ring transitions stay accurate.
        let nextHour = Calendar.current.date(byAdding: .hour, value: 1, to: .now) ?? .now.addingTimeInterval(3600)
        completion(Timeline(entries: [entry], policy: .after(nextHour)))
    }
}

struct FinanceWidget: Widget {
    let kind = "FinanceWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SpendProvider()) { entry in
            FinanceWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Monthly Spend")
        .description("Track your monthly spending goal, safe daily spend and top categories.")
        .supportedFamilies([
            .systemSmall, .systemMedium, .systemLarge,
            .accessoryCircular, .accessoryRectangular, .accessoryInline,
        ])
    }
}

struct FinanceWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SpendTimelineEntry

    var body: some View {
        switch family {
        case .systemSmall: SmallWidgetView(summary: entry.summary)
        case .systemMedium: MediumWidgetView(summary: entry.summary)
        case .systemLarge: LargeWidgetView(summary: entry.summary)
        case .accessoryCircular: CircularLockView(summary: entry.summary)
        case .accessoryRectangular: RectangularLockView(summary: entry.summary)
        case .accessoryInline: InlineLockView(summary: entry.summary)
        default: SmallWidgetView(summary: entry.summary)
        }
    }
}

// MARK: - Home screen widgets

private struct SmallWidgetView: View {
    let summary: MonthSummary

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs - 2) {
            HStack(alignment: .center) {
                ZStack {
                    SpendRing(
                        progress: summary.progress,
                        timeProgress: summary.timeProgress,
                        status: summary.status,
                        lineWidth: 7,
                        showMascot: false
                    )
                    Text(summary.goal != nil ? "\(Int(min(summary.progress, 9.99) * 100))%" : "—")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                .frame(width: 54, height: 54)
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 2) {
                    BudgetMascotView(status: summary.status, size: 54, animated: false)
                    HStack(spacing: 2) {
                        Text("\(summary.daysLeft)d")
                            .font(.caption2.bold())
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("left").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
            Text(Money.format(summary.spent, compact: true))
                .font(DS.Typography.widgetAmount)
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let goal = summary.goal {
                Text("of \(Money.format(goal, compact: true))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("Set a goal").font(.caption2).foregroundStyle(.secondary)
            }
            if let daily = summary.dailySafeToSpend {
                Text("\(Money.format(daily.rounded(), compact: true))/day safe")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(summary.status.color)
                    .contentTransition(.numericText())
            }
        }
        .widgetURL(URL(string: "financeplanner://overview"))
    }
}

private struct MediumWidgetView: View {
    let summary: MonthSummary

    var body: some View {
        HStack(spacing: DS.Spacing.md) {
            ZStack {
                SpendRing(
                    progress: summary.progress,
                    timeProgress: summary.timeProgress,
                    status: summary.status,
                    lineWidth: 11,
                    showMascot: false
                )
                VStack(spacing: 0) {
                    Text(Money.format(summary.spent, compact: true))
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    if let goal = summary.goal {
                        Text("of \(Money.format(goal, compact: true))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(16)
            }
            .frame(width: 110, height: 110)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    DSStatusBadge(status: summary.status, compact: true)
                    Spacer()
                    BudgetMascotView(status: summary.status, size: 44, animated: false)
                    Text("\(summary.daysLeft)d left").font(.caption2).foregroundStyle(.secondary)
                }

                if let daily = summary.dailySafeToSpend {
                    HStack(spacing: 4) {
                        Text("Safe/day").font(.caption2).foregroundStyle(.secondary)
                        Text(Money.format(daily.rounded(), compact: true))
                            .font(.caption.bold())
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                }

                Divider()

                ForEach(summary.categories.prefix(2)) { item in
                    HStack(spacing: 6) {
                        Image(systemName: item.category.symbol)
                            .font(.caption2)
                            .foregroundStyle(item.category.color)
                            .frame(width: 14)
                        Text(item.category.shortTitle).font(.caption2).lineLimit(1)
                        Spacer()
                        Text(Money.format(item.spent, compact: true))
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                }

                Spacer(minLength: 0)

                HStack(spacing: DS.Spacing.xs) {
                    Link(destination: URL(string: "financeplanner://scan")!) {
                        Label("Scan", systemImage: "doc.text.viewfinder")
                            .font(.caption2.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(DS.Palette.brand.opacity(0.15), in: .capsule)
                            .foregroundStyle(DS.Palette.brand)
                    }
                    Link(destination: URL(string: "financeplanner://add")!) {
                        Label("Add", systemImage: "plus")
                            .font(.caption2.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(Color.secondary.opacity(0.15), in: .capsule)
                    }
                }
            }
        }
    }
}

private struct LargeWidgetView: View {
    let summary: MonthSummary

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            MediumWidgetView(summary: summary)
            Divider()
            Text("Top categories")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            ForEach(summary.categories.prefix(5)) { item in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        DSCategoryIcon(category: item.category, size: 22)
                        Text(item.category.title).font(.caption.weight(.medium))
                        Spacer()
                        Text(Money.format(item.spent, compact: true))
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                        if let limit = item.limit {
                            Text("/ \(Money.format(limit, compact: true))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let limit = item.limit, limit > 0 {
                        ProgressView(value: min(item.progress, 1))
                            .tint(item.progress > 1 ? DS.Palette.over : item.category.color)
                    }
                }
            }
            Spacer(minLength: 0)
            let pledgeState = PledgeState.load()
            if let pledge = pledgeState.activePledge {
                HStack(spacing: 6) {
                    Image(systemName: "target")
                        .font(.caption2.bold())
                        .foregroundStyle(DS.Palette.brand)
                    Text(pledge.title)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .foregroundStyle(.primary)
                    Spacer()
                    if pledgeState.currentStreak > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "flame.fill")
                                .font(.system(size: 9, weight: .bold))
                            Text("\(pledgeState.currentStreak)d")
                                .font(.caption2.bold())
                                .monospacedDigit()
                        }
                        .foregroundStyle(DS.Palette.caution)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Palette.brand.opacity(0.12), in: .rect(cornerRadius: 10))
            } else if let tip = AppSettings.todaysTip {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "lightbulb.fill")
                        .font(.caption2)
                        .foregroundStyle(DS.Palette.caution)
                    Text(tip)
                        .font(.caption2.weight(.medium))
                        .lineLimit(2)
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Palette.caution.opacity(0.12), in: .rect(cornerRadius: 10))
            }
            HStack {
                Text("Today: \(Money.format(summary.todaySpent, compact: true))")
                Spacer()
                Text("Projected: \(Money.format(summary.projectedSpend.rounded(), compact: true))")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Lock screen widgets

private struct CircularLockView: View {
    let summary: MonthSummary

    var body: some View {
        Gauge(value: min(summary.progress, 1)) {
            Text(summary.status.mascotEmoji)
        } currentValueLabel: {
            Text(summary.goal != nil ? "\(Int(min(summary.progress, 9.99) * 100))" : "—")
                .font(.caption2.bold())
                .contentTransition(.numericText())
        }
        .gaugeStyle(.accessoryCircular)
        .privacySensitive()
        .widgetURL(URL(string: "financeplanner://overview"))
    }
}

private struct RectangularLockView: View {
    let summary: MonthSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(summary.status.mascotEmoji).font(.caption2)
                Text(summary.goal != nil ? "\(Money.format(summary.spent, compact: true)) / \(Money.format(summary.goal!, compact: true))" : Money.format(summary.spent, compact: true))
                    .font(.headline)
                    .widgetAccentable()
                    .contentTransition(.numericText())
            }
            if summary.goal != nil {
                ProgressView(value: min(summary.progress, 1))
            }
            if let daily = summary.dailySafeToSpend {
                Text("\(Money.format(daily.rounded(), compact: true))/day · \(summary.daysLeft)d left")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .privacySensitive()
        .widgetURL(URL(string: "financeplanner://overview"))
    }
}

private struct InlineLockView: View {
    let summary: MonthSummary

    var body: some View {
        Group {
            if let goal = summary.goal {
                Text("\(summary.status.mascotEmoji) \(Money.format(summary.spent, compact: true)) / \(Money.format(goal, compact: true))")
            } else {
                Text("\(summary.status.mascotEmoji) \(Money.format(summary.spent, compact: true)) spent")
            }
        }
        .privacySensitive()
    }
}

extension MonthSummary {
    static var sample: MonthSummary {
        MonthSummary(
            monthKey: MonthKey.current,
            monthStart: .now,
            spent: 18_450,
            income: 85_000,
            goal: 40_000,
            categories: [
                CategorySpend(category: .groceries, spent: 5_200, limit: 8_000),
                CategorySpend(category: .food, spent: 4_100, limit: 6_000),
                CategorySpend(category: .shopping, spent: 3_400, limit: 5_000),
                CategorySpend(category: .bills, spent: 2_850, limit: nil),
            ],
            daysInMonth: 31,
            dayOfMonth: 18,
            transactionCount: 24,
            todaySpent: 650
        )
    }
}
