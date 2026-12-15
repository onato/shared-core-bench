import Foundation
import Testing
@testable import SharedCoreBench

struct LuaSharedCoreContractTests {
    @Test(arguments: try ContractCase.bundled())
    func contractCase(_ contractCase: ContractCase) throws {
        let dbPath = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).db").path()
        defer { try? FileManager.default.removeItem(atPath: dbPath) }
        let core = try #require(LuaSharedCore.open(dbPath: dbPath))

        try ContractRunner.run(
            contractCase,
            against: SharedCoreContract(core: core),
            detailFields: ContractShapes.bundledDetailFields(),
            opening: openLuaCore)
    }
}

/// Opens the Lua core at `dbPath`, as a contract case's `open` expects.
private func openLuaCore(_ dbPath: String) -> JSON {
    guard LuaSharedCore.open(dbPath: dbPath) == nil else {
        fatalError("no contract case opens a core yet")
    }
    return .object(["error": .string("open-failed")])
}
