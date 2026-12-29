import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Scan one or many bank/UPI SMS messages (pasted or imported from a .txt/.csv file)
/// using 100% on-device AI (`Apple Intelligence` or `MLX`) with no hardcoded rules.
struct PasteSMSView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AIService.self) private var ai

    @State private var text = ""
    @State private var showFileImporter = false
    @State private var isScanning = false
    @State private var progressCurrent = 0
    @State private var progressTotal = 0
    @State private var errorMessage: String?

    @State private var items: [ScannedItem] = []
    @State private var skippedNonTransactions = 0
    @State private var skippedDuplicates = 0
    @State private var savedCount: Int?

    struct ScannedItem: Identifiable {
        let id = UUID()
        let rawText: String
        var parsed: ParsedTransaction
        let engineUsed: String
        var isSelected: Bool = true
    }

    static let sampleBatch = """
        Rs.450.00 debited from A/c XX1234 on 24-12-26 to VPA swiggy@icici (UPI Ref No 436512345678). Not you? Call 18002586161 -HDFC Bank

        Your OTP for online transaction of Rs. 500 is 482910. Do not share this code with anyone.

        INR 2,499.00 spent on ICICI Bank Card XX9876 on 23-Dec-26 at AMAZON PAY IN. Avl Limit: INR 1,45,320.50.

        Dear Customer, Rs 25,000.00 credited to your A/c XXXX5678 on 01-12-26 by NEFT from ACME TECHNOLOGIES PVT LTD. Avl Bal Rs 82,310.20 -SBI
        """

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text)
                        .frame(minHeight: 140)
                        .font(.callout)
                    HStack(spacing: DS.Spacing.sm) {
                        PasteButton(payloadType: String.self) { strings in
                            text = strings.joined(separator: "\n\n")
                        }
                        .labelStyle(.titleAndIcon)
                        .buttonBorderShape(.capsule)

                        Button {
                            showFileImporter = true
                        } label: {
                            Label("Import file", systemImage: "doc.badge.plus")
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)

                        Spacer()

                        Button("Sample") {
                            text = Self.sampleBatch
                        }
                        .font(.caption.weight(.semibold))
                    }
                } header: {
                    Text("Single or multiple bank SMS")
                } footer: {
                    Text("iOS doesn't allow apps to read your Messages inbox directly. Paste one or many messages (separate with a blank line or ---), or import a .txt/.csv export. Everything is scanned locally with on-device AI.")
                }

                Section {
                    Button {
                        Task { await scanAll() }
                    } label: {
                        HStack(spacing: DS.Spacing.xs) {
                            if isScanning {
                                ProgressView()
                                Text("Scanning \(progressCurrent) of \(progressTotal) with AI…")
                            } else {
                                Image(systemName: "sparkles")
                                Text("Scan with on-device AI")
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isScanning)
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(DS.Palette.caution)
                            .font(.subheadline)
                    }
                }

                if let savedCount {
                    Section {
                        Label("Saved \(savedCount) \(savedCount == 1 ? "transaction" : "transactions") and updated your widgets.",
                              systemImage: "checkmark.circle.fill")
                            .foregroundStyle(DS.Palette.onTrack)
                    }
                }

                if !items.isEmpty || skippedNonTransactions > 0 || skippedDuplicates > 0 {
                    Section {
                        ForEach($items) { $item in
                            Button {
                                item.isSelected.toggle()
                            } label: {
                                HStack(spacing: DS.Spacing.sm) {
                                    Image(systemName: item.isSelected ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(item.isSelected ? DS.Palette.brand : .secondary)
                                        .font(.title3)
                                    DSCategoryIcon(category: item.parsed.category, size: 34)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.parsed.merchant ?? item.parsed.category.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        HStack(spacing: 4) {
                                            if let d = item.parsed.date {
                                                Text(d, format: .dateTime.day().month(.abbreviated))
                                                Text("·")
                                            }
                                            Text("\(item.parsed.category.title) · \(item.engineUsed)")
                                        }
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text((item.parsed.kind == .credit ? "+" : "−") + Money.format(item.parsed.amount))
                                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(item.parsed.kind == .credit ? DS.Palette.onTrack : .primary)
                                }
                            }
                            .buttonStyle(.plain)
                        }

                        if !items.isEmpty {
                            let selectedCount = items.filter(\.isSelected).count
                            Button {
                                saveSelected()
                            } label: {
                                Text("Save \(selectedCount) selected \(selectedCount == 1 ? "transaction" : "transactions")")
                                    .bold()
                                    .frame(maxWidth: .infinity)
                            }
                            .disabled(selectedCount == 0)
                        }
                    } header: {
                        Text("Detected transactions (\(items.count))")
                    } footer: {
                        let notes = [
                            skippedNonTransactions > 0 ? "\(skippedNonTransactions) non-transaction (OTP/promo/reminder) skipped" : nil,
                            skippedDuplicates > 0 ? "\(skippedDuplicates) duplicate already logged" : nil,
                        ].compactMap { $0 }
                        if !notes.isEmpty {
                            Text(notes.joined(separator: " · "))
                        }
                    }
                }
            }
            .navigationTitle("Scan Messages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.plainText, .commaSeparatedText],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    if let contents = try? String(contentsOf: url, encoding: .utf8) {
                        text = contents
                    } else {
                        errorMessage = "Couldn't read that file as UTF-8 text."
                    }
                }
            }
        }
    }

    private func scanAll() async {
        let messages = Self.splitMessages(text)
        guard !messages.isEmpty else { return }

        isScanning = true
        errorMessage = nil
        savedCount = nil
        items = []
        skippedNonTransactions = 0
        skippedDuplicates = 0
        progressCurrent = 0
        progressTotal = messages.count
        defer { isScanning = false }

        // Check AI availability upfront before looping.
        let engine = await ai.resolveEngine()
        guard engine != .unavailable else {
            errorMessage = "No on-device AI model is ready. Enable Apple Intelligence or download an MLX model in Settings."
            return
        }

        for msg in messages {
            progressCurrent += 1

            // Skip exact duplicates already saved in the database.
            let dupes = FetchDescriptor<LedgerEntry>(predicate: #Predicate { $0.rawText == msg })
            if ((try? context.fetchCount(dupes)) ?? 0) > 0 {
                skippedDuplicates += 1
                continue
            }

            let result = await ai.extract(.sms(msg))
            if let error = result.aiError {
                errorMessage = error
                break
            }
            if let parsed = result.parsed {
                items.append(ScannedItem(rawText: msg, parsed: parsed, engineUsed: result.engineUsed))
            } else {
                skippedNonTransactions += 1
            }
        }
    }

    private func saveSelected() {
        let selected = items.filter(\.isSelected)
        for item in selected {
            let entry = LedgerEntry(
                amount: item.parsed.amount,
                kind: item.parsed.kind,
                category: item.parsed.category,
                merchant: item.parsed.merchant ?? "",
                date: item.parsed.date ?? .now,
                source: .sms,
                rawText: item.rawText,
                accountHint: item.parsed.account,
                needsReview: false,
                confidence: item.parsed.confidence
            )
            context.insert(entry)
        }
        try? context.save()
        SharedStore.didChange()
        savedCount = selected.count
        items = []
        text = ""
    }

    /// Splits pasted text or an exported file into individual messages using blank lines or `---`.
    private static func splitMessages(_ raw: String) -> [String] {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n---\n", with: "\n\n")
        return normalized
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
