# SwiftData Migration Guidelines

This document defines the mandatory procedure for evolving persisted SwiftData models (`LedgerEntry`, `BudgetGoal`, `TransactionEmbedding`) **without losing user data** or crashing extensions (WidgetKit, Share Extension, App Intents).

> **Core rule:** Never modify a shipped `VersionedSchema` in place. Every persisted schema change must create a new `VersionedSchema` and a `MigrationStage` in [`Shared/Persistence/SchemaVersioning.swift`](Shared/Persistence/SchemaVersioning.swift).

---

## 1. Current Baseline

- **Current schema:** `FinanceSchemaV1` (`1.0.0`)
- **Models:** `LedgerEntry`, `BudgetGoal`, `TransactionEmbedding`
- **Container:** `SharedStore.container` (App Group `group.com.techiewithbeard.financeplanner`)
- **Protection:** `FileProtectionType.completeUntilFirstUserAuthentication`

---

## 2. When You Need a Migration

| Change Type | Migration Stage |
| :--- | :--- |
| Add an optional or defaulted stored property | `.lightweight(fromVersion:toVersion:)` |
| Rename a property using `@Attribute(originalName:)` | `.lightweight(fromVersion:toVersion:)` |
| Delete a property no longer needed | `.lightweight(fromVersion:toVersion:)` |
| Change a property's type (e.g., `Double` → `Decimal`) | `.custom(fromVersion:toVersion:willMigrate:didMigrate:)` |
| Split, merge, or backfill values across models | `.custom(...)` |

---

## 3. Step-by-Step Procedure

1. **Snapshot the previous schema:** Copy the existing model classes as nested types inside the old `VersionedSchema` (freeze them—never change them after shipping).
2. **Create the new schema:** Add `enum FinanceSchemaV2: VersionedSchema` with incremented `Schema.Version(2, 0, 0)` (or minor version for additive changes).
3. **Update `FinanceMigrationPlan`:**
   - Append `FinanceSchemaV2.self` to `schemas`.
   - Append the matching `.lightweight(...)` or `.custom(...)` stage to `stages`.
4. **Update `SharedStore.schema`** and typealiases so app, widgets, and intents reference the latest schema version.
5. **Keep extensions safe:** Remember that `FinanceWidgetExtension` opens the same App Group store—verify the widget compiles and renders cleanly against the new schema.
6. **Add a migration test** in `Tests/FinancePlannerTests.swift`:
   - Create a temporary `ModelContainer` seeded with V1 data on disk.
   - Reopen that same store URL with `FinanceMigrationPlan`.
   - Assert every record, amount, date, and relationship migrated accurately.

---

## 4. Planned Blueprint: `Double` → `Decimal` (`FinanceSchemaV2`)

When migrating monetary columns (`LedgerEntry.amount`, `BudgetGoal.limit`) from binary `Double` to `Decimal`:

1. Freeze `FinanceSchemaV1.LedgerEntry` (`amount: Double`) and `FinanceSchemaV1.BudgetGoal` (`limit: Double`).
2. Define `FinanceSchemaV2.LedgerEntry` (`amountMinorUnits: Int64` or `amount: Decimal`) and `FinanceSchemaV2.BudgetGoal`.
3. Use a `.custom` migration stage:
   - Read old values in `willMigrate` (or keep a temporary property) and round to 2 decimal places (`NSDecimalNumber` / `Int64` paise).
   - Write exact converted values in `didMigrate` and save once.
4. Keep `TransactionEmbedding` untouched (vector math uses `Float32` via `Accelerate` `vDSP`).
5. Run `FinancePlannerTests` including a V1→V2 on-disk migration test before releasing.

---

## 5. Pre-Release Checklist

- [ ] No shipped `VersionedSchema` was edited in place.
- [ ] `FinanceMigrationPlan.schemas` lists versions in strict ascending order.
- [ ] No `try!` or force-unwraps introduced in migration closures.
- [ ] Tested upgrading an existing V1 Simulator/device store (never delete-and-reinstall as the only test).
- [ ] `FinancePlanner`, `FinanceWidgetExtension`, and `FinanceShareExtension` all build cleanly.
- [ ] Unit tests (`FinancePlannerTests`) and E2E UI tests (`FinancePlannerUITests`) pass.
