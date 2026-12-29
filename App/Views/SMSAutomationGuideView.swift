import SwiftUI
import UIKit

struct SMSAutomationGuideView: View {
    @Environment(AppRouter.self) private var router
    @State private var shortcutLink = AppSettings.shortcutShareURL
    @State private var copiedTest = false

    private static let testSMS = "Sent Rs.150.00\nFrom Example Bank A/C *1234\nTo TEST CAFE\nOn 29/12/26\nRef 123456789012\nNot You? Call 1800000000"

    private var validShortcutURL: URL? {
        let trimmed = shortcutLink.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme == "https" else { return nil }
        return url
    }

    private let steps: [(String, String)] = [
        ("Open the Shortcuts app", "Tap the Automation tab at the bottom, then tap + to create a new personal automation."),
        ("Choose the Message trigger", "Pick Message. Under Message Contains, add words like \"debit\" or \"Sent\" (use one trigger per automation if Shortcut Input doesn't appear)."),
        ("Set Run Immediately", "Turn on Run Immediately and turn off Notify When Run so bank alerts are logged silently."),
        ("Add the Log Bank SMS action", "Search for Finance Planner → Log Bank SMS. Tap the SMS Message field and choose Shortcut Input so it turns blue."),
        ("Verify", "When a matching bank SMS arrives, it is parsed on device with Apple Intelligence when available, or queued and extracted by your MLX model next time you open the app."),
    ]

    var body: some View {
        List {
            Section {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(index + 1)")
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(DS.Palette.brand, in: .circle)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(step.0).font(.subheadline.weight(.semibold))
                            Text(step.1).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("One-time setup (about 1 minute)")
            }

            Section {
                TextField("https://www.icloud.com/shortcuts/...", text: $shortcutLink)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(.caption.monospaced())
                    .onChange(of: shortcutLink) { _, newValue in
                        AppSettings.shortcutShareURL = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    }

                if let url = validShortcutURL {
                    Button("Install pre-built Shortcut", systemImage: "square.and.arrow.down") {
                        UIApplication.shared.open(url)
                    }
                    ShareLink(item: url) {
                        Label("Share Shortcut link", systemImage: "square.and.arrow.up")
                    }
                }
            } header: {
                HStack(spacing: 6) {
                    Text("Pre-built Shortcut")
                    Text("BETA")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(DS.Palette.caution.opacity(0.16), in: .capsule)
                        .foregroundStyle(DS.Palette.caution)
                }
            } footer: {
                Text("Build 'Log Bank SMS' once in Shortcuts, tap Share → Copy iCloud Link, and paste it here for one-tap review & install. Apple blocks Personal Automation triggers inside shared shortcuts, so users still pick their Message trigger once.")
            }

            Section {
                Label("Why a Shortcuts automation?", systemImage: "lock.shield.fill")
                    .font(.subheadline.weight(.semibold))
                Text("Apple does not let third-party iOS apps read your existing SMS inbox directly. Shortcuts handles new bank alerts automatically, and you can paste multiple existing messages or import a .txt/.csv export anytime using Scan Messages.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Button("Open Shortcuts app", systemImage: "arrow.up.right.square") {
                    if let url = URL(string: "shortcuts://create-automation") {
                        UIApplication.shared.open(url)
                    }
                }
                Button {
                    UIPasteboard.general.string = Self.testSMS
                    copiedTest = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.8))
                        copiedTest = false
                    }
                } label: {
                    Label(copiedTest ? "Copied test SMS!" : "Copy test bank SMS", systemImage: copiedTest ? "checkmark" : "doc.on.doc")
                }
                Button("Scan existing messages (paste or file)", systemImage: "message") {
                    router.sheet = .pasteSMS
                }
            }
        }
        .navigationTitle("SMS automation")
        .navigationBarTitleDisplayMode(.inline)
    }
}
