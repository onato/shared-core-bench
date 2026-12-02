import Foundation

/// Where the app keeps its choices across restarts.
struct AppSettings {
    let defaults: UserDefaults

    var storage: StorageVariant {
        get { defaults.string(forKey: "storage").flatMap(StorageVariant.init(rawValue:)) ?? .embedded }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "storage") }
    }

    /// Set by launching with `-emptyCache YES`, for a cold start without the products an earlier launch stored.
    var startsEmpty: Bool {
        defaults.bool(forKey: "emptyCache")
    }
}

/// Where the core keeps its products: its own SQLite, or the app's Swift port handed pages in batches or one
/// product at a time.
enum StorageVariant: String, CaseIterable {
    case embedded, batched, chatty

    var label: String {
        switch self {
        case .embedded: "Embedded"
        case .batched: "Delegated, batched"
        case .chatty: "Delegated, chatty"
        }
    }
}
