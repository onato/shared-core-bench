import Foundation
import SharedCore
import Testing
@testable import SharedCoreBench

struct KmpSharedCoreContractTests {
    @Test(arguments: try ContractCase.bundled())
    func contractCase(_ contractCase: ContractCase) throws {
        let dbPath = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).db").path()
        defer { try? FileManager.default.removeItem(atPath: dbPath) }
        let core = try #require(KmpSharedCore.create(dbPath: dbPath))

        try ContractRunner.run(
            contractCase,
            against: SharedCoreContract(core: core),
            detailFields: ContractShapes.bundledDetailFields(),
            opening: openKmpCore)
    }
}

/// Opens the KMP core embedded at `dbPath`, as a contract case's `open` expects.
func openKmpCore(_ dbPath: String) -> JSON {
    let config = CoreConfig(dbPath: dbPath, baseUrl: "https://dummyjson.com/products", pageSize: 20)
    switch onEnum(of: Core.companion.create(config: config, drivers: NativeDrivers())) {
    case .opened: fatalError("no contract case opens a core yet")
    case .openFailed: return .object(["error": .string("open-failed")])
    }
}

extension ContractCase: CustomTestStringConvertible {
    var testDescription: String { name }
}
