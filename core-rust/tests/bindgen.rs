use std::env::consts::{DLL_PREFIX, DLL_SUFFIX};
use std::fs;
use std::path::Path;
use std::process::Command;

#[test]
fn bindgen_writes_kotlin_bindings_naming_the_core_object_the_boundary_callback_and_the_storage_port(
) {
    let bindgen = Path::new(env!("CARGO_BIN_EXE_uniffi-bindgen"));
    // `cargo test` leaves the cdylib in `deps`; only `cargo build` copies it beside the binaries.
    let library = bindgen
        .with_file_name("deps")
        .join(format!("{DLL_PREFIX}shared_core{DLL_SUFFIX}"));
    let out_dir = tempfile::tempdir().expect("a temp dir");

    let status = Command::new(bindgen)
        .args(["generate", "--library", "--language", "kotlin", "--out-dir"])
        .arg(out_dir.path())
        .arg(&library)
        .status()
        .expect("uniffi-bindgen runs");

    assert_eq!(status.code(), Some(0));
    let kotlin = fs::read_to_string(out_dir.path().join("bench/rust/shared_core.kt"))
        .expect("the bindings are written to the bench.rust package");
    let core_class = kotlin
        .lines()
        .find(|line| line.starts_with("open class Core:"))
        .map(str::trim_end);
    assert_eq!(
        core_class,
        Some("open class Core: Disposable, AutoCloseable, CoreInterface")
    );
    let storage_port = kotlin
        .lines()
        .find(|line| line.contains("interface StoragePort"))
        .map(str::trim_end);
    assert_eq!(storage_port, Some("public interface StoragePort {"));
    let callback_interface = kotlin
        .lines()
        .find(|line| line.contains("interface BoundaryCallback"))
        .map(str::trim_end);
    assert_eq!(
        callback_interface,
        Some("public interface BoundaryCallback {")
    );
}
