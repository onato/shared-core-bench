import Foundation
import Observation

/// The core the app runs on, opened on the core and storage variant the settings hold.
@MainActor @Observable
final class AppModel {
    private(set) var core: CoreKind
    private(set) var storage: StorageVariant
    /// `nil` when `core` couldn't open its database.
    private(set) var list: ProductListModel?
    var showsSettings = false
    private let settings: AppSettings
    private let open: (CoreKind, StorageVariant, _ empty: Bool) -> SharedCore?
    private let fetch: (FetchRequest) async -> FetchResult
    private let now: () -> Date

    init(
        settings: AppSettings,
        open: @escaping (CoreKind, StorageVariant, _ empty: Bool) -> SharedCore?,
        fetch: @escaping (FetchRequest) async -> FetchResult,
        now: @escaping () -> Date,
        onFirstPage: (() -> Void)? = nil
    ) {
        let core = settings.core
        let storage = settings.storage
        self.core = core
        self.storage = storage
        self.settings = settings
        self.open = open
        self.fetch = fetch
        self.now = now
        list = open(core, storage, settings.startsEmpty).map {
            ProductListModel(core: $0, fetch: fetch, pageSize: Self.pageSize, now: now, onFirstPage: onFirstPage)
        }
    }

    /// Reopens on `core`, on an empty database, as choosing a storage variant does.
    func choose(_ core: CoreKind) {
        self.core = core
        settings.core = core
        reopen()
    }

    /// Reopens the core on `storage`, on an empty database so no variant reads another's rows.
    func choose(_ storage: StorageVariant) {
        self.storage = storage
        settings.storage = storage
        reopen()
    }

    private func reopen() {
        list = open(core, storage, true).map {
            ProductListModel(core: $0, fetch: fetch, pageSize: Self.pageSize, now: now)
        }
    }

    private static let pageSize = 20
}
