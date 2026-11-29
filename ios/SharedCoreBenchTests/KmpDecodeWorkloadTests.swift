import Testing
@testable import SharedCoreBench

struct KmpDecodeWorkloadTests {
    @Test func everyGeneratedProductDecodes() {
        #expect(KmpDecodeWorkload(count: 3, seed: 1).decode() == .ingested(accepted: 3, rejected: 0))
    }
}
