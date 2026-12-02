import Observation

/// The core the app runs on, opened on the storage variant the settings hold.
@MainActor @Observable
final class AppModel {
    private(set) var storage: StorageVariant
    private(set) var list: ProductListModel
    var showsSettings = false
    private let settings: AppSettings
    private let open: (StorageVariant, _ empty: Bool) -> SharedCore
    private let fetch: (FetchRequest) async -> FetchResult

    init(
        settings: AppSettings,
        open: @escaping (StorageVariant, _ empty: Bool) -> SharedCore,
        fetch: @escaping (FetchRequest) async -> FetchResult,
        onFirstPage: (() -> Void)? = nil
    ) {
        storage = settings.storage
        self.settings = settings
        self.open = open
        self.fetch = fetch
        list = ProductListModel(
            core: open(settings.storage, settings.startsEmpty), fetch: fetch, pageSize: Self.pageSize,
            onFirstPage: onFirstPage)
    }

    /// Reopens the core on `storage`, on an empty database so no variant reads another's rows.
    func choose(_ storage: StorageVariant) {
        self.storage = storage
        settings.storage = storage
        list = ProductListModel(core: open(storage, true), fetch: fetch, pageSize: Self.pageSize)
    }

    private static let pageSize = 20
}
