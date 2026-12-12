import Foundation
import Testing
@testable import SharedCoreBench

struct RustSharedCoreContractTests {
    @Test(arguments: try ContractCase.bundled())
    func contractCase(_ contractCase: ContractCase) throws {
        let dbPath = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).db").path()
        defer { try? FileManager.default.removeItem(atPath: dbPath) }
        let core = try #require(RustSharedCore.open(.embedded, dbPath: dbPath, empty: false))

        try ContractRunner.run(
            contractCase,
            against: SharedCoreContract(core: core),
            detailFields: ContractShapes.bundledDetailFields(),
            opening: openRustCore)
    }
}

/// Opens the Rust core embedded at `dbPath`, as a contract case's `open` expects.
func openRustCore(_ dbPath: String) -> JSON {
    guard RustSharedCore.open(.embedded, dbPath: dbPath, empty: false) == nil else {
        fatalError("no contract case opens a core yet")
    }
    return .object(["error": .string("open-failed")])
}
