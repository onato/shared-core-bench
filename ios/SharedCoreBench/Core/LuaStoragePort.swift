import SharedCore
import SharedCoreLua

/// The Lua core's storage port over the app's KMP-typed `SqliteStoragePort`: a Lua table of C functions. A C function
/// captures nothing, so each is a Lua closure that carries this port as a light userdata in its upvalue.
final class LuaStoragePort {
    fileprivate let port: SharedCore::StoragePort

    init(port: SharedCore::StoragePort) {
        self.port = port
    }

    /// Pushes the table of functions. The state doesn't retain the port, which has to outlive it.
    func push(onto state: OpaquePointer) {
        lua_createtable(state, 0, 8)
        register("transaction", on: state) { PortCall(state: $0!).transaction() }
        register("upsert", on: state) { PortCall(state: $0!).upsert() }
        register("upsert_one", on: state) { PortCall(state: $0!).upsertOne() }
        register("mark_missing_deleted", on: state) { PortCall(state: $0!).markMissingDeleted() }
        register("query", on: state) { PortCall(state: $0!).query() }
        register("get", on: state) { PortCall(state: $0!).get() }
        register("categories", on: state) { PortCall(state: $0!).categories() }
        register("stats", on: state) { PortCall(state: $0!).stats() }
    }

    private func register(_ name: String, on state: OpaquePointer, _ function: lua_CFunction) {
        lua_pushlightuserdata(state, Unmanaged.passUnretained(self).toOpaque())
        lua_pushcclosure(state, function, 1)
        lua_setfield(state, -2, name)
    }
}

/// One call from Lua, its arguments from stack index 1. Each method returns how many results it pushed.
///
/// Lua raises an error with `longjmp`, which must not cross a Swift frame: a failure is returned as nil and a message,
/// never raised, and a transaction's block runs under `lua_pcallk`.
private struct PortCall {
    let state: OpaquePointer

    private var port: SharedCore::StoragePort {
        // `lua_upvalueindex(1)`, written out: Swift imports neither it nor `LUA_REGISTRYINDEX`, which it starts from.
        let upvalue = lua_touserdata(state, -LUAI_MAXSTACK - 1000 - 1)!
        return Unmanaged<LuaStoragePort>.fromOpaque(upvalue).takeUnretainedValue().port
    }

    func transaction() -> Int32 {
        written(port.transaction {
            lua_pushvalue(state, 1)
            // The block returns true, or nil and a message; the message is on top too when it raises one.
            guard lua_pcallk(state, 0, 2, 0, 0, nil) == LUA_OK, lua_toboolean(state, -2) != 0 else {
                return StorageError(message: String(cString: lua_tolstring(state, -1, nil)))
            }
            return Stored(value: KotlinUnit.shared)
        })
    }

    func upsert() -> Int32 {
        let items = elements(ofArrayAt: 1, above: 2, read: row)
        return written(port.upsert(items: items, generation: lua_tointegerx(state, 2, nil)))
    }

    func upsertOne() -> Int32 {
        written(port.upsertOne(item: row(at: 1), generation: lua_tointegerx(state, 2, nil)))
    }

    func markMissingDeleted() -> Int32 {
        written(port.markMissingDeleted(generation: lua_tointegerx(state, 1, nil)))
    }

    func query() -> Int32 {
        let cursor = lua_type(state, 2) == LUA_TNIL ? nil : KotlinLong(value: lua_tointegerx(state, 2, nil))
        let size = Int32(lua_tointegerx(state, 3, nil))
        let rows = port.query(query: filters(), cursor: cursor, size: size)
        return answer(rows) { (summaries: [SharedCore::ProductSummary]) in pushArray(summaries, push: pushSummary) }
    }

    func get() -> Int32 {
        answer(port.get(id: lua_tointegerx(state, 1, nil))) { (detail: SharedCore::ProductDetail?) in
            if let detail { pushDetail(detail) } else { lua_pushnil(state) }
        }
    }

    func categories() -> Int32 {
        answer(port.categories()) { pushArray($0, push: pushString) }
    }

    func stats() -> Int32 {
        answer(port.stats()) { (stats: SharedCore::CoreStats) in
            lua_createtable(state, 0, 2)
            set("product_count", stats.productCount)
            set("deleted_count", stats.deletedCount)
        }
    }

    private func written(_ result: any StorageResult) -> Int32 {
        answer(result) { (_: KotlinUnit) in lua_pushboolean(state, 1) }
    }

    /// Pushes what `result` stored, as the type the port's method documents for it, or nil and its message.
    private func answer<T>(_ result: any StorageResult, push: (T) -> Void) -> Int32 {
        switch onEnum(of: result) {
        case let .stored(stored):
            // swiftlint:disable:next force_cast
            push(stored.value as! T)
            return 1
        case let .storageError(error):
            lua_pushnil(state)
            lua_pushstring(state, error.message)
            return 2
        }
    }
}

/// Reading a call's arguments. Every field read stays on the stack.
private extension PortCall {
    /// A row, its fields and a tag take 13 of the 20 slots Lua gives a call without `lua_checkstack`.
    func row(at table: Int32) -> SharedCore::ProductDetail {
        SharedCore::ProductDetail(
            id: integer("id", in: table), title: string("title", in: table)!,
            description: string("description", in: table)!, category: string("category", in: table)!,
            brand: string("brand", in: table), price: number("price", in: table)!,
            discountPercentage: number("discount_percentage", in: table)!, rating: number("rating", in: table)!,
            stock: integer("stock", in: table), thumbnail: string("thumbnail", in: table)!, tags: tags(in: table))
    }

    func tags(in table: Int32) -> [String] {
        lua_getfield(state, table, "tags")
        let array = lua_gettop(state)
        return elements(ofArrayAt: array, above: array) { String(cString: lua_tolstring(state, $0, nil)) }
    }

    func filters() -> SharedCore::Query {
        SharedCore::Query(
            text: string("text", in: 1)!, category: string("category", in: 1),
            minPrice: number("min_price", in: 1).map(KotlinDouble.init(value:)),
            maxPrice: number("max_price", in: 1).map(KotlinDouble.init(value:)), sort: kmpSort(string("sort", in: 1)!))
    }

    /// What `read` makes of each element of the array at stack index `array`, given the element's own index. The
    /// stack is cut back to `top` before each, so a long array doesn't grow it.
    func elements<Element>(ofArrayAt array: Int32, above top: Int32, read: (Int32) -> Element) -> [Element] {
        (0..<lua_rawlen(state, array)).map { offset in
            lua_settop(state, top)
            lua_rawgeti(state, array, Int64(offset) + 1)
            return read(top + 1)
        }
    }

    func integer(_ field: String, in table: Int32) -> Int64 {
        lua_getfield(state, table, field)
        return lua_tointegerx(state, -1, nil)
    }

    func number(_ field: String, in table: Int32) -> Double? {
        lua_getfield(state, table, field) == LUA_TNIL ? nil : lua_tonumberx(state, -1, nil)
    }

    func string(_ field: String, in table: Int32) -> String? {
        lua_getfield(state, table, field)
        return lua_tolstring(state, -1, nil).map { String(cString: $0) }
    }
}

/// Pushing a call's results.
private extension PortCall {
    func pushSummary(_ summary: SharedCore::ProductSummary) {
        lua_createtable(state, 0, 6)
        set("id", summary.id)
        set("title", summary.title)
        set("price", summary.price)
        set("discounted_price", summary.discountedPrice)
        set("rating", summary.rating)
        set("thumbnail", summary.thumbnail)
    }

    /// `detail`'s stored columns; the core adds the rating bucket and the stock status itself.
    func pushDetail(_ detail: SharedCore::ProductDetail) {
        lua_createtable(state, 0, 14)
        set("id", detail.id)
        set("title", detail.title)
        set("description", detail.description_)
        set("category", detail.category)
        set("brand", detail.brand)
        set("price", detail.price)
        set("discount_percentage", detail.discountPercentage)
        set("discounted_price", detail.discountedPrice)
        set("rating", detail.rating)
        set("stock", detail.stock)
        set("thumbnail", detail.thumbnail)
        pushArray(detail.tags, push: pushString)
        lua_setfield(state, -2, "tags")
    }

    func pushArray<Element>(_ elements: [Element], push: (Element) -> Void) {
        lua_createtable(state, Int32(elements.count), 0)
        for (offset, element) in elements.enumerated() {
            push(element)
            lua_rawseti(state, -2, Int64(offset) + 1)
        }
    }

    func pushString(_ string: String) {
        lua_pushstring(state, string)
    }

    func set(_ field: String, _ value: Int64) {
        lua_pushinteger(state, value)
        lua_setfield(state, -2, field)
    }

    func set(_ field: String, _ value: Double) {
        lua_pushnumber(state, value)
        lua_setfield(state, -2, field)
    }

    /// A nil `value` leaves the field out, as nil does in Lua.
    func set(_ field: String, _ value: String?) {
        lua_pushstring(state, value)
        lua_setfield(state, -2, field)
    }
}

private func kmpSort(_ sort: String) -> SharedCore::Sort {
    switch sort {
    case "price-asc": .priceAsc
    case "price-desc": .priceDesc
    case "rating-desc": .ratingDesc
    // The core has no other sort than "id".
    default: .id
    }
}
