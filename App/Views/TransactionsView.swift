import SwiftData
import SwiftUI

struct TransactionsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \LedgerEntry.date, order: .reverse) private var entries: [LedgerEntry]
    @State private var search = ""
    @State private var filter: SpendCategory?
    @State private var onlyReview = false
    @State private var editing: LedgerEntry?

    private var filtered: [LedgerEntry] {
        entries.filter { e in
            (filter == nil || e.category == filter)
                && (!onlyReview || e.needsReview)
                && (search.isEmpty || e.merchant.localizedCaseInsensitiveContains(search)
                    || e.note.localizedCaseInsensitiveContains(search)
                    || (e.rawText?.localizedCaseInsensitiveContains(search) ?? false))
        }
    }

    private var grouped: [(day: Date, items: [LedgerEntry])] {
        let groups = Dictionary(grouping: filtered) { Calendar.current.startOfDay(for: $0.date) }
        return groups.keys.sorted(by: >).map { ($0, groups[$0]!) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(grouped, id: \.day) { group in
                    Section {
                        ForEach(group.items) { entry in
                            Button { editing = entry } label: { EntryRow(entry: entry) }
                                .buttonStyle(.plain)
                                .swipeActions {
                                    Button("Delete", systemImage: "trash", role: .destructive) { delete(entry) }
                                }
                                .swipeActions(edge: .leading) {
                                    if entry.needsReview {
                                        Button("Looks good", systemImage: "checkmark") {
                                            entry.needsReview = false
                                            try? context.save()
                                        }
                                        .tint(.green)
                                    }
                                    Button(entry.isExcluded ? "Include" : "Exclude",
                                           systemImage: entry.isExcluded ? "eye" : "eye.slash") {
                                        entry.isExcluded.toggle()
                                        try? context.save()
                                        SharedStore.didChange()
                                    }
                                    .tint(entry.isExcluded ? .blue : .orange)
                                }
                        }
                    } header: {
                        HStack {
                            Text(group.day, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                            Spacer()
                            let total = group.items.filter { $0.kind == .debit }.reduce(0) { $0 + $1.amount }
                            Text(Money.format(total)).monospacedDigit()
                        }
                    }
                }
            }
            .overlay {
                if filtered.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .searchable(text: $search, prompt: "Merchant, note or SMS text")
            .navigationTitle("Activity")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Toggle("Needs review only", systemImage: "exclamationmark.circle", isOn: $onlyReview)
                        Picker("Category", selection: $filter) {
                            Text("All categories").tag(SpendCategory?.none)
                            ForEach(SpendCategory.allCases) { c in
                                Label(c.title, systemImage: c.symbol).tag(SpendCategory?.some(c))
                            }
                        }
                    } label: {
                        Image(systemName: filter == nil && !onlyReview
                              ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }
                }
            }
            .sheet(item: $editing) { entry in
                NavigationStack { EntryEditorView(draft: EntryDraft(entry: entry), existing: entry) }
            }
        }
    }

    private func delete(_ entry: LedgerEntry) {
        context.delete(entry)
        try? context.save()
        SharedStore.didChange()
    }
}
