import Foundation
import Testing
@testable import FinancePlanner

struct DateParsingTests {
    @Test func parsesIndianDayFirstAndISODates() {
        let cal = Calendar.current
        let iso = ExtractedTransaction.parseDateString("2026-12-26")
        #expect(iso != nil)
        #expect(cal.component(.day, from: iso!) == 26)
        #expect(cal.component(.month, from: iso!) == 12)
        #expect(cal.component(.year, from: iso!) == 2026)

        let ddmmyy = ExtractedTransaction.parseDateString("26/12/26")
        #expect(ddmmyy != nil)
        #expect(cal.component(.day, from: ddmmyy!) == 26)
        #expect(cal.component(.month, from: ddmmyy!) == 12)

        let ddMMMyy = ExtractedTransaction.parseDateString("23-Dec-26")
        #expect(ddMMMyy != nil)
        #expect(cal.component(.day, from: ddMMMyy!) == 23)
        #expect(cal.component(.month, from: ddMMMyy!) == 12)
    }

    @Test func rejectsEmptyOrOutOfRangeDates() {
        #expect(ExtractedTransaction.parseDateString("") == nil)
        #expect(ExtractedTransaction.parseDateString("   ") == nil)
        #expect(ExtractedTransaction.parseDateString("not-a-date") == nil)
    }
}

struct InsightsCalculatorTests {
    @Test func excludesMidnightDateOnlyEntriesFromTimeBuckets() {
        let cal = Calendar(identifier: .gregorian)
        let midnight = cal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 0, minute: 0, second: 0))!
        let evening = cal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 19, minute: 30, second: 0))!
        let entries = [
            EntrySnapshot(amount: 500, kind: .debit, category: .food, merchant: "Cafe", date: midnight),
            EntrySnapshot(amount: 300, kind: .debit, category: .food, merchant: "Cafe", date: evening),
        ]
        let snap = InsightsCalculator.compute(entries: entries, goals: [], calendar: cal, now: evening)
        #expect(snap.debitCount == 2)
        #expect(snap.timedEntryCount == 1)
        #expect(snap.hasEnoughOverallData == false)
        #expect(snap.hasEnoughTimeData == false)
        #expect(snap.timeBuckets.first(where: { $0.bucket == .night })?.total == 0)
        #expect(snap.timeBuckets.first(where: { $0.bucket == .evening })?.total == 300)
    }

    @Test func ranksCategoriesAndMerchantsAccurately() {
        let cal = Calendar(identifier: .gregorian)
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 14, minute: 0))!
        let entries = [
            EntrySnapshot(amount: 1_000, kind: .debit, category: .food, merchant: "Bistro", date: now),
            EntrySnapshot(amount: 500, kind: .debit, category: .food, merchant: "Bistro", date: now),
            EntrySnapshot(amount: 500, kind: .debit, category: .shopping, merchant: "Store", date: now),
        ]
        let snap = InsightsCalculator.compute(entries: entries, goals: [], calendar: cal, now: now)
        #expect(snap.hasEnoughOverallData == true)
        #expect(snap.totalSpent == 2_000)
        #expect(snap.topCategories.first?.category == .food)
        #expect(snap.topCategories.first?.total == 1_500)
        #expect(snap.topMerchants.first?.name == "Bistro")
        #expect(snap.topMerchants.first?.count == 2)
    }
}

struct BudgetCalculatorTests {
    @Test func rollsGoalsForwardAndComputesPace() {
        let cal = Calendar(identifier: .gregorian)
        let nov = cal.date(from: DateComponents(year: 2026, month: 11, day: 1))!
        let dec10 = cal.date(from: DateComponents(year: 2026, month: 12, day: 10))!
        let goals = [
            GoalSnapshot(monthKey: MonthKey.key(for: nov, calendar: cal), category: nil, limit: 30_000),
            GoalSnapshot(monthKey: MonthKey.key(for: nov, calendar: cal), category: .food, limit: 5_000),
        ]
        let entries = [
            EntrySnapshot(amount: 6_000, kind: .debit, category: .food, merchant: "Swiggy", date: dec10),
            EntrySnapshot(amount: 4_000, kind: .debit, category: .groceries, merchant: "Blinkit", date: dec10),
            EntrySnapshot(amount: 50_000, kind: .credit, category: .transfers, merchant: "Salary", date: dec10),
        ]
        let s = BudgetCalculator.summary(for: dec10, entries: entries, goals: goals, calendar: cal, now: dec10)
        #expect(s.goal == 30_000)
        #expect(s.spent == 10_000)
        #expect(s.income == 50_000)
        #expect(s.remaining == 20_000)
        #expect(s.status == .onTrack)
        #expect(s.daysLeft == 22)
        #expect(s.categories.first(where: { $0.category == .food })?.limit == 5_000)
    }

    @Test func flagsOverBudget() {
        let cal = Calendar(identifier: .gregorian)
        let d = cal.date(from: DateComponents(year: 2026, month: 12, day: 15))!
        let goals = [GoalSnapshot(monthKey: "2026-12", category: nil, limit: 5_000)]
        let entries = [EntrySnapshot(amount: 6_500, kind: .debit, category: .shopping, merchant: "Amazon", date: d)]
        let s = BudgetCalculator.summary(for: d, entries: entries, goals: goals, calendar: cal, now: d)
        #expect(s.status == .over)
        #expect(s.dailySafeToSpend == 0)
    }

    @Test func excludesPocketMoneyFromBudgetsAndInsights() {
        let cal = Calendar(identifier: .gregorian)
        let d = cal.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: 12))!
        let goals = [GoalSnapshot(monthKey: "2027-01", category: nil, limit: 10_000)]
        let entries = [
            EntrySnapshot(amount: 1_500, kind: .debit, category: .food, merchant: "Lunch", date: d, isExcluded: false),
            EntrySnapshot(amount: 5_000, kind: .debit, category: .transfers, merchant: "Pocket Money", date: d, isExcluded: true),
        ]
        let summary = BudgetCalculator.summary(for: d, entries: entries, goals: goals, calendar: cal, now: d)
        #expect(summary.spent == 1_500)
        #expect(summary.transactionCount == 1)

        let insights = InsightsCalculator.compute(entries: entries, goals: goals, calendar: cal, now: d)
        #expect(insights.totalSpent == 1_500)
        #expect(insights.debitCount == 1)
    }
}

struct SecurityGuardrailsTests {
    @Test func shortcutURLValidatorAllowsOnlyICloudShortcuts() {
        #expect(ShortcutURLValidator.validatedURL(from: "https://www.icloud.com/shortcuts/abc123") != nil)
        #expect(ShortcutURLValidator.validatedURL(from: "https://icloud.com/shortcuts/xyz") != nil)
        #expect(ShortcutURLValidator.validatedURL(from: "http://www.icloud.com/shortcuts/abc123") == nil)
        #expect(ShortcutURLValidator.validatedURL(from: "https://evil.com/shortcuts/abc123") == nil)
        #expect(ShortcutURLValidator.validatedURL(from: "https://www.icloud.com/drive/abc") == nil)
        #expect(ShortcutURLValidator.validatedURL(from: "javascript:alert(1)") == nil)
    }

    @Test func amountGroundingDetectsHallucinations() {
        let sms = "Sent Rs.1,450.50\nFrom Example Bank A/C *1234\nTo TEST CAFE\nOn 29/12/26"
        #expect(ExtractedTransaction.isAmountGrounded(amount: 1450.50, in: sms) == true)
        #expect(ExtractedTransaction.isAmountGrounded(amount: 9999.00, in: sms) == false)
        #expect(ExtractedTransaction.isAmountGrounded(amount: -10, in: sms) == false)
    }

    @Test func rejectsFutureScheduledDebitAlerts() {
        let cal = Calendar(identifier: .gregorian)
        let today = cal.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 12))!
        let futureSMS = "Alert: INR.299.00 will be debited on 03/01/2027 from Example Bank Card 0000 for App Subscription"
        #expect(ExtractedTransaction.isFutureOrReminderText(futureSMS) == true)

        let extracted = ExtractedTransaction(
            isTransaction: true,
            amount: 299,
            direction: "debit",
            merchant: "App Subscription",
            category: "bills",
            date: "2027-01-03",
            account: "0000",
            balance: 0
        )
        #expect(extracted.toParsed(sourceText: futureSMS, referenceDate: today, calendar: cal) == nil)
        // Also rejected strictly by future date even without reminder phrasing.
        #expect(extracted.toParsed(sourceText: "Debited INR 299", referenceDate: today, calendar: cal) == nil)
        // Same-day completed debit still passes.
        let completed = ExtractedTransaction(
            isTransaction: true, amount: 299, direction: "debit",
            merchant: "App Subscription", category: "bills",
            date: "2027-01-01", account: "0000", balance: 0
        )
        #expect(completed.toParsed(sourceText: "Debited INR 299 on 01/01/2027", referenceDate: today, calendar: cal) != nil)
    }

    @MainActor @Test func csvExporterNeutralizesFormulaInjection() {
        let entry = LedgerEntry(amount: 100, kind: .debit, category: .other, merchant: "=HYPERLINK(\"http://evil.com\")", note: "+1+1")
        let csv = CSVExporter.makeCSV(entries: [entry], currencyCode: "INR")
        #expect(csv.contains("\"'=HYPERLINK"))
        #expect(csv.contains("'+1+1"))
    }

    @Test func pledgeEngineEvaluatesWinAndMissDeterministically() {
        let cal = Calendar(identifier: .gregorian)
        let yesterday = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12))!
        let today = cal.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 9))!
        let pledge = DailyPledge(
            dateKey: PledgeEngine.dateKey(for: yesterday, calendar: cal),
            title: "No Cafe today",
            reason: "Test",
            kind: .avoidMerchant,
            targetMerchant: "Cafe",
            targetCategoryRaw: nil,
            targetLimit: nil,
            status: .active,
            actualSpend: nil,
            praiseMessage: nil,
            engineUsed: "Test"
        )
        var winState = PledgeState(activePledge: pledge)
        let changedWin = PledgeEngine.evaluateIfDue(state: &winState, entries: [], calendar: cal, now: today)
        #expect(changedWin == true)
        #expect(winState.currentStreak == 1)
        #expect(winState.totalWins == 1)

        var missState = PledgeState(activePledge: pledge)
        let spend = EntrySnapshot(amount: 200, kind: .debit, category: .food, merchant: "Test Cafe", date: yesterday)
        let changedMiss = PledgeEngine.evaluateIfDue(state: &missState, entries: [spend], calendar: cal, now: today)
        #expect(changedMiss == true)
        #expect(missState.currentStreak == 0)
        #expect(missState.totalWins == 0)
    }
}

struct CategoryReviewerTests {
    @MainActor @Test func aggregatesMerchantsAndRespectsTierTotals() {
        let now = Date.now
        let entries = [
            EntrySnapshot(amount: 2_400, kind: .debit, category: .bills, merchant: "Electricity Board", date: now),
            EntrySnapshot(amount: 649, kind: .debit, category: .bills, merchant: "Netflix", date: now),
            EntrySnapshot(amount: 1_950, kind: .debit, category: .bills, merchant: "Google Gemini", date: now),
            EntrySnapshot(amount: 500, kind: .debit, category: .food, merchant: "Cafe", date: now),
        ]
        let saved: [String: MerchantClassification] = [
            "electricity board": MerchantClassification(tier: .essential, sublabel: "Electricity", isUserOverride: true),
            "netflix": MerchantClassification(tier: .subscription, sublabel: "Streaming", isUserOverride: false),
            "google gemini": MerchantClassification(tier: .subscription, sublabel: "AI Tool", isUserOverride: false),
        ]
        let merchants = CategoryReviewer.summarize(category: .bills, entries: entries, classifications: saved)
        #expect(merchants.count == 3)
        #expect(merchants.first?.merchant == "Electricity Board")
        #expect(merchants.first?.isUserOverride == true)
        let totals = CategoryReviewer.tierTotals(from: merchants)
        #expect(totals.first(where: { $0.tier == .essential })?.total == 2_400)
        #expect(totals.first(where: { $0.tier == .subscription })?.total == 2_599)
    }
}
