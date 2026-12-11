/// Benchmarks 1–5 at one size, through whichever core's bridge implements them. Each probe returns what it
/// counted, so a benchmark can check the call did its whole size of work.
protocol BoundaryWorkload {
    func noOpCalls() -> Int
    func stringRoundTrip() -> String
    func bytesIn() -> Int
    func records() -> Int
    func callbacks() -> Int
}
