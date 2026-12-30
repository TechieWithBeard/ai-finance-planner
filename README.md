# Finance Planner (iOS)

A privacy-first, **100% on-device** iOS finance tracker with monthly budget goals, home/lock screen widgets, camera bill scanning (VisionKit + Vision OCR), AI-powered bank/UPI SMS tracking, a multi-agent **Ask AI** assistant backed by a local vector store, **Insights & AI Coach**, and gamified **Daily Pledges**.

## Screenshots

| Overview | Activity | Goals |
| :---: | :---: | :---: |
| <img src="screenshots/overview.png" width="220" alt="Overview" /> | <img src="screenshots/activity.png" width="220" alt="Activity" /> | <img src="screenshots/goals.png" width="220" alt="Goals" /> |

| Settings | Scan / Paste SMS |
| :---: | :---: |
| <img src="screenshots/settings.png" width="220" alt="Settings" /> | <img src="screenshots/paste_sms.png" width="220" alt="Paste SMS" /> |

| Widgets (Light) | Widgets (Dark) |
| :---: | :---: |
| <img src="screenshots/widgets_light.png" width="220" alt="Widgets Light Mode" /> | <img src="screenshots/widgets_dark.png" width="220" alt="Widgets Dark Mode" /> |

## Architecture

<img src="screenshots/architecture_diagram.png" width="100%" alt="AI Finance Planner System Architecture" />

## Key Features

- **Monthly goals & safe-to-spend pace**: Overall limit and optional per-category limits that roll over automatically, with a spending pace chart (`Budget limit` line) and daily safe-to-spend calculation.
- **Widgets**: Small, Medium, Large home screen widgets plus Circular, Rectangular, and Inline lock screen widgets with animated ring fills, mood badges, numeric rolling transitions, and **Today's Pledge + streak** in the Large widget.
- **On-device AI extraction (zero cloud, zero hardcoded rules)**:
  - **Apple Intelligence** (`SystemLanguageModel(useCase: .general)` with `@Generable` guided generation)
  - **MLX local 4-bit models** (`Qwen3-0.6B`, `Qwen3-1.7B`, `Qwen3.5-2B`, `Llama-3.2-1B`, `Gemma-3-1B`, `Qwen3-4B`) via `mlx-swift-lm`
  - Handles Indian `DD/MM/YY` / `DD-MM-YY` day-first dates and suppresses misleading `12:00 AM` timestamps for date-only SMS alerts.
- **Multi-agent Ask AI (Tool Calling)**:
  - **`RouterAgent`** selects specialist agent(s) based on intent.
  - **`AnalyticsAgent`** calls deterministic Swift tools (`spend_by_category`, `merchants_breakdown`, `monthly_budget_summary`, `time_of_day_breakdown`).
  - **`SearchAgent`** runs `vector_search_transactions` using the local **`NLEmbedding` + `Accelerate` (`vDSP`)** vector store (separate `TransactionEmbedding` SwiftData table, 0 MB download).
  - **`AdvisorAgent`** synthesizes concise answers strictly from verified tool facts (no LLM arithmetic), with a **live animated progress card** showing each active agent and tool.
- **Insights & AI Coach**:
  - Time-of-day spending chart (excludes midnight placeholders), 6-month spending trend chart, ranked top categories & merchants, and honest *"Still learning"* states when data is sparse.
  - Personalized **AI Coach** tips with structured data-backed **`Why:`** justifications, ignoring essential bills and `1x` merchants.
- **Gamified Daily Pledge**:
  - Generates one specific, verifiable pledge per day (e.g., *"No Zomato today"*) with deterministic Swift-generated rationale.
  - Automatically evaluates yesterday's real transactions the next day — awards **XP & Levels**, updates **streaks (`🔥`)**, unlocks **5 badges** (`First Win`, `3-Day Spark`, `7-Day Habit`, `14-Day Pro`, `30-Day Master`), renders a **7-day habit dot strip**, and celebrates wins with sparkle bursts & haptics.
  - Soft, guilt-free resets when missed (preserves longest streak, total wins, and unlocked badges).
- **Bill & receipt scanning**: VisionKit document camera + Neural Engine Vision OCR → on-device AI extraction.
- **Bank SMS tracking**:
  - Automatic new alerts via **Shortcuts personal automation** → `Log Bank SMS` App Intent, with a **Pre-built Shortcut (`BETA`)** iCloud link importer & **Copy test bank SMS** helper.
  - Existing messages via **Paste SMS / Batch scan** (multiple messages or `.txt`/`.csv` import) with duplicate detection and date preview.
- **Battery-aware background scanning**: `BGProcessingTask` with 15-minute batching, Low Power Mode & thermal checks, offline-only execution, and automatic MLX GPU memory unloading on background.
- **CSV Export**: RFC 4180 compliant export in **Settings → Data** with spreadsheet formula-injection neutralization (CWE-1236).
- **Design System**: Adaptive WCAG-AA Light & Dark Mode tokens documented in [`STYLE_GUIDE.md`](STYLE_GUIDE.md).
- **Tests**: Unit tests (`FinancePlannerTests`) and E2E UI tests (`FinancePlannerUITests`).

## Getting Started

1. Install XcodeGen: `brew install xcodegen`
2. Generate the project: `xcodegen generate`
3. Open `FinancePlanner.xcodeproj` in Xcode.
4. Set your **Signing Team** (and App Group identifier if needed) under `FinancePlanner` and `FinanceWidgetExtension`.
5. Run on a physical iPhone (iOS 27+) for **MLX GPU** and camera scanning, or press **⌘U** to run unit and E2E UI tests on the Simulator.

## Privacy & Security

- Zero external API keys, analytics, or cloud servers.
- All financial data and vector embeddings are stored locally in SwiftData within the App Group container.
- All AI inference (Apple Intelligence / MLX) runs strictly on device.
- All arithmetic and pledge verification happen deterministically in pure Swift — the LLM never computes totals.
