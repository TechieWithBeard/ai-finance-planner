import SwiftData
import SwiftUI

/// 100% on-device "Ask your spends" screen powered by NLEmbedding + vDSP vector search + deterministic Swift math.
struct AskFinanceView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var question = ""
    @State private var indexedCount = 0
    @State private var isWorking = false
    @State private var answers: [FinanceQueryAnswer] = []
    @FocusState private var inputFocused: Bool

    private static let suggestions = [
        "How much did I spend on food this month?",
        "Total spent on coffee or snacks",
        "Biggest expense this month",
        "How many transactions today?",
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: DS.Spacing.md) {
                        // Local vector index status pill
                        HStack(spacing: 6) {
                            Image(systemName: "waveform.path.ecg")
                                .foregroundStyle(DS.Palette.brand)
                            Text("Indexed \(indexedCount) transactions · NLEmbedding + vDSP")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, DS.Spacing.sm)
                        .padding(.vertical, 6)
                        .background(DS.Palette.card, in: .capsule)
                        .overlay { Capsule().strokeBorder(DS.Palette.hairline, lineWidth: 1) }

                        if answers.isEmpty {
                            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                Text("Try asking")
                                    .font(DS.Typography.sectionTitle)
                                ForEach(Self.suggestions, id: \.self) { s in
                                    Button {
                                        question = s
                                        Task { await submit() }
                                    } label: {
                                        HStack {
                                            Text(s)
                                                .font(.subheadline)
                                                .foregroundStyle(.primary)
                                            Spacer()
                                            Image(systemName: "arrow.up.right")
                                                .font(.caption.bold())
                                                .foregroundStyle(DS.Palette.brand)
                                        }
                                        .padding(DS.Spacing.sm)
                                        .background(DS.Palette.card, in: .rect(cornerRadius: DS.Radius.md, style: .continuous))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                                                .strokeBorder(DS.Palette.hairline, lineWidth: 1)
                                        }
                                    }
                                    .buttonStyle(DSBounceButtonStyle())
                                }
                            }
                            .padding(.top, DS.Spacing.xs)
                        }

                        ForEach(answers) { answer in
                            AnswerCard(answer: answer)
                        }
                    }
                    .padding(DS.Spacing.md)
                }

                Divider()

                // Input bar
                HStack(spacing: DS.Spacing.xs) {
                    TextField("Ask about your spending…", text: $question)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, DS.Spacing.sm)
                        .padding(.vertical, 10)
                        .background(DS.Palette.card, in: .capsule)
                        .overlay { Capsule().strokeBorder(DS.Palette.hairline, lineWidth: 1) }
                        .focused($inputFocused)
                        .submitLabel(.send)
                        .onSubmit { Task { await submit() } }

                    Button {
                        Task { await submit() }
                    } label: {
                        if isWorking {
                            ProgressView()
                                .frame(width: 40, height: 40)
                        } else {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 34))
                                .foregroundStyle(question.trimmingCharacters(in: .whitespaces).isEmpty ? Color.secondary : DS.Palette.brand)
                        }
                    }
                    .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty || isWorking)
                }
                .padding(.horizontal, DS.Spacing.md)
                .padding(.vertical, DS.Spacing.sm)
                .background(DS.Palette.canvas)
            }
            .background(DS.Palette.canvas)
            .navigationTitle("Ask AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .task {
                indexedCount = LocalVectorStore.syncIndex(context: context)
            }
        }
    }

    private func submit() async {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        isWorking = true
        inputFocused = false
        question = ""
        let answer = await FinanceQueryEngine.ask(q, context: context)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
            answers.insert(answer, at: 0)
        }
        isWorking = false
    }
}

private struct AnswerCard: View {
    let answer: FinanceQueryAnswer
    @State private var showMatches = false

    var body: some View {
        DSCard(radius: DS.Radius.lg) {
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text(answer.question)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                if let error = answer.error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(DS.Palette.caution)
                } else {
                    Text(answer.headlineValue)
                        .font(DS.Typography.heroAmount)
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.brand)
                        .contentTransition(.numericText())

                    Text(answer.summaryText)
                        .font(.subheadline)
                        .foregroundStyle(.primary)

                    HStack(spacing: DS.Spacing.xs) {
                        Text(answer.engineUsed)
                        if answer.usedVectorSearch {
                            Text("· Vector match")
                        }
                        Text("· Exact Swift math")
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)

                    if !answer.matchedEntries.isEmpty {
                        Divider().padding(.vertical, 2)
                        DisclosureGroup("Matched transactions (\(answer.matchedEntries.count))", isExpanded: $showMatches) {
                            VStack(spacing: 8) {
                                ForEach(answer.matchedEntries.prefix(15)) { entry in
                                    EntryRow(entry: entry)
                                }
                            }
                            .padding(.top, 6)
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
            }
        }
    }
}
