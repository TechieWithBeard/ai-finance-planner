import Foundation
import SwiftData

/// Editable value used by the add/edit form and pre-filled by scanners/parsers.
struct EntryDraft {
    var amountText: String = ""
    var kind: EntryKind = .debit
    var category: SpendCategory = .other
    var merchant: String = ""
    var note: String = ""
    var date: Date = .now
    var source: EntrySource = .manual
    var rawText: String?
    var accountHint: String?
    var receiptImage: Data?
    var confidence: Double = 1
    var isExcluded: Bool = false
    var engineUsed: String?

    var amount: Double? { Money.parse(amountText) }

    init() {}

    init(parsed: ParsedTransaction, source: EntrySource, rawText: String?, image: Data? = nil, engine: String? = nil) {
        amountText = parsed.amount.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
        kind = parsed.kind
        category = parsed.category
        merchant = parsed.merchant ?? ""
        date = parsed.date ?? .now
        accountHint = parsed.account
        confidence = parsed.confidence
        self.source = source
        self.rawText = rawText
        self.receiptImage = image
        self.engineUsed = engine
    }

    init(entry: LedgerEntry) {
        amountText = entry.amount.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
        kind = entry.kind
        category = entry.category
        merchant = entry.merchant
        note = entry.note
        date = entry.date
        source = entry.source
        rawText = entry.rawText
        accountHint = entry.accountHint
        receiptImage = entry.receiptImage
        confidence = entry.confidence
        isExcluded = entry.isExcluded
    }

    func apply(to entry: LedgerEntry) {
        entry.amount = amount ?? entry.amount
        entry.kind = kind
        entry.category = category
        entry.merchant = merchant.trimmingCharacters(in: .whitespaces)
        entry.note = note
        entry.date = date
        entry.receiptImage = receiptImage
        entry.isExcluded = isExcluded
        entry.needsReview = false
        entry.confidence = 1
    }

    func makeEntry() -> LedgerEntry? {
        guard let amount, amount > 0 else { return nil }
        return LedgerEntry(amount: amount, kind: kind, category: category,
                           merchant: merchant.trimmingCharacters(in: .whitespaces), note: note, date: date,
                           source: source, rawText: rawText, accountHint: accountHint, needsReview: false,
                           confidence: 1, isExcluded: isExcluded, receiptImage: receiptImage)
    }
}

/// Saves transactions coming from SMS / Shortcuts using on-device AI.
/// When running in the background (no MLX GPU allowed), uses Apple Intelligence directly if available;
/// otherwise queues the raw SMS for MLX extraction next time the app opens.
enum Ingestor {
    enum Outcome {
        case logged(LedgerEntry)
        case queuedForAI(LedgerEntry)
        case duplicate
        case notATransaction
    }

    static func ingestSMS(_ message: String, context: ModelContext, source: EntrySource = .sms) async throws -> Outcome {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .notATransaction }

        // Shortcuts automations can fire twice; skip identical messages from the last 24h.
        let since = Date.now.addingTimeInterval(-86_400)
        let dupes = FetchDescriptor<LedgerEntry>(predicate: #Predicate { $0.rawText == text && $0.createdAt > since })
        if try context.fetchCount(dupes) > 0 { return .duplicate }

        let result = await AIService.shared.extract(.sms(text), allowGPU: false)
        if let parsed = result.parsed {
            let entry = LedgerEntry(
                amount: parsed.amount, kind: parsed.kind, category: parsed.category,
                merchant: parsed.merchant ?? "", date: parsed.date.map { mergeTime(into: $0) } ?? .now,
                source: source, rawText: text, accountHint: parsed.account,
                needsReview: parsed.confidence < 0.75, confidence: parsed.confidence)
            context.insert(entry)
            try context.save()
            SharedStore.didChange()
            return .logged(entry)
        }

        // If AI ran cleanly and decided this is not a transaction (e.g. OTP / promo), skip it.
        if result.aiError == nil {
            return .notATransaction
        }

        // No background-capable AI model available right now: queue raw SMS for MLX extraction in foreground.
        let queued = LedgerEntry(
            amount: 0, kind: .debit, category: .other,
            merchant: "Pending AI extraction", date: .now,
            source: source, rawText: text, needsReview: true, confidence: 0)
        context.insert(queued)
        try context.save()
        SharedStore.didChange()
        BackgroundScanner.scheduleIfNeeded(context: context)
        return .queuedForAI(queued)
    }

    /// SMS dates have no time; if it's today use "now" so ordering stays natural.
    private static func mergeTime(into date: Date) -> Date {
        Calendar.current.isDateInToday(date) ? .now : date
    }
}

/// When the app becomes active, process any queued SMS entries using on-device AI (Apple Intelligence or MLX).
enum ReviewProcessor {
    private static var running = false

    static func processPending(context: ModelContext) async {
        guard !running else { return }
        running = true
        defer { running = false }

        let smsRaw = EntrySource.sms.rawValue
        let descriptor = FetchDescriptor<LedgerEntry>(
            predicate: #Predicate { $0.needsReview && $0.sourceRaw == smsRaw && $0.confidence < 0.8 })
        guard let pending = try? context.fetch(descriptor), !pending.isEmpty else { return }
        guard await AIService.shared.resolveEngine() != .unavailable else { return }

        for entry in pending.prefix(10) {
            guard let raw = entry.rawText else { continue }
            let result = await AIService.shared.extract(.sms(raw))
            if result.aiError != nil { continue }
            guard let parsed = result.parsed else {
                // AI confirmed this message is not a transaction (OTP/promo/reminder).
                context.delete(entry)
                continue
            }
            entry.amount = parsed.amount
            entry.kind = parsed.kind
            entry.merchant = parsed.merchant ?? entry.merchant
            entry.category = parsed.category
            entry.accountHint = parsed.account ?? entry.accountHint
            if let date = parsed.date { entry.date = date }
            entry.confidence = parsed.confidence
            entry.needsReview = false
        }
        try? context.save()
        SharedStore.didChange()
    }
}
