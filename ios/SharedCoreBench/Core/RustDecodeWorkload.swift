import Foundation
import SharedCoreRust

/// Benchmark 6: decode one generated page of `count` products through the Rust core's exported `decode`, storing
/// nothing. The page is generated once here, so a measured call is the crossing and the decode.
struct RustDecodeWorkload: DecodeWorkload {
    private let body: Data

    init(count: Int, seed: Int64) {
        body = ProductFixtures.page(count: count, seed: seed, skip: 0, total: count)
    }

    func decode() -> IngestResult? {
        guard case let .ingested(accepted, rejected) = SharedCoreRust.decode(body: body) else { return nil }
        return .ingested(accepted: Int(accepted), rejected: Int(rejected))
    }
}
