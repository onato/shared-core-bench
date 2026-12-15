import Foundation
import SharedCoreLua

/// The Lua core behind the app's own types, called through the Lua C API on a state of its own, which is no more
/// thread-safe than the core. The core stays at stack index 1 and a call's result is read at index 2. Calls are
/// unprotected: an error raised past the core is a bug, and Lua's panic handler prints its message and aborts.
final class LuaSharedCore: SharedCore {
    private static let opener =
        "return require('shared_core').open_core(..., { base_url = 'https://dummyjson.com/products', page_size = 20 })"
    private static let portOpener =
        "return require('shared_core').with_port({ base_url = 'https://dummyjson.com/products', page_size = 20 }, ...)"

    private let state: OpaquePointer
    /// Kept for `state`, which holds it unretained.
    private let port: LuaStoragePort?

    private init(state: OpaquePointer, port: LuaStoragePort? = nil) {
        self.state = state
        self.port = port
    }

    deinit {
        scb_close(state)
    }

    /// The Lua core on `storage` at `dbPath`; `empty` first deletes the database. `nil` when it can't be opened.
    static func open(_ storage: StorageVariant, dbPath: String, empty: Bool) -> LuaSharedCore? {
        if empty {
            for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: dbPath + suffix) }
        }
        switch storage {
        case .embedded: return open(dbPath: dbPath)
        case .batched: return create(swiftPortAt: dbPath, calls: .batched)
        case .chatty: return create(swiftPortAt: dbPath, calls: .chatty)
        }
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

    /// The Lua core on the app's own `SqliteStoragePort` at `dbPath`, handing it each page as `calls` says.
    /// `nil` when the port can't open it.
    static func create(swiftPortAt dbPath: String, calls: PortCalls) -> LuaSharedCore? {
        guard let sqlite = SqliteStoragePort(dbPath: dbPath) else {
            return nil
        }
        let state = scb_open(LuaCore.directory.path())!
        let port = LuaStoragePort(port: sqlite)
        luaL_loadstring(state, portOpener)
        port.push(onto: state)
        lua_pushstring(state, luaCalls(calls))
        lua_callk(state, 2, 1, 0, nil)
        return LuaSharedCore(state: state, port: port)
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

    func page(cursor: Int64?, size: Int, query: Query) -> PageResult {
        call("page", arguments: 4) {
            if let cursor { lua_pushinteger(state, cursor) } else { lua_pushnil(state) }
            lua_pushinteger(state, Int64(size))
            pushFilters(query)
            lua_pushstring(state, luaSort(query.sort))
        }
        defer { lua_settop(state, 1) }
        switch string("error") {
        case nil: break
        case "invalid-page-size": return .invalidSize
        default: return .storageFailed
        }
        let hasNext = lua_getfield(state, 2, "next_cursor") != LUA_TNIL
        let nextCursor = hasNext ? lua_tointegerx(state, -1, nil) : nil
        lua_getfield(state, 2, "items")
        return .page(items: elements(ofArrayAt: lua_gettop(state), read: summary), nextCursor: nextCursor)
    }

    func detail(id: Int64) -> DetailResult {
        call("detail", arguments: 1) { lua_pushinteger(state, id) }
        defer { lua_settop(state, 1) }
        guard lua_type(state, 2) == LUA_TTABLE else {
            return .notFound
        }
        guard string("error") == nil else {
            return .storageFailed
        }
        return .found(productDetail())
    }

    func categories() -> CategoriesResult {
        call("categories")
        defer { lua_settop(state, 1) }
        guard string("error") == nil else {
            return .storageFailed
        }
        return .categories(strings(inArrayAt: 2))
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

    /// Pushes the core's `filters` table; a filter left nil stays out of it and keeps every product.
    private func pushFilters(_ query: Query) {
        lua_createtable(state, 0, 4)
        lua_pushstring(state, query.text)
        lua_setfield(state, -2, "text")
        if let category = query.category {
            lua_pushstring(state, category)
            lua_setfield(state, -2, "category")
        }
        if let minPrice = query.minPrice {
            lua_pushnumber(state, minPrice)
            lua_setfield(state, -2, "min_price")
        }
        if let maxPrice = query.maxPrice {
            lua_pushnumber(state, maxPrice)
            lua_setfield(state, -2, "max_price")
        }
    }

    private func summary(at table: Int32) -> ProductSummary {
        ProductSummary(
            id: integer("id", in: table), title: string("title", in: table)!, price: number("price", in: table),
            discountedPrice: number("discounted_price", in: table), rating: number("rating", in: table),
            thumbnail: string("thumbnail", in: table)!)
    }

    /// Every field stays on the stack until `detail` returns: 18 of the 20 slots Lua gives without `lua_checkstack`.
    private func productDetail() -> ProductDetail {
        ProductDetail(
            id: integer("id"),
            title: string("title")!,
            description: string("description")!,
            category: string("category")!,
            brand: string("brand"),
            price: number("price"),
            discountPercentage: number("discount_percentage"),
            discountedPrice: number("discounted_price"),
            rating: number("rating"),
            ratingBucket: ratingBucket(string("rating_bucket")!),
            stock: integer("stock"),
            stockStatus: stockStatus(string("stock_status")!),
            thumbnail: string("thumbnail")!,
            tags: tags())
    }

    private func tags() -> [String] {
        lua_getfield(state, 2, "tags")
        return strings(inArrayAt: lua_gettop(state))
    }

    private func strings(inArrayAt array: Int32) -> [String] {
        elements(ofArrayAt: array) { String(cString: lua_tolstring(state, $0, nil)) }
    }

    /// What `read` makes of each element of the array at stack index `array`, given the element's own index. The
    /// stack is cut back to `array` before each, so a long array doesn't grow it.
    private func elements<Element>(ofArrayAt array: Int32, read: (Int32) -> Element) -> [Element] {
        (0..<lua_rawlen(state, array)).map { offset in
            lua_settop(state, array)
            lua_rawgeti(state, array, Int64(offset) + 1)
            return read(array + 1)
        }
    }

    private func integer(_ field: String, in table: Int32 = 2) -> Int64 {
        lua_getfield(state, table, field)
        return lua_tointegerx(state, -1, nil)
    }

    private func number(_ field: String, in table: Int32 = 2) -> Double {
        lua_getfield(state, table, field)
        return lua_tonumberx(state, -1, nil)
    }

    private func string(_ field: String, in table: Int32 = 2) -> String? {
        lua_getfield(state, table, field)
        return lua_tolstring(state, -1, nil).map { String(cString: $0) }
    }
}

private func luaCalls(_ calls: PortCalls) -> String {
    switch calls {
    case .batched: "batched"
    case .chatty: "chatty"
    }
}

private func luaSort(_ sort: Sort) -> String {
    switch sort {
    case .id: "id"
    case .priceAsc: "price-asc"
    case .priceDesc: "price-desc"
    case .ratingDesc: "rating-desc"
    }
}

private func ratingBucket(_ bucket: String) -> RatingBucket {
    switch bucket {
    case "excellent": .excellent
    case "good": .good
    case "fair": .fair
    // The core has no other bucket than "poor".
    default: .poor
    }
}

private func stockStatus(_ status: String) -> StockStatus {
    switch status {
    case "in-stock": .inStock
    case "low-stock": .lowStock
    // The core has no other status than "out-of-stock".
    default: .outOfStock
    }
}
