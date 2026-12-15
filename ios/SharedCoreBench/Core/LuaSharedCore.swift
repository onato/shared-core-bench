import Foundation
import SharedCoreLua

/// The Lua core behind the app's own types, called through the Lua C API on a state of its own, which is no more
/// thread-safe than the core. The core stays at stack index 1 and a call's result is read at index 2. Calls are
/// unprotected: an error raised past the core is a bug, and Lua's panic handler prints its message and aborts.
final class LuaSharedCore {
    private static let opener =
        "return require('shared_core').open_core(..., { base_url = 'https://dummyjson.com/products', page_size = 20 })"

    private let state: OpaquePointer

    private init(state: OpaquePointer) {
        self.state = state
    }

    deinit {
        scb_close(state)
    }

    static func open(dbPath: String) -> LuaSharedCore? {
        // The framework carries the core's sources, so only a broken build fails to load them.
        let state = scb_open(LuaCore.directory.path())!
        luaL_loadstring(state, opener)
        lua_pushstring(state, dbPath)
        lua_callk(state, 1, 1, 0, nil)
        guard lua_type(state, 1) != LUA_TNIL else {
            scb_close(state)
            return nil
        }
        return LuaSharedCore(state: state)
    }

    func nextFetch() -> FetchRequest? {
        call("next_fetch")
        defer { lua_settop(state, 1) }
        guard lua_type(state, 2) == LUA_TTABLE else {
            return nil
        }
        return FetchRequest(requestId: integer("request_id"), url: string("url")!)
    }

    func ingest(requestId: Int64, status: Int, body: Data) -> IngestResult {
        call("ingest", arguments: 3) {
            lua_pushinteger(state, requestId)
            lua_pushinteger(state, Int64(status))
            body.withUnsafeBytes { bytes in
                _ = lua_pushlstring(state, bytes.bindMemory(to: CChar.self).baseAddress, bytes.count)
            }
        }
        defer { lua_settop(state, 1) }
        guard let error = string("error") else {
            return .ingested(accepted: Int(integer("accepted")), rejected: Int(integer("rejected")))
        }
        return switch error {
        case "http-status": .httpStatus(Int(integer("status")))
        case "unknown-request": .failed(.unknownRequest)
        case "invalid-json": .failed(.invalidJson)
        case "not-a-product-page": .failed(.notAProductPage)
        // The core has no other error than "storage-failed".
        default: .failed(.storageFailed)
        }
    }

    func stats() -> StatsResult {
        call("stats")
        defer { lua_settop(state, 1) }
        guard string("error") == nil else {
            return .storageFailed
        }
        return .stats(CoreStats(productCount: integer("product_count"), deletedCount: integer("deleted_count")))
    }

    func refresh() {
        call("refresh")
        lua_settop(state, 1)
    }

    /// Calls the core's `method` with the `arguments` values `push` leaves on the stack.
    private func call(_ method: String, arguments: Int32 = 0, push: () -> Void = {}) {
        lua_getfield(state, 1, method)
        lua_pushvalue(state, 1)
        push()
        lua_callk(state, arguments + 1, 1, 0, nil)
    }

    private func integer(_ field: String) -> Int64 {
        lua_getfield(state, 2, field)
        return lua_tointegerx(state, -1, nil)
    }

    private func string(_ field: String) -> String? {
        lua_getfield(state, 2, field)
        return lua_tolstring(state, -1, nil).map { String(cString: $0) }
    }
}
