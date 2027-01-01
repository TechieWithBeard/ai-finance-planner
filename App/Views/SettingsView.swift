import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(AIService.self) private var ai

    @State private var currencyCode = AppSettings.currencyCode
    @State private var engineChoice = AppSettings.aiEngine
    @State private var selectedModelID = AppSettings.mlxModelID
    @State private var backgroundScanEnabled = AppSettings.backgroundScanEnabled
    @State private var backgroundScanChargingOnly = AppSettings.backgroundScanChargingOnly
    @State private var appLockEnabled = AppSettings.appLockEnabled
    @State private var showResetConfirm = false
    @State private var exportURL: URL?
    @State private var toast: String?

    private static let currencies = ["INR", "USD", "EUR", "GBP", "AED", "SGD", "AUD", "CAD"]

    var body: some View {
        NavigationStack {
            Form {
                Section("General") {
                    Picker("Currency", selection: $currencyCode) {
                        ForEach(Self.currencies, id: \.self) { code in
                            Text("\(Money.symbol(code: code))  \(code)").tag(code)
                        }
                    }
                    .onChange(of: currencyCode) { _, newValue in
                        AppSettings.currencyCode = newValue
                        SharedStore.didChange()
                    }

                    Toggle("Face ID / Passcode lock", isOn: $appLockEnabled)
                        .onChange(of: appLockEnabled) { _, newValue in
                            AppSettings.appLockEnabled = newValue
                            if !newValue { AppLockManager.shared.lockIfEnabled() }
                        }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Mascot mood preview")
                            .font(.subheadline)
                        HStack(spacing: 0) {
                            ForEach([BudgetStatus.noGoal, .onTrack, .caution, .over], id: \.self) { mood in
                                VStack(spacing: 4) {
                                    BudgetMascotView(status: mood, size: 64, animated: true)
                                    Text(mood == .noGoal ? "Calm" : mood == .onTrack ? "Happy" : mood == .caution ? "Worried" : "Sad")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    NavigationLink {
                        SMSAutomationGuideView()
                    } label: {
                        Label("SMS automation setup", systemImage: "message.badge.waveform.fill")
                    }
                    Toggle("Background AI scan", isOn: $backgroundScanEnabled)
                        .onChange(of: backgroundScanEnabled) { _, newValue in
                            AppSettings.backgroundScanEnabled = newValue
                            BackgroundScanner.scheduleIfNeeded(context: context)
                        }
                    if backgroundScanEnabled {
                        Toggle("Only while charging", isOn: $backgroundScanChargingOnly)
                            .onChange(of: backgroundScanChargingOnly) { _, newValue in
                                AppSettings.backgroundScanChargingOnly = newValue
                                BackgroundScanner.scheduleIfNeeded(context: context)
                            }
                    }
                } header: {
                    Text("Automatic tracking")
                } footer: {
                    Text("Batches queued SMS alerts in a low-priority background task, pauses during Low Power Mode or high device heat, and skips wakeups when the queue is empty.")
                }

                Section {
                    Picker("Extraction engine", selection: $engineChoice) {
                        ForEach(AIEngineChoice.allCases) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }
                    .onChange(of: engineChoice) { _, newValue in
                        AppSettings.aiEngine = newValue
                    }

                    Text(engineChoice.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    LabeledContent("Apple Intelligence", value: ai.appleIntelligenceStatus)
                        .font(.subheadline)
                } header: {
                    Text("On-device AI")
                }

                Section {
                    if !AIService.mlxSupportedOnThisDevice {
                        Label("MLX runs on physical iPhones with Metal GPU (not the iOS Simulator). Apple Intelligence is used here.",
                              systemImage: "cpu")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(LocalModelInfo.catalog) { model in
                        MLXModelRow(
                            info: model,
                            isSelected: selectedModelID == model.id,
                            onSelect: {
                                selectedModelID = model.id
                                AppSettings.mlxModelID = model.id
                            }
                        )
                    }
                } header: {
                    HStack {
                        Text("MLX local models (4-bit)")
                        Spacer()
                        Text("\(LocalModelInfo.deviceRAMGB.formatted(.number.precision(.fractionLength(0)))) GB RAM")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Models are downloaded once from Hugging Face and run 100% locally on Apple Silicon GPU. Nothing leaves your iPhone.")
                }

                Section("Data") {
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label("Share exported CSV", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button("Export transactions (CSV)", systemImage: "tablecells.badge.ellipsis") {
                        exportCSV()
                    }
                    Button("Load sample data", systemImage: "sparkles.rectangle.stack") {
                        seedSampleData()
                    }
                    Button("Clear all transactions", systemImage: "trash", role: .destructive) {
                        showResetConfirm = true
                    }
                }
            }
            .navigationTitle("Settings")
            .task {
                for model in LocalModelInfo.catalog {
                    await ai.refreshState(model.id)
                }
            }
            .confirmationDialog("Delete all transactions?", isPresented: $showResetConfirm, titleVisibility: .visible) {
                Button("Delete all", role: .destructive, action: clearAll)
            } message: {
                Text("Monthly budget goals will be kept.")
            }
            .overlay(alignment: .bottom) {
                if let toast {
                    Text(toast)
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.thinMaterial, in: .capsule)
                        .padding(.bottom, 20)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }

    private func exportCSV() {
        let entries = (try? context.fetch(FetchDescriptor<LedgerEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        guard !entries.isEmpty else {
            showToast("No transactions to export")
            return
        }
        if let url = CSVExporter.writeTempFile(entries: entries, currencyCode: currencyCode) {
            exportURL = url
            showToast("CSV ready — tap Share exported CSV")
        } else {
            showToast("Couldn't create CSV file")
        }
    }

    private func seedSampleData() {
        let cal = Calendar.current
        let now = Date.now
        let samples: [(Int, Double, EntryKind, SpendCategory, String, EntrySource)] = [
            (0, 450, .debit, .food, "Swiggy", .sms),
            (-1, 1_840, .debit, .groceries, "Blinkit", .receipt),
            (-2, 320, .debit, .transport, "Uber", .sms),
            (-3, 2_499, .debit, .shopping, "Amazon Pay", .sms),
            (-4, 1_200, .debit, .fuel, "HPCL Petrol", .receipt),
            (-5, 649, .debit, .entertainment, "Netflix", .sms),
            (-6, 899, .debit, .bills, "Jio Postpaid", .sms),
            (-8, 18_000, .debit, .rent, "Monthly Rent", .manual),
            (-10, 85_000, .credit, .transfers, "Salary Credit", .sms),
        ]
        for (dayOffset, amount, kind, cat, merchant, source) in samples {
            let date = cal.date(byAdding: .day, value: dayOffset, to: now) ?? now
            context.insert(LedgerEntry(amount: amount, kind: kind, category: cat, merchant: merchant, date: date, source: source))
        }
        if context.allGoalSnapshots().isEmpty {
            let key = MonthKey.current
            context.setGoal(45_000, category: nil, monthKey: key)
            context.setGoal(6_000, category: .food, monthKey: key)
            context.setGoal(8_000, category: .groceries, monthKey: key)
            context.setGoal(5_000, category: .shopping, monthKey: key)
        }
        try? context.save()
        SharedStore.didChange()
        showToast("Sample data added")
    }

    private func clearAll() {
        try? context.delete(model: LedgerEntry.self)
        try? context.save()
        SharedStore.didChange()
        showToast("Transactions cleared")
    }

    private func showToast(_ message: String) {
        withAnimation { toast = message }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation { toast = nil }
        }
    }
}

private struct MLXModelRow: View {
    @Environment(AIService.self) private var ai
    let info: LocalModelInfo
    let isSelected: Bool
    let onSelect: () -> Void

    private var state: AIService.ModelState { ai.modelStates[info.id] ?? .notDownloaded }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Button(action: onSelect) {
                    HStack(spacing: 8) {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                        Text(info.name).font(.subheadline.weight(.semibold))
                        if info.recommended {
                            Text("Recommended")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.15), in: .capsule)
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                actionButton
            }

            Text(info.note)
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Text("\(info.params) · ~\(info.downloadGB.formatted(.number.precision(.fractionLength(2)))) GB · \(info.minRAMGB) GB+ RAM")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                if !info.fitsDevice {
                    Text("Tight for this device")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }

            if case .downloading = state {
                let progress = ai.downloadProgress(for: info.id)
                if let progress {
                    ProgressView(value: progress)
                } else {
                    ProgressView()
                }
            } else if case .failed(let message) = state {
                Text(message).font(.caption2).foregroundStyle(.red)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var actionButton: some View {
        switch state {
        case .ready:
            Button(role: .destructive) {
                Task { await ai.delete(info.id) }
            } label: {
                Image(systemName: "trash").font(.callout)
            }
            .buttonStyle(.borderless)
        case .downloading:
            Text("Downloading").font(.caption2).foregroundStyle(.secondary)
        case .unsupported:
            Text("Device only").font(.caption2).foregroundStyle(.secondary)
        case .notDownloaded, .failed:
            Button {
                Task { await ai.download(info.id) }
            } label: {
                Label("Get", systemImage: "arrow.down.circle").font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }
}
