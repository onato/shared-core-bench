import Foundation
import Testing
@testable import SharedCoreBench

struct KmpSwiftPortContractTests {
    @Test(arguments: try ContractCase.bundled(), [PortCalls.batched, .chatty])
    func contractCase(_ contractCase: ContractCase, calls: PortCalls) throws {
        let dbPath = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).db").path()
        defer { try? FileManager.default.removeItem(atPath: dbPath) }
        let core = try #require(KmpSharedCore.create(swiftPortAt: dbPath, calls: calls))

        try ContractRunner.run(
            contractCase,
            against: SharedCoreContract(core: core),
            detailFields: ContractShapes.bundledDetailFields(),
            opening: openKmpCore)
    }
}
