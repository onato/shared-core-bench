import Testing
@testable import SharedCoreBench

struct RustDecodeWorkloadTests {
    @Test func everyGeneratedProductDecodes() {
        #expect(RustDecodeWorkload(count: 3, seed: 1).decode() == .ingested(accepted: 3, rejected: 0))
    }
}
