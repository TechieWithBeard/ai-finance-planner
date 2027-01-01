import SwiftData
import SwiftUI

@main
struct FinancePlannerApp: App {
    @State private var router = AppRouter()
    @State private var ai = AIService.shared

    init() {
        BackgroundScanner.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(router)
                .environment(ai)
                .onOpenURL { router.handle($0) }
        }
        .modelContainer(SharedStore.container)
    }
}

/// Lightweight navigation state + deep links from widgets (financeplanner://scan, add, sms, goals).
@Observable
final class AppRouter {
    enum Tab: Hashable { case overview, activity, insights, goals, settings }

    enum Sheet: Identifiable {
        case scan, scanShared, add, pasteSMS, ask
        var id: Self { self }
    }

    var tab: Tab = .overview
    var sheet: Sheet?

    func handle(_ url: URL) {
        guard url.scheme == "financeplanner" else { return }
        switch url.host() {
        case "scan": sheet = .scan
        case "scan-shared": sheet = .scanShared
        case "add": sheet = .add
        case "sms": sheet = .pasteSMS
        case "ask": sheet = .ask
        case "goals": tab = .goals
        case "activity": tab = .activity
        case "settings": tab = .settings
        default: tab = .overview
        }
    }
}

struct RootView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var appLock = AppLockManager.shared

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            Tab("Overview", systemImage: "chart.pie.fill", value: AppRouter.Tab.overview) {
                DashboardView()
            }
            Tab("Activity", systemImage: "list.bullet.rectangle.fill", value: AppRouter.Tab.activity) {
                TransactionsView()
            }
            Tab("Insights", systemImage: "chart.bar.xaxis", value: AppRouter.Tab.insights) {
                InsightsView()
            }
            Tab("Goals", systemImage: "target", value: AppRouter.Tab.goals) {
                GoalsView()
            }
            Tab("Settings", systemImage: "gearshape.fill", value: AppRouter.Tab.settings) {
                SettingsView()
            }
        }
        .sheet(item: $router.sheet) { sheet in
            switch sheet {
            case .scan: ScanBillView()
            case .scanShared: ScanBillView(loadSharedImageOnAppear: true)
            case .add: NavigationStack { EntryEditorView(draft: EntryDraft()) }
            case .pasteSMS: PasteSMSView()
            case .ask: AskFinanceView()
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                SharedShareInbox.pruneStaleIfNeeded()
                SharedStore.pruneOldRawTexts(context: context)
                SharedStore.didChange()
                if appLock.isLocked {
                    Task { await appLock.unlock() }
                }
                Task {
                    await ReviewProcessor.processPending(context: context)
                    await DailyTipGenerator.refreshIfNeeded(context: context)
                }
            case .background:
                appLock.lockIfEnabled()
                // Free GPU/unified memory and batch pending SMS scans in a battery-safe BGProcessingTask.
                Task { await AIService.shared.unloadModels() }
                BackgroundScanner.scheduleIfNeeded(context: context)
            default:
                break
            }
        }
        .overlay {
            if appLock.isLocked {
                ZStack {
                    Color(.systemBackground).ignoresSafeArea()
                    VStack(spacing: 16) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(DS.Palette.brand)
                        Text("Finance Planner Locked")
                            .font(.title3.bold())
                        Text("Authenticate to view your private spending data.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        if let err = appLock.lastError {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32)
                        }
                        Button {
                            Task { await appLock.unlock() }
                        } label: {
                            Label("Unlock", systemImage: "faceid")
                                .frame(minWidth: 160)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .padding(.top, 8)
                    }
                }
            }
        }
        #if DEBUG
        .task {
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-seedDemo") && context.allGoalSnapshots().isEmpty {
                let cal = Calendar.current
                let now = Date.now
                let samples: [(Int, Double, EntryKind, SpendCategory, String, EntrySource, Bool)] = [
                    (0, 450, .debit, .food, "Swiggy", .sms, false),
                    (-1, 1_840, .debit, .groceries, "Blinkit", .receipt, false),
                    (-2, 320, .debit, .transport, "Uber", .sms, false),
                    (-3, 2_499, .debit, .shopping, "Amazon Pay", .sms, false),
                    (-4, 1_200, .debit, .fuel, "HPCL Petrol", .receipt, false),
                    (-5, 649, .debit, .entertainment, "Netflix", .sms, false),
                    (-6, 899, .debit, .bills, "Jio Postpaid", .sms, false),
                    (-7, 540, .debit, .food, "Unknown UPI", .sms, true),
                    (-8, 18_000, .debit, .rent, "Monthly Rent", .manual, false),
                    (-10, 85_000, .credit, .transfers, "Salary Credit", .sms, false),
                ]
                for (dayOffset, amount, kind, cat, merchant, source, review) in samples {
                    let date = cal.date(byAdding: .day, value: dayOffset, to: now) ?? now
                    context.insert(LedgerEntry(amount: amount, kind: kind, category: cat, merchant: merchant, date: date, source: source, needsReview: review, confidence: review ? 0.55 : 1.0))
                }
                let key = MonthKey.current
                context.setGoal(45_000, category: nil, monthKey: key)
                context.setGoal(6_000, category: .food, monthKey: key)
                context.setGoal(8_000, category: .groceries, monthKey: key)
                context.setGoal(5_000, category: .shopping, monthKey: key)
                context.setGoal(2_500, category: .bills, monthKey: key)
                try? context.save()
                SharedStore.didChange()
            }
            if let idx = args.firstIndex(of: "-tab"), idx + 1 < args.count {
                switch args[idx + 1] {
                case "activity": router.tab = .activity
                case "goals": router.tab = .goals
                case "settings": router.tab = .settings
                default: router.tab = .overview
                }
            }
            if let idx = args.firstIndex(of: "-sheet"), idx + 1 < args.count {
                switch args[idx + 1] {
                case "scan": router.sheet = .scan
                case "add": router.sheet = .add
                case "sms": router.sheet = .pasteSMS
                default: break
                }
            }
        }
        #endif
    }
}
