import Foundation
import SwiftData

/// Versioned SwiftData schema baseline (`1.0.0`).
/// Never edit a shipped `VersionedSchema` — always introduce `FinanceSchemaV2` and add a `MigrationStage`
/// to `FinanceMigrationPlan` (see `MIGRATION_GUIDE.md`).
enum FinanceSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [LedgerEntry.self, BudgetGoal.self, TransactionEmbedding.self]
    }
}

/// Central migration plan used by `SharedStore`.
/// Add future schemas (`FinanceSchemaV2`, etc.) to `schemas` and append stages to `stages`.
enum FinanceMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [FinanceSchemaV1.self]
    }

    static var stages: [MigrationStage] {
        []
    }
}
