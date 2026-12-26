# Finance Planner — Design System & Style Guide

Source of truth for tokens and reusable components implemented in [`Shared/UI/DesignSystem.swift`](Shared/UI/DesignSystem.swift) and [`Shared/UI/SpendRing.swift`](Shared/UI/SpendRing.swift).

## 1. Color Palette (`DS.Palette`)

Industry-validated fintech palette (Slate + Emerald + Amber + Red + Royal Blue) tuned for WCAG AA contrast across **Light** and **Dark** Mode.

| Token | Usage | Light Mode | Dark Mode |
|---|---|---|---|
| `brand` | Primary accent, links, active tab, ring default | `#0D7C66` | `#2DD4BF` |
| `brandDeep` | Secondary brand accents | `#0B5345` | `#14B8A6` |
| `onTrack` | Under budget / healthy pace / income | `#15803D` | `#4ADE80` |
| `caution` | Approaching limit / needs review banner | `#B45309` | `#FBBF24` |
| `over` | Over budget / goal rule line / overflow ring | `#DC2626` | `#F87171` |
| `info` | Scan bill action | `#1D4ED8` | `#60A5FA` |
| `accentPurple` | Manual add action | `#6D28D9` | `#A78BFA` |
| `canvas` | Screen background | `#F4F6F9` | `#0B0F14` |
| `card` | Card surface | `#FFFFFF` | `#141B23` |
| `hairline` | Subtle 1pt card border | `#0F172A @ 8%` | `#FFFFFF @ 10%` |

## 2. Spacing (`DS.Spacing`)

| Token | Value | Typical Use |
|---|---|---|
| `xxs` | `4 pt` | Icon-to-label inside badges |
| `xs` | `8 pt` | Tight element gaps |
| `sm` | `12 pt` | Between list rows / quick actions |
| `md` | `16 pt` | Standard card padding & screen gutter |
| `lg` | `20 pt` | Hero card padding / section spacing |
| `xl` | `24 pt` | Bottom sheet padding |
| `xxl` | `32 pt` | Major vertical breaks |

## 3. Corner Radii (`DS.Radius`)

| Token | Value | Typical Use |
|---|---|---|
| `sm` | `10 pt` | Swatches, small thumbnails |
| `md` | `16 pt` | Quick action tiles, banners, lock widgets |
| `lg` | `22 pt` | Standard content cards |
| `xl` | `28 pt` | Hero card, home screen widgets |
| `pill` | `999 pt` | Status badges, buttons, capsules |

All rounded rectangles use `.continuous` corner curves.

## 4. Typography (`DS.Typography`)

Amounts use rounded design + `.monospacedDigit()` + `.contentTransition(.numericText())` so live updates roll smoothly without layout jitter.

| Token | Style |
|---|---|
| `heroAmount` | System Rounded Bold, 28pt |
| `widgetAmount` | System Rounded Bold, 22pt |
| `sectionTitle` | Headline Rounded Bold |
| `cardTitle` | Headline Rounded Semibold |
| `metricValue` | Subheadline Rounded Bold |
| `metricLabel` | Caption Medium |
| `badge` | Caption2 Rounded Bold |

## 5. Reusable Components

- **`DSCard`** — Standardized surface with continuous corners, padding, and 1pt hairline border.
- **`DSSectionHeader`** — Section title with optional right-aligned action link.
- **`DSStatusBadge`** — Tinted pill badge with SF Symbol + `.symbolEffect(.bounce)` on status changes.
- **`DSMetricTile`** — Label + monospaced rolling numeric value.
- **`DSCategoryIcon`** — Circular gradient SF Symbol icon with soft matching drop shadow.
- **`DSQuickActionButton`** — Standardized rounded action card with `DSBounceButtonStyle` press feedback.
- **`DSWidgetMascot`** — Expressive floating mood badge (`✨` On track, `⚡` Slow down, `🔥` Over budget, `🎯` No goal).
- **`SpendRing`** — Spring-animated circular progress ring with soft glow, time-elapsed notch, overflow lap for overspending, and optional mascot chip.

## 6. Motion & Widget Guidelines

- **In-app**: Use spring transitions (`.spring(response: 0.55–0.8, dampingFraction: 0.65–0.72)`) and gentle mascot bobbing.
- **Widgets**: WidgetKit does not run continuous loops on the home screen; use `.contentTransition(.numericText())` and ring transitions on timeline updates. Keep the interactive mood switcher inside **Settings → Preview widgets**.
