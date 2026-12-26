# Finance Planner (iOS)

A privacy-first, **100% on-device** iOS finance tracker with monthly budget goals, home/lock screen widgets, camera bill scanning (VisionKit + Vision OCR), and AI-powered bank/UPI SMS tracking.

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
- **Monthly goals & safe-to-spend pace**: Overall limit and optional per-category limits that carry forward automatically.
- **Widgets**: Small, Medium, Large home screen widgets plus Circular, Rectangular, and Inline lock screen widgets with animated ring fills, mood badges, and numeric rolling transitions.
- **On-device AI extraction (zero cloud, zero hardcoded rules)**:
  - **Apple Intelligence** (`SystemLanguageModel(useCase: .general)` with `@Generable` guided generation)
  - **MLX local 4-bit models** (`Qwen3-0.6B`, `Qwen3-1.7B`, `Qwen3.5-2B`, `Llama-3.2-1B`, `Gemma-3-1B`, `Qwen3-4B`) via `mlx-swift-lm`
- **Bill & receipt scanning**: VisionKit document camera + Neural Engine Vision OCR → on-device AI extraction.
- **Bank SMS tracking**:
  - Automatic new alerts via **Shortcuts personal automation** → `Log Bank SMS` App Intent.
  - Existing messages via **Paste SMS / Batch scan** (multiple pasted messages or `.txt`/`.csv` import) with duplicate detection.
- **Battery-aware background scanning**: `BGProcessingTask` with 15-minute batching, Low Power Mode & thermal checks, offline-only execution, and automatic MLX memory unloading on background.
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
- All financial data is stored locally in SwiftData within the App Group container.
- All AI inference (Apple Intelligence / MLX) runs strictly on device.
