import Foundation

/// Deterministic product pages in the dummyjson shape: a port of Android's `ProductFixtures`, byte for byte, so
/// both apps benchmark the same input.
enum ProductFixtures {
    /// The `count` products after the first `skip` of `total`; ids number from `skip + 1`.
    static func page(count: Int, seed: Int64, skip: Int, total: Int) -> Data {
        var random = KotlinRandom(seed: seed + Int64(skip))
        let products = (skip + 1..<skip + count + 1).map { id in
            let price = Double(random.nextInt(from: 100, until: 100_000)) / 100
            let title = "Product \(UInt64(bitPattern: random.nextLong()))"
            return #"{"id":\#(id),"title":"\#(title)","description":"A product","#
                + #""category":"beauty","brand":"Essence","price":\#(price),"discountPercentage":7.5,"rating":4.5,"#
                + #""stock":5,"thumbnail":"https://cdn.dummyjson.com/\#(id).png","tags":["beauty","bench"]}"#
        }
        let page = #"{"products":[\#(products.joined(separator: ","))],"total":\#(total),"skip":\#(skip),"#
            + #""limit":\#(count)}"#
        return Data(page.utf8)
    }
}

// swiftlint:disable identifier_name - the names are XorWowRandom.kt's, so the two read side by side.
/// Kotlin's `Random(seed: Long)`: the XorWow generator `kotlin.random.XorWowRandom`, with `Random`'s own `nextLong`
/// and bounded `nextInt`. Every operation wraps, as Kotlin's `Int` arithmetic does.
private struct KotlinRandom {
    private var x, y, z, w, v, addend: Int32

    init(seed: Int64) {
        let seed1 = Int32(truncatingIfNeeded: seed)
        let seed2 = Int32(truncatingIfNeeded: seed >> 32)
        (x, y, z, w, v) = (seed1, seed2, 0, 0, ~seed1)
        addend = (seed1 << 10) ^ Int32(bitPattern: UInt32(bitPattern: seed2) >> 4)
        for _ in 0..<64 {
            _ = nextInt()
        }
    }

    mutating func nextInt() -> Int32 {
        var t = x
        t ^= Int32(bitPattern: UInt32(bitPattern: t) >> 2)
        (x, y, z) = (y, z, w)
        let v0 = v
        w = v0
        t = (t ^ (t << 1)) ^ v0 ^ (v0 << 4)
        v = t
        addend &+= 362_437
        return t &+ addend
    }

    mutating func nextLong() -> Int64 {
        (Int64(nextInt()) << 32) &+ Int64(nextInt())
    }

    /// Kotlin's rejection sampling for a range whose width isn't a power of two, the only kind the fixtures use.
    mutating func nextInt(from: Int32, until: Int32) -> Int32 {
        let width = until - from
        var bits, value: Int32
        repeat {
            bits = Int32(bitPattern: UInt32(bitPattern: nextInt()) >> 1)
            value = bits % width
        } while bits &- value &+ (width - 1) < 0
        return from + value
    }
}
// swiftlint:enable identifier_name
