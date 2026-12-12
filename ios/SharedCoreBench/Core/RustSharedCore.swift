import Foundation
import SharedCoreRust

/// The Rust core behind the app's own types. The app module's types shadow the bindings' of the same name, so a bare
/// `FetchRequest` or `IngestResult` here is the app's.
struct RustSharedCore {
    private let core: Core

    /// The Rust core embedded, on the SQLite database at `dbPath`; `nil` when it can't open it. The other storage
    /// variants and `empty` arrive with the port (#554).
    static func open(_ storage: StorageVariant, dbPath: String, empty: Bool) -> RustSharedCore? {
        let config = CoreConfig(baseUrl: "https://dummyjson.com/products", pageSize: 20)
        guard case let .opened(core) = openCore(dbPath: dbPath, config: config) else {
            return nil
        }
        return RustSharedCore(core: core)
    }

    func nextFetch() -> FetchRequest? {
        core.nextFetch().map { FetchRequest(requestId: Int64($0.requestId), url: $0.url) }
    }

    func ingest(requestId: Int64, status: Int, body: Data) -> IngestResult {
        switch core.ingest(requestId: UInt64(requestId), status: UInt16(status), body: body) {
        case let .ingested(accepted, rejected): .ingested(accepted: Int(accepted), rejected: Int(rejected))
        case let .httpStatus(status): .httpStatus(Int(status))
        case .unknownRequest: .failed(.unknownRequest)
        case .invalidJson: .failed(.invalidJson)
        case .notAProductPage: .failed(.notAProductPage)
        case .storageFailed: .failed(.storageFailed)
        }
    }

    func stats() -> StatsResult {
        switch core.stats() {
        case let .stats(productCount, deletedCount):
            .stats(CoreStats(productCount: Int64(productCount), deletedCount: Int64(deletedCount)))
        case .storageFailed: .storageFailed
        }
    }

    func refresh() {
        core.refresh()
    }
}
