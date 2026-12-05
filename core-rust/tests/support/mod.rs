use std::path::Path;

use shared_core::{EmbeddedStorage, StoragePort};

/// A storage port over the embedded schema and SQL on rusqlite, standing in for the app's port: the
/// twin of core-kmp's `JdbcTestPort.kt`.
pub fn rusqlite_test_port() -> Box<dyn StoragePort> {
    Box::new(EmbeddedStorage::open(Path::new(":memory:")).expect("an in-memory database opens"))
}
