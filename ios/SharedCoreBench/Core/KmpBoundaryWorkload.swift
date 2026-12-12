import SharedCore

/// Benchmarks 1–5 through the K/N → Objective-C bridge at one `size`: the call count, string length in bytes,
/// byte count or record count. Inputs are built once here, so a measured call does nothing but cross into
/// the core.
struct KmpBoundaryWorkload: BoundaryWorkload {
    let size: Int
    // ASCII, so one character is one UTF-8 byte.
    private let text: String
    private let bytes: KotlinByteArray

    init(size: Int) {
        self.size = size
        text = String(repeating: "x", count: size)
        bytes = KotlinByteArray(size: Int32(size))
    }

    func noOpCalls() -> Int {
        for _ in 0..<size { Boundary.shared.noOp() }
        return size
    }

    func stringRoundTrip() -> String {
        Boundary.shared.echo(text: text)
    }

    func bytesIn() -> Int {
        Int(Boundary.shared.bytesIn(bytes: bytes))
    }

    func records() -> Int {
        Boundary.shared.records(count: Int32(size)).count
    }

    func callbacks() -> Int {
        var calls = 0
        Boundary.shared.callback(times: Int32(size)) { _ in calls += 1 }
        return calls
    }
}
