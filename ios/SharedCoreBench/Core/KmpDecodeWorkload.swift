import Foundation
import SharedCore

/// Benchmark 6: decode one generated page of `count` products through the KMP `Workloads`, storing nothing.
/// The page crosses into a `KotlinByteArray` once here, so a measured call is only the decode.
struct KmpDecodeWorkload: DecodeWorkload {
    private let body: KotlinByteArray

    init(count: Int, seed: Int64) {
        body = kotlinBytes(ProductFixtures.page(count: count, seed: seed, skip: 0, total: count))
    }

    func decode() -> IngestResult? {
        (Workloads.shared.decode(body: body) as? IngestResultDecoded)
            .map { .ingested(accepted: Int($0.accepted), rejected: Int($0.rejected)) }
    }
}
