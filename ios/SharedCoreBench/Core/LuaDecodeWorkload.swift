import Foundation
import SharedCoreLua

/// Benchmark 6: decode one page through the Lua core's `workloads`, storing nothing. The state is opened once here,
/// so a measured call is the crossing and the decode.
final class LuaDecodeWorkload: DecodeWorkload {
    /// The JSON library that decodes the page, as the name of the `workloads` function that uses it.
    enum Decoder: String {
        case cjson = "decode"
        case dkjson = "decode_dkjson"
    }

    private static let opener =
        "package.path = package.path .. ';' .. ... .. '/?.lua' return require('shared_core.workloads')"

    private let body: Data
    private let decoder: Decoder
    private let state: OpaquePointer

    /// A generated page of `count` products.
    convenience init(count: Int, seed: Int64, decoder: Decoder) {
        self.init(body: ProductFixtures.page(count: count, seed: seed, skip: 0, total: count), decoder: decoder)
    }

    init(body: Data, decoder: Decoder) {
        self.body = body
        self.decoder = decoder
        state = scb_open(LuaCore.directory.path())!
        luaL_loadstring(state, Self.opener)
        lua_pushstring(state, LuaCore.dkjsonDirectory.path())
        lua_callk(state, 1, 1, 0, nil)
    }

    deinit {
        scb_close(state)
    }

    func decode() -> IngestResult? {
        lua_getfield(state, 1, decoder.rawValue)
        body.withUnsafeBytes { bytes in
            _ = lua_pushlstring(state, bytes.bindMemory(to: CChar.self).baseAddress, bytes.count)
        }
        lua_callk(state, 1, 1, 0, nil)
        defer { lua_settop(state, 1) }
        guard lua_getfield(state, 2, "error") == LUA_TNIL else {
            return nil
        }
        return .ingested(accepted: integer("accepted"), rejected: integer("rejected"))
    }

    private func integer(_ field: String) -> Int {
        lua_getfield(state, 2, field)
        return Int(lua_tointegerx(state, -1, nil))
    }
}
