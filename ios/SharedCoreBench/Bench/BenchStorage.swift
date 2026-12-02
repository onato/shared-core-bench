import Foundation

extension StorageVariant {
    /// The variant `make bench` names in `BENCH_STORAGE`, embedded when it names none; nil for a name no
    /// variant has, so a typo fails the run instead of measuring embedded under the wrong label.
    init?(benchEnvironment environment: [String: String]) {
        self.init(rawValue: environment["BENCH_STORAGE"] ?? StorageVariant.embedded.rawValue)
    }
}
