import SwiftData
import SwiftUI

/// Add / edit / review form. Used for manual entry and to confirm scanner & SMS results.
struct EntryEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State var draft: EntryDraft
    var existing: LedgerEntry?
    var onSaved: (() -> Void)?

    @FocusState private var amountFocused: Bool
    @State private var showImage = false

    var body: some View {
        Form {
            if draft.source != .manual, existing == nil {
                Section {
                    HStack {
                        Image(systemName: draft.confidence >= 0.75 ? "sparkles" : "exclamationmark.triangle.fill")
                            .foregroundStyle(draft.confidence >= 0.75 ? .purple : .orange)
                        VStack(alignment: .leading) {
                            Text(draft.confidence >= 0.75 ? "Extracted on device" : "Please double-check")
                                .font(.subheadline.weight(.semibold))
                            Text("Engine: \(draft.engineUsed ?? "On-device AI") · confidence \(Int(draft.confidence * 100))%")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section {
                HStack {
                    Text(Money.symbol()).font(.largeTitle.weight(.semibold)).foregroundStyle(.secondary)
                    TextField("0", text: $draft.amountText)
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .keyboardType(.decimalPad)
                        .focused($amountFocused)
                }
                Picker("Type", selection: $draft.kind) {
                    ForEach(EntryKind.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section("Details") {
                TextField("Merchant / payee", text: $draft.merchant)
                    .textInputAutocapitalization(.words)
                    .onSubmit {
                        guard draft.category == .other, !draft.merchant.isEmpty else { return }
                        Task {
                            if let predicted = await AIService.shared.classifyMerchant(draft.merchant) {
                                draft.category = predicted
                            }
                        }
                    }
                Picker("Category", selection: $draft.category) {
                    ForEach(SpendCategory.allCases) { c in
                        Label(c.title, systemImage: c.symbol).tag(c)
                    }
                }
                DatePicker("Date", selection: $draft.date, in: ...Date.now.addingTimeInterval(86_400))
                TextField("Note", text: $draft.note, axis: .vertical)
            }

            Section {
                Toggle("Exclude from budgets & insights", isOn: $draft.isExcluded)
            } footer: {
                Text("Keeps this transaction in Activity history, but excludes it from monthly totals, insights, pledges, and AI tips—ideal for pocket money or reimbursements.")
            }

            if let data = draft.receiptImage, let image = UIImage(data: data) {
                Section("Bill") {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 220)
                        .frame(maxWidth: .infinity)
                        .onTapGesture { showImage = true }
                }
            }

            if let raw = draft.rawText, !raw.isEmpty {
                Section("Source text") {
                    Text(raw).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }

            if let existing {
                Section {
                    Button("Delete transaction", role: .destructive) {
                        context.delete(existing)
                        try? context.save()
                        SharedStore.didChange()
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(existing == nil ? "New transaction" : "Edit")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save).disabled((draft.amount ?? 0) <= 0)
            }
        }
        .onAppear { if draft.amountText.isEmpty { amountFocused = true } }
        .fullScreenCover(isPresented: $showImage) {
            if let data = draft.receiptImage, let image = UIImage(data: data) {
                NavigationStack {
                    Image(uiImage: image).resizable().scaledToFit()
                        .toolbar { Button("Done") { showImage = false } }
                }
            }
        }
    }

    private func save() {
        if let existing {
            draft.apply(to: existing)
        } else if let entry = draft.makeEntry() {
            context.insert(entry)
        }
        try? context.save()
        SharedStore.didChange()
        onSaved?()
        dismiss()
    }
}
