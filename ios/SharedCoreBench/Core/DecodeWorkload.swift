/// Benchmark 6: decode one generated page through whichever core implements it, storing nothing.
protocol DecodeWorkload {
    /// The decoded page's counts; nil when the page didn't decode.
    func decode() -> IngestResult?
}
