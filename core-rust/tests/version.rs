use shared_core::core_version;

#[test]
fn core_version_is_the_crate_version() {
    assert_eq!(core_version(), "0.1.0");
}
