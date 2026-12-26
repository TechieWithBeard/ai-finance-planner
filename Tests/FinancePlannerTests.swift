import Foundation
import Testing
@testable import FinancePlanner

struct SMSParserTests {
    @Test func parsesHDFCUPI() {
        let msg = "Rs.450.00 debited from A/c XX1234 on 24-12-26 to VPA swiggy@icici (UPI Ref No 436512345678). Not you? Call 18002586161 -HDFC Bank"
        let p = SMSParser.parse(msg)
        #expect(p != nil)
        #expect(p?.amount == 450)
        #expect(p?.kind == .debit)
        #expect(p?.merchant?.lowercased().contains("swiggy") == true)
        #expect(p?.category == .food)
        #expect(p?.account == "XX1234")
    }

    @Test func parsesICICICreditCardWithLimit() {
        let msg = "INR 2,499.00 spent on ICICI Bank Card XX9876 on 23-Dec-26 at AMAZON PAY IN. Avl Limit: INR 1,45,320.50."
        let p = SMSParser.parse(msg)
        #expect(p != nil)
        #expect(p?.amount == 2499)
        #expect(p?.kind == .debit)
        #expect(p?.category == .shopping)
        #expect(p?.balance == 145320.50)
    }

    @Test func parsesSBICredit() {
        let msg = "Dear Customer, Rs 25,000.00 credited to your A/c XXXX5678 on 01-12-26 by NEFT from ACME TECHNOLOGIES PVT LTD. Avl Bal Rs 82,310.20 -SBI"
        let p = SMSParser.parse(msg)
        #expect(p != nil)
        #expect(p?.amount == 25000)
        #expect(p?.kind == .credit)
        #expect(p?.balance == 82310.20)
    }

    @Test func ignoresOTPsAndReminders() {
        #expect(SMSParser.parse("Your OTP for Rs. 500 txn is 482910. Do not share.") == nil)
        #expect(SMSParser.parse("Your credit card bill of Rs. 12,400 is due on 05-01-27.") == nil)
        #expect(SMSParser.parse("Payment of Rs 399 failed due to insufficient balance.") == nil)
    }
}

struct ReceiptHeuristicsTests {
    @Test func prefersGrandTotalOverSubtotal() {
        let lines = [
            "BLUE TOKAI COFFEE",
            "TAX INVOICE",
            "Cappuccino   220.00",
            "Croissant    180.00",
            "Sub Total    400.00",
            "CGST 2.5%     10.00",
            "Grand Total  420.00",
        ]
        let p = ReceiptHeuristics.parse(lines: lines)
        #expect(p?.amount == 420)
        #expect(p?.merchant?.lowercased().contains("blue tokai") == true)
        #expect(p?.category == .food)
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
}
