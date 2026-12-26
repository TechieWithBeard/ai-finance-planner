import SwiftData
import SwiftUI

/// Monthly goals: overall limit + optional per-category limits. Goals roll over to future months.
struct GoalsView: View {
    @Environment(\.modelContext) private var context
    @Query private var goals: [BudgetGoal]
    @Query(sort: \LedgerEntry.date, order: .reverse) private var entries: [LedgerEntry]

    @State private var overallText = ""
    @State private var categoryTexts: [SpendCategory: String] = [:]
    @State private var savedBanner = false
    private let monthKey = MonthKey.current

    private var goalSnapshots: [GoalSnapshot] {
        goals.map { GoalSnapshot(monthKey: $0.monthKey, category: $0.category, limit: $0.limit) }
    }

    private var lastMonthSummary: MonthSummary? {
        guard let date = Calendar.current.date(byAdding: .month, value: -1, to: .now) else { return nil }
        let s = BudgetCalculator.summary(for: date, entries: entries.map(\.snapshot), goals: goalSnapshots)
        return s.transactionCount > 0 ? s : nil
    }

    private var categoryTotal: Double {
        categoryTexts.values.compactMap(Money.parse).reduce(0, +)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text(Money.symbol()).font(.title.weight(.semibold)).foregroundStyle(.secondary)
                        TextField("Monthly spending limit", text: $overallText)
                            .font(.title.weight(.bold))
                            .keyboardType(.numberPad)
                    }
                    if let last = lastMonthSummary {
                        suggestionRow(last)
                    }
                } header: {
                    Text("Overall goal · \(Date.now.formatted(.dateTime.month(.wide).year()))")
                } footer: {
                    Text("Goals carry forward automatically each month until you change them.")
                }

                Section {
                    ForEach(SpendCategory.allCases.filter { $0 != .transfers }) { category in
                        HStack {
                            Label(category.title, systemImage: category.symbol)
                                .foregroundStyle(category.color)
                                .labelStyle(.titleAndIcon)
                            Spacer()
                            TextField("No limit", text: binding(for: category))
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 120)
                        }
                    }
                } header: {
                    Text("Category limits (optional)")
                } footer: {
                    if let overall = Money.parse(overallText), categoryTotal > overall {
                        Text("Category limits add up to \(Money.format(categoryTotal)), more than your overall goal.")
                            .foregroundStyle(.orange)
                    } else if categoryTotal > 0 {
                        Text("Allocated \(Money.format(categoryTotal)) across categories.")
                    }
                }
            }
            .navigationTitle("Goals")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).bold()
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { hideKeyboard() }
                }
            }
            .onAppear(perform: load)
            .sensoryFeedback(.success, trigger: savedBanner)
            .overlay(alignment: .bottom) {
                if savedBanner {
                    Label("Goals saved", systemImage: "checkmark.circle.fill")
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.thinMaterial, in: .capsule)
                        .padding(.bottom, 20)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }

    private func suggestionRow(_ last: MonthSummary) -> some View {
        let suggested = (last.spent * 0.9 / 500).rounded() * 500
        return Button {
            overallText = String(Int(suggested))
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("Last month you spent \(Money.format(last.spent))")
                    .font(.subheadline)
                Text("Tap to set a 10% lower goal: \(Money.format(suggested))")
                    .font(.caption).foregroundStyle(.tint)
            }
        }
        .buttonStyle(.plain)
    }

    private func binding(for category: SpendCategory) -> Binding<String> {
        Binding(get: { categoryTexts[category] ?? "" }, set: { categoryTexts[category] = $0 })
    }

    private func load() {
        let resolved = BudgetCalculator.resolveGoals(for: monthKey, goals: goalSnapshots)
        overallText = resolved[nil].map { String(Int($0 ?? 0)) } ?? ""
        if overallText == "0" { overallText = "" }
        categoryTexts = [:]
        for case let (category?, limit) in resolved { categoryTexts[category] = String(Int(limit)) }
    }

    private func save() {
        context.setGoal(Money.parse(overallText) ?? 0, category: nil, monthKey: monthKey)
        for category in SpendCategory.allCases {
            context.setGoal(Money.parse(categoryTexts[category] ?? "") ?? 0, category: category, monthKey: monthKey)
        }
        try? context.save()
        SharedStore.didChange()
        hideKeyboard()
        withAnimation { savedBanner = true }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation { savedBanner = false }
        }
    }

    private func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
