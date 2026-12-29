import Foundation
import SwiftData

/// Stores the L2-normalized embedding vector for a `LedgerEntry`.
/// Kept in a separate table so widgets never load vector blobs.
@Model
nonisolated final class TransactionEmbedding {
    @Attribute(.unique) var entryID: UUID
    var vectorData: Data = Data()
    var dimension: Int = 0
    var textDigest: String = ""
    var updatedAt: Date = Date.now

    init(entryID: UUID, vectorData: Data, dimension: Int, textDigest: String) {
        self.entryID = entryID
        self.vectorData = vectorData
        self.dimension = dimension
        self.textDigest = textDigest
        self.updatedAt = .now
    }
}
