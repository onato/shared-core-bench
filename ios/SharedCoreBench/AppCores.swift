import Foundation

/// Opens the chosen core on its own database file in `directory`, so a switch never opens the other core's schema.
struct AppCores {
    let directory: URL

    /// `nil` when the Rust or Lua core can't open its database.
    func open(_ core: CoreKind, _ storage: StorageVariant, empty: Bool) -> SharedCore? {
        switch core {
        case .kmp: KmpSharedCore.open(storage, dbPath: path("products.db"), empty: empty)
        case .rust: RustSharedCore.open(storage, dbPath: path("rust-products.db"), empty: empty)
        case .lua: LuaSharedCore.open(storage, dbPath: path("lua-products.db"), empty: empty)
        }
    }

    private func path(_ name: String) -> String {
        directory.appending(path: name).path()
    }
}
