import Foundation
import SharedCoreRust

/// Benchmarks 1–5 through UniFFI's Swift bindings at one `size`: the call count, string length in bytes, byte
/// count or record count. Inputs are built once here, so a measured call does nothing but cross into the core.
struct RustBoundaryWorkload: BoundaryWorkload {
    let size: Int
    // ASCII, so one character is one UTF-8 byte.
    private let text: String
    private let bytes: Data

    init(size: Int) {
        self.size = size
        text = String(repeating: "x", count: size)
        bytes = Data(count: size)
    }

    func noOpCalls() -> Int {
        for _ in 0..<size { noOp() }
        return size
    }

    func stringRoundTrip() -> String {
        echo(text: text)
    }

    func bytesIn() -> Int {
        Int(SharedCoreRust.bytesIn(bytes: bytes))
    }

    func records() -> Int {
        SharedCoreRust.records(count: UInt32(size)).count
    }

    func callbacks() -> Int {
        let counter = CallCounter()
        callback(times: Int32(size), onCall: counter)
        return counter.calls
    }
}

/// Counts the core's calls back. `@unchecked` because `callback` calls it only on the calling thread, before it
/// returns; a lock would add its own cost to every measured call.
private final class CallCounter: BoundaryCallback, @unchecked Sendable {
    var calls = 0

    func onCall(index _: Int32) {
        calls += 1
    }
}
