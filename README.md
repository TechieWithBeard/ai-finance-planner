# Finance Planner (iOS)

A privacy-first, local-first iOS finance tracker with monthly budget goals, home/lock screen widgets, camera bill scanning (VisionKit + Vision OCR), AI-powered bank/UPI SMS tracking, a **4-agent Ask AI assistant** backed by a local vector store, **Insights & AI Coach**, and gamified **Daily Pledges**.

> **Design philosophy:** *Let code handle rules, filtering, and mathematics. Let AI handle intent, reasoning, and communication.*

## Screenshots

| Overview & Today's Pledge | Insights & AI Coach | Ask AI (Vector Search) |
| :---: | :---: | :---: |
| <img src="screenshots/pledge_overview.png" width="220" alt="Overview and Today's Pledge" /> | <img src="screenshots/insights_coach.png" width="220" alt="Insights and AI Coach" /> | <img src="screenshots/ask_ai_vector.png" width="220" alt="Ask AI Vector Search" /> |

| Overview (Clean Sample) | Activity | Goals |
| :---: | :---: | :---: |
| <img src="screenshots/overview.png" width="220" alt="Overview" /> | <img src="screenshots/activity.png" width="220" alt="Activity" /> | <img src="screenshots/goals.png" width="220" alt="Goals" /> |

| Settings | Scan / Paste SMS |
| :---: | :---: |
| <img src="screenshots/settings.png" width="220" alt="Settings" /> | <img src="screenshots/paste_sms.png" width="220" alt="Paste SMS" /> |

| Widgets (Light) | Widgets (Dark) |
| :---: | :---: |
| <img src="screenshots/widgets_light.png" width="220" alt="Widgets Light Mode" /> | <img src="screenshots/widgets_dark.png" width="220" alt="Widgets Dark Mode" /> |

*(Personal merchant names in the real-device screenshots above are redacted for privacy.)*

## Architecture

### System Overview

<img src="screenshots/architecture_diagram.png" width="100%" alt="AI Finance Planner System Architecture" />

### On-Device AI Agents & Habit Loop

<img src="screenshots/ai_agents_architecture.png" width="100%" alt="On-Device AI Agents Architecture" />

1. **`RouterAgent`** — Classifies intent using `@Generable` (`AgentRoute`) and selects `AnalyticsAgent`, `SearchAgent`, or both.
2. **`AnalyticsAgent`** — Invokes deterministic Swift tools (`spend_by_category`, `merchants_breakdown`, `monthly_budget_summary`, `time_of_day_breakdown`).
3. **`SearchAgent`** — Calls `vector_search_transactions` backed by the local `NLEmbedding` + `Accelerate` (`vDSP`) vector store.
4. **`AdvisorAgent`** — Synthesizes 1–3 concise sentences strictly from verified tool outputs (never invents or recalculates numbers), with a live animated progress card (`AgentTraceRecorder`).

If no LLM is ready on the device, `Ask AI` falls back to pure local vector search.

## On-Device Embeddings & Storage Footprint

| Metric | Value | Notes |
| :--- | :--- | :--- |
| **Embedding Model** | `NLEmbedding` (English sentence) | Built into the OS — **0 MB extra download**, 100% offline |
| **Fallback Model** | `NLEmbedding` (English word) | 300-dim (`1,200 bytes` / 1.17 KB per vector) |
| **Vector Dimension** | **512** (`Float32`) | L2-normalized with `vDSP_svesq` / `vDSP_vsdiv` |
| **Raw Vector Size / Transaction** | **2,048 bytes (2 KB)** | `512 × 4 bytes` (plus small SwiftData row & `textDigest` overhead) |
| **100 / 1,000 / 10,000 transactions** | **~200 KB / ~2 MB / ~20 MB** | Raw vector payload only |
| **Similarity Search** | Cosine similarity via `vDSP_dotpr` | Incremental sync via `textDigest`; deletes stale vectors |
| **Widget Memory Overhead** | **0 KB** | Stored in a separate `TransactionEmbedding` SwiftData table |

## Supported On-Device AI Models

| Engine / Model | Params | Quantization | Download Size | Min Device RAM | Background Safe? |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Apple Intelligence** (`SystemLanguageModel`) | System | System | **0 MB** *(built-in)* | Eligible devices | **Yes** (`allowGPU: false`) |
| **Qwen3 0.6B** | 0.6B | 4-bit MLX | ~0.35 GB | 4 GB+ | No *(foreground only)* |
| **Llama 3.2 1B** | 1B | 4-bit MLX | ~0.70 GB | 6 GB+ | No *(foreground only)* |
| **Gemma 3 1B (QAT)** | 1B | 4-bit MLX | ~0.75 GB | 6 GB+ | No *(foreground only)* |
| **Qwen3 1.7B** | 1.7B | 4-bit MLX | ~1.00 GB | 6 GB+ | No *(foreground only)* |
| **Qwen3.5 2B** | 2B | 4-bit MLX | ~1.30 GB | 8 GB+ | No *(foreground only)* |
| **Qwen3 4B** | 4B | 4-bit MLX | ~2.30 GB | 12 GB+ | No *(foreground only)* |

## Operational Guardrails (Verified From Code)

| Area | Threshold / Rule | Purpose |
| :--- | :--- | :--- |
| **SMS Deduplication** | 24-hour window (exact `rawText`) | Skips duplicate triggers from Shortcuts automations |
| **Background Scan** | 15-min min delay, max 5 pending / run | Prevents rapid wakeup battery drain; respects Low Power Mode & thermal state |
| **Foreground Review** | Max 10 pending SMS / launch | Keeps app startup responsive |
| **Insights Minimums** | 3 debits overall, 5 timed, 2 active months | Displays *"Still learning"* instead of misleading sparse charts |
| **Coach & Pledge Pre-Filter** | Excludes `rent`, `bills`, `fuel`, `groceries`, `health`, `education`, and `1x` merchants | Prevents filler or unhelpful advice |
| **Vector Search Min Score** | `0.32` (`LocalVectorStore`) / `0.30` (`VectorSearchTool`) | Filters weak semantic matches before Swift summation |
| **Pledge History** | 30-day rolling history + 5 badges | Keeps `PledgeState` JSON compact in App Group `UserDefaults` |

## Key Features

- **Monthly goals & safe-to-spend pace**: Overall limit and optional per-category limits that roll over automatically, with a spending pace chart (`Budget limit` line) and daily safe-to-spend calculation.
- **Widgets**: Small, Medium, Large home screen widgets plus Circular, Rectangular, and Inline lock screen widgets with animated ring fills, mood badges, numeric rolling transitions, and **Today's Pledge + streak** in the Large widget.
- **On-device AI extraction**:
  - Uses `SystemLanguageModel(useCase: .general)` or MLX 4-bit models via `LanguageModelSession` + `@Generable`.
  - Handles multiline Indian bank/UPI alerts with fraud-warning footers (`Not You?`, `SMS BLOCK UPI`).
  - Parses Indian day-first dates (`DD/MM/YY`, `DD-MM-YY`, `DD-MMM-YY`, etc.) without substituting today's date, and hides `12:00 AM` for date-only SMS alerts.
- **Insights & AI Coach**: Time-of-day spending chart (excludes exact `00:00:00` date-only SMS entries), 6-month trend chart, ranked top categories & merchants, and 1–3 grounded **AI Coach** tips paired with data-backed **`Why:`** explanations.
- **Gamified Daily Pledge**: One specific, verifiable pledge per day with Swift-generated rationale (`deterministicReason`). Automatically evaluates yesterday's transactions the next day — awards **XP & Levels**, updates **streaks (`🔥`)**, unlocks **5 badges**, and preserves progress with guilt-free resets.
- **Bill & receipt scanning**: VisionKit document camera + Vision OCR → on-device AI extraction.
- **Bank SMS tracking**:
  - Automatic new alerts via **Shortcuts personal automation** → `Log Bank SMS` App Intent, plus a **Pre-built Shortcut (`BETA`)** iCloud link importer & **Copy test bank SMS** helper.
  - Existing messages via **Paste SMS / Batch scan** with duplicate detection and date preview.
- **Battery-aware background scanning**: `BGProcessingTask` with `requiresNetworkConnectivity = false` and Apple Intelligence only (`allowGPU: false`, since iOS forbids background MLX Metal work).
- **Safe CSV Export**: RFC 4180 export in **Settings → Data** with spreadsheet formula-injection neutralization (CWE-1236: prefixes leading `=`, `+`, `-`, `@`, `\t`, `\r` with `'`).
- **Design System**: Adaptive WCAG-AA Light & Dark Mode tokens documented in [`STYLE_GUIDE.md`](STYLE_GUIDE.md).
- **Tests**: Unit tests (`FinancePlannerTests`) and E2E UI tests (`FinancePlannerUITests`).

## Getting Started

1. Install XcodeGen: `brew install xcodegen`
2. Generate the project: `xcodegen generate`
3. Open `FinancePlanner.xcodeproj` in Xcode.
4. Set your **Signing Team** (and App Group identifier if needed) under `FinancePlanner` and `FinanceWidgetExtension`.
5. Run on a physical device for **MLX GPU** and camera scanning, or press **⌘U** to run unit and E2E UI tests on the Simulator.

## Privacy & Security

- **On-device AI inference:** Apple Intelligence runs built into the OS; MLX models run locally on device.
- **Local persistence:** All transactions and vector embeddings are stored locally in SwiftData inside the App Group container. No custom backend, no API keys, and no analytics SDKs.
- **Network exceptions (explicit):** Downloading an optional 4-bit MLX model from Hugging Face is a one-time download only when tapped in Settings; the Beta Shortcut guide optionally opens a user-provided iCloud Shortcut link. No transaction data leaves the device for inference or storage.
- **Deterministic financial math:** Totals, rankings, budgets, and pledge outcomes are computed in pure Swift—never by the LLM.

## Known Limitations & Roadmap

- Monetary calculations currently use `Double` (planned upgrade to `Decimal`).
- Linear month-end projections can spike early in the month if a large fixed bill lands on day 1.
- Automated/signed Apple Shortcut creation and distribution is still manual; direct SMS inbox reading is not permitted on iOS.
- Legacy regex parsers remain in `Shared/Parsing/` for unit tests; `FinanceQueryEngine.swift` is superseded by `FinanceAgentOrchestrator` in `Ask AI`.
- Planned security hardening: source-number grounding check against prompt injection, pinning Hugging Face commit SHAs / verifying checksums, Face ID app lock (`LocalAuthentication`), `.privacySensitive()` on Lock Screen widgets, and pruning `rawText`/receipt images from shared App Group storage.
