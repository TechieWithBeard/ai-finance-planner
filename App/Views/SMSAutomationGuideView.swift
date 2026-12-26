import SwiftUI

struct SMSAutomationGuideView: View {
    @Environment(AppRouter.self) private var router

    private let steps: [(String, String)] = [
        ("Open the Shortcuts app", "Tap the Automation tab at the bottom, then tap + to create a new personal automation."),
        ("Choose the Message trigger", "Pick Message. Under Message Contains, add words like \"debited\", \"spent\", \"credited\", or \"INR\"."),
        ("Set Run Immediately", "Turn on Run Immediately and turn off Notify When Run so bank alerts are logged silently."),
        ("Add the Log Bank SMS action", "Search for Finance Planner → Log Bank SMS. Tap the Message field and choose Shortcut Input."),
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
                            .background(Color.accentColor, in: .circle)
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
                Button("Scan existing messages (paste or file)", systemImage: "message") {
                    router.sheet = .pasteSMS
                }
            }
        }
        .navigationTitle("SMS automation")
        .navigationBarTitleDisplayMode(.inline)
    }
}
