import Foundation
import Testing
@testable import SharedCoreBench

struct LuaDecodeWorkloadTests {
    @Test func everyGeneratedProductDecodesWithCjson() {
        let workload = LuaDecodeWorkload(count: 3, seed: 1, decoder: .cjson)

        #expect(workload.decode() == .ingested(accepted: 3, rejected: 0))
    }

    @Test func everyGeneratedProductDecodesWithDkjson() {
        let workload = LuaDecodeWorkload(count: 3, seed: 1, decoder: .dkjson)

        #expect(workload.decode() == .ingested(accepted: 3, rejected: 0))
    }

    @Test func aBodyThatIsNotJSONHasNoCounts() {
        #expect(LuaDecodeWorkload(body: Data("not json".utf8), decoder: .cjson).decode() == nil)
    }
}
