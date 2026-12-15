import Foundation
import SharedCoreLua

/// Benchmarks 1–5 through the Lua C API at one `size`: the call count, string length in bytes, byte count or record
/// count. The state is opened once here, with the probes' table at stack index 1, so a measured call does nothing but
/// cross into the core.
final class LuaBoundaryWorkload: BoundaryWorkload {
    private let size: Int
    // ASCII, so one character is one UTF-8 byte.
    private let text: String
    private let bytes: Data
    private let state: OpaquePointer

    init(size: Int) {
        self.size = size
        text = String(repeating: "x", count: size)
        bytes = Data(count: size)
        state = scb_open(LuaCore.directory.path())!
        luaL_loadstring(state, "return require('shared_core.boundary')")
        lua_callk(state, 0, 1, 0, nil)
    }

    deinit {
        scb_close(state)
    }

    func noOpCalls() -> Int {
        for _ in 0..<size {
            lua_getfield(state, 1, "no_op")
            lua_callk(state, 0, 0, 0, nil)
        }
        return size
    }

    func stringRoundTrip() -> String {
        lua_getfield(state, 1, "echo")
        lua_pushstring(state, text)
        lua_callk(state, 1, 1, 0, nil)
        defer { lua_settop(state, 1) }
        return String(cString: lua_tolstring(state, 2, nil))
    }

    func bytesIn() -> Int {
        lua_getfield(state, 1, "bytes_in")
        bytes.withUnsafeBytes { bytes in
            _ = lua_pushlstring(state, bytes.bindMemory(to: CChar.self).baseAddress, bytes.count)
        }
        lua_callk(state, 1, 1, 0, nil)
        defer { lua_settop(state, 1) }
        return Int(lua_tointegerx(state, 2, nil))
    }

    /// Counts the records as the app's own type, which is what `LuaSharedCore.page` makes of the same tables.
    func records() -> Int {
        lua_getfield(state, 1, "records")
        lua_pushinteger(state, Int64(size))
        lua_callk(state, 1, 1, 0, nil)
        defer { lua_settop(state, 1) }
        let records = (0..<lua_rawlen(state, 2)).map { offset in
            lua_settop(state, 2)
            lua_rawgeti(state, 2, Int64(offset) + 1)
            return record()
        }
        return records.count
    }

    /// The core calls a C function, which captures nothing, so its counter is a light userdata in its upvalue.
    func callbacks() -> Int {
        let counter = CallCounter()
        lua_getfield(state, 1, "callback")
        lua_pushinteger(state, Int64(size))
        lua_pushlightuserdata(state, Unmanaged.passUnretained(counter).toOpaque())
        lua_pushcclosure(state, countCall, 1)
        withExtendedLifetime(counter) { lua_callk(state, 2, 0, 0, nil) }
        return counter.calls
    }

    /// The record at stack index 3. Its fields stay on the stack.
    private func record() -> ProductSummary {
        ProductSummary(
            id: lua_tointegerx(state, field("id"), nil), title: string("title"), price: number("price"),
            discountedPrice: number("discounted_price"), rating: number("rating"), thumbnail: string("thumbnail"))
    }

    private func number(_ name: String) -> Double {
        lua_tonumberx(state, field(name), nil)
    }

    private func string(_ name: String) -> String {
        String(cString: lua_tolstring(state, field(name), nil))
    }

    /// Pushes the record's field `name` and returns its stack index.
    private func field(_ name: String) -> Int32 {
        lua_getfield(state, 3, name)
        return lua_gettop(state)
    }
}

private final class CallCounter {
    var calls = 0
}

private let countCall: lua_CFunction = { state in
    // `lua_upvalueindex(1)`, written out because Swift imports no function-like macro.
    let counter = lua_touserdata(state, -LUAI_MAXSTACK - 1000 - 1)!
    Unmanaged<CallCounter>.fromOpaque(counter).takeUnretainedValue().calls += 1
    return 0
}
