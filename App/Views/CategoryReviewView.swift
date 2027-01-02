import SwiftData
import SwiftUI

/// Drill-down screen for inspecting and AI-reviewing merchants *inside* a single category
/// (e.g., separating Electricity = Essential from Netflix / Gemini = Subscription inside `Bills & Utilities`).
struct CategoryReviewView: View {
    let category: SpendCategory

    @Query(sort: \LedgerEntry.date, order: .reverse) private var allEntries: [LedgerEntry]
    @State private var classifications = MerchantClassificationStore.loadAll()
    @State private var reviewResult: CategoryReviewResult?
    @State private var isReviewing = false
    @State private var editing: LedgerEntry?

    private var categoryEntries: [LedgerEntry] {
        allEntries.filter { $0.kind == .debit && $0.category == category }
    }

    private var merchants: [CategoryMerchantSummary] {
        CategoryReviewer.summarize(
            category: category,
            entries: allEntries.map(\.snapshot),
            classifications: classifications
        )
    }

    private var tierBreakdown: [(tier: SpendTier, total: Double)] {
        CategoryReviewer.tierTotals(from: merchants)
    }

    private var totalSpent: Double {
        merchants.reduce(0.0) { $0 + $1.total }
    }

    private var supportsReview: Bool {
        SpendTier.supportsReview(for: category)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: DS.Spacing.md) {
                summaryHeroCard
                if supportsReview {
                    aiReviewCard
                }
                merchantsCard
                recentEntriesCard
            }
            .padding(.horizontal, DS.Spacing.md)
            .padding(.bottom, 40)
        }
        .background(DS.Palette.canvas)
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { entry in
            NavigationStack { EntryEditorView(draft: EntryDraft(entry: entry), existing: entry) }
        }
    }

    // MARK: - Hero + Essential vs Subscription Split

    private var summaryHeroCard: some View {
        DSCard(radius: DS.Radius.lg) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.sm) {
                    DSCategoryIcon(category: category, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Money.format(totalSpent))
                            .font(.system(.title, design: .rounded, weight: .bold))
                            .monospacedDigit()
                        Text("\(categoryEntries.count) transaction\(categoryEntries.count == 1 ? "" : "s") across \(merchants.count) merchant\(merchants.count == 1 ? "" : "s")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                if supportsReview && totalSpent > 0 && !tierBreakdown.isEmpty {
                    // Stacked proportional split bar
                    GeometryReader { geo in
                        HStack(spacing: 3) {
                            ForEach(tierBreakdown, id: \.tier) { item in
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(item.tier.color)
                                    .frame(width: max((item.total / totalSpent) * (geo.size.width - CGFloat(tierBreakdown.count - 1) * 3), 6))
                            }
                        }
                    }
                    .frame(height: 10)

                    // Exact deterministic totals legend
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                        ForEach(tierBreakdown, id: \.tier) { item in
                            HStack(spacing: 6) {
                                Circle().fill(item.tier.color).frame(width: 8, height: 8)
                                Text(item.tier.title)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer(minLength: 4)
                                Text(Money.format(item.total))
                                    .font(.caption.bold())
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - AI Review Card

    private var aiReviewCard: some View {
        DSCard(radius: DS.Radius.lg) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack {
                    Label("AI Category Review", systemImage: "sparkles")
                        .font(DS.Typography.sectionTitle)
                        .foregroundStyle(DS.Palette.brand)
                    Spacer()
                    if !merchants.isEmpty {
                        Button {
                            Task { await runReview() }
                        } label: {
                            if isReviewing {
                                ProgressView().controlSize(.small)
                            } else {
                                Text(reviewResult?.headline == nil ? "Review" : "Re-run")
                                    .font(.caption.bold())
                            }
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                        .disabled(isReviewing)
                    }
                }

                if let result = reviewResult {
                    if let headline = result.headline {
                        Text(headline)
                            .font(.subheadline.bold())
                    }
                    ForEach(Array(result.tips.enumerated()), id: \.offset) { idx, tip in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .top, spacing: 8) {
                                Text("\(idx + 1)")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.white)
                                    .frame(width: 20, height: 20)
                                    .background(DS.Palette.brand, in: .circle)
                                Text(tip.suggestion)
                                    .font(.subheadline.weight(.medium))
                            }
                            Text("Why: \(tip.why)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.leading, 28)
                        }
                    }
                    if result.tips.isEmpty && result.error == nil {
                        Text("Everything here looks essential or minimal — no cuts recommended.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let err = result.error {
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(DS.Palette.caution)
                    }
                    if result.error == nil {
                        Text("Generated on device · \(result.engineUsed) · tap any merchant pill below to override")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(SpendTier.reviewSubtitle(for: category))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Merchants with one-tap tier override

    private var merchantsCard: some View {
        DSCard(radius: DS.Radius.lg) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                DSSectionHeader(title: "Breakdown by merchant")
                if merchants.isEmpty {
                    Text("No expenses recorded in \(category.title) yet.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(merchants) { m in
                        HStack(alignment: .center, spacing: DS.Spacing.xs) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(m.merchant)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    Text("\(m.count)x")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    if supportsReview {
                                        if !m.sublabel.isEmpty {
                                            Text(m.sublabel)
                                                .font(.caption2.weight(.medium))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Color.secondary.opacity(0.12), in: .capsule)
                                        }
                                        Menu {
                                            ForEach(SpendTier.assignableCases(for: category)) { choice in
                                                Button {
                                                    MerchantClassificationStore.setUserOverride(
                                                        merchant: m.merchant,
                                                        tier: choice,
                                                        sublabel: m.sublabel
                                                    )
                                                    classifications = MerchantClassificationStore.loadAll()
                                                } label: {
                                                    Label(choice.title, systemImage: choice.symbol)
                                                }
                                            }
                                        } label: {
                                            HStack(spacing: 3) {
                                                Image(systemName: m.tier.symbol)
                                                    .font(.system(size: 9))
                                                Text(m.tier.title)
                                                    .font(.caption2.bold())
                                            }
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(m.tier.color.opacity(0.14), in: .capsule)
                                            .foregroundStyle(m.tier.color)
                                        }
                                    }
                                }
                            }
                            Spacer()
                            Text(Money.format(m.total))
                                .font(.subheadline.bold())
                                .monospacedDigit()
                        }
                        if m.id != merchants.last?.id {
                            Divider()
                        }
                    }
                }
            }
        }
    }

    // MARK: - Recent transactions

    private var recentEntriesCard: some View {
        DSCard(radius: DS.Radius.lg) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                DSSectionHeader(title: "Transactions")
                if categoryEntries.isEmpty {
                    Text("No transactions in this category.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(categoryEntries.prefix(15)) { entry in
                        Button { editing = entry } label: {
                            EntryRow(entry: entry)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func runReview() async {
        isReviewing = true
        defer { isReviewing = false }
        let res = await CategoryReviewer.review(category: category, merchants: merchants)
        classifications = MerchantClassificationStore.loadAll()
        reviewResult = res
    }
}
