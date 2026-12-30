import Foundation

/// Pure Swift CSV exporter with RFC 4180 escaping and spreadsheet formula-injection protection.
enum CSVExporter {
    static func makeCSV(entries: [LedgerEntry], currencyCode: String = AppSettings.currencyCode) -> String {
        let dateFmt = DateFormatter()
        dateFmt.locale = Locale(identifier: "en_US_POSIX")
        dateFmt.dateFormat = "yyyy-MM-dd"

        let timeFmt = DateFormatter()
        timeFmt.locale = Locale(identifier: "en_US_POSIX")
        timeFmt.dateFormat = "HH:mm:ss"

        var rows: [String] = [
            "Date,Time,Type,Amount,Currency,Category,Merchant,Account,Source,Note,NeedsReview"
        ]

        let sorted = entries.sorted { $0.date > $1.date }
        for e in sorted {
            let comps = Calendar.current.dateComponents([.hour, .minute, .second], from: e.date)
            let isDateOnly = comps.hour == 0 && comps.minute == 0 && comps.second == 0
            let timeStr = isDateOnly ? "" : timeFmt.string(from: e.date)
            let amountStr = e.amount.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))

            let cols = [
                dateFmt.string(from: e.date),
                timeStr,
                e.kind.title,
                amountStr,
                currencyCode,
                e.category.title,
                e.merchant,
                e.accountHint ?? "",
                e.source.title,
                e.note,
                e.needsReview ? "Yes" : "No",
            ]
            rows.append(cols.map(escape).joined(separator: ","))
        }
        return rows.joined(separator: "\r\n") + "\r\n"
    }

    /// Writes the CSV to a temporary file suitable for `ShareLink` / AirDrop / Save to Files.
    static func writeTempFile(entries: [LedgerEntry], currencyCode: String = AppSettings.currencyCode) -> URL? {
        let dateFmt = DateFormatter()
        dateFmt.locale = Locale(identifier: "en_US_POSIX")
        dateFmt.dateFormat = "yyyy-MM-dd"
        let filename = "FinancePlanner_\(dateFmt.string(from: .now)).csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        let csv = makeCSV(entries: entries, currencyCode: currencyCode)
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    /// Neutralizes spreadsheet formula injection (CWE-1236) and escapes quotes/commas/newlines.
    private static func escape(_ raw: String) -> String {
        var value = raw
        if let first = value.first, "=+-@\t\r".contains(first) {
            value = "'" + value
        }
        let needsQuotes = value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r")
        if needsQuotes {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}
