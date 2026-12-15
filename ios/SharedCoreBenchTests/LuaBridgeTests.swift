import Foundation
import SharedCoreLua
import SQLite3
import Testing

struct LuaBridgeTests {
    @Test func swiftOpensTheLuaCoreOnTheFrameworksResourcesAndReadsItsVersion() throws {
        let state = try #require(scb_open(LuaCore.directory.path()), "\(String(cString: scb_last_error()))")
        defer { scb_close(state) }

        luaL_loadstring(state, "return require('shared_core').version()")
        lua_pcallk(state, 0, 1, 0, 0, nil)

        #expect(String(cString: try #require(lua_tolstring(state, -1, nil))) == "dev-1")
    }

    /// lsqlite3 carries a SQLite of its own, and its `sqlite3_*` symbols would win over the OS's at link time.
    /// The test bundle links what the app links, so its SQLite is the one `SqliteStoragePort` gets.
    @Test func linkingTheLuaCoreLeavesSwiftOnTheOperatingSystemsSQLite() throws {
        typealias LibVersion = @convention(c) () -> UnsafePointer<CChar>
        let system = try #require(dlopen("/usr/lib/libsqlite3.dylib", RTLD_LAZY))
        let systemVersion = unsafeBitCast(try #require(dlsym(system, "sqlite3_libversion")), to: LibVersion.self)

        #expect(String(cString: sqlite3_libversion()) == String(cString: systemVersion()))
    }
}
