# core-rust

The Rust core. Its storage is rusqlite over SQLite, behind the port in `src/storage_port.rs`;
`src/storage.rs` is the embedded implementation. `make test-core CORE=rust`, `make lint` and
`make coverage` run it, with a 100% line gate.

## Run cargo from `core-rust/`

`rust-toolchain.toml` pins the toolchain, and it applies only when cargo starts inside this
directory. From the repo root, `cargo test --manifest-path core-rust/Cargo.toml` runs the global
toolchain, which can't parse the v4 `Cargo.lock`. Use `cd core-rust && cargo …`, as the Makefile
does.

## A `?` alone on a line fails the coverage gate

The gate counts lines. An error `?` that no test reaches is fine while it shares a line with code
that runs. After `cargo fmt` it can end up alone on a `)?;` line, which is then an uncovered line
(#473, #477). Bind the arguments first, so the call and its `?` stay on one executed line:

```rust
let product = params![row.id, row.title, /* … */];
connection.execute(UPSERT, product)?;
```

Don't add a coverage exclusion for it. When the error path matters, a failing-port test should
cover it.

## The outer-loop red when the API doesn't exist yet

If the contract cases call a function that doesn't exist, the build fails and no case runs, so
that isn't a red run. Declare the function first with a `todo!()` body. The cases then compile and
fail by panicking. Each run stops at the first case that panics, not after listing all of them
(#477). A compiler-forced arm whose test is on the issue's list also stays `todo!()` until that
test has failed (`CLAUDE.md` → TDD).

## What UniFFI asks of the core

`src/ffi.rs` exports the core through UniFFI proc-macros. These only show up once code runs
(#487, #489, #490):

- **Exported objects are `Send + Sync`.** The core sits in a `Mutex` inside the exported `Core`,
  so a trait the core holds needs a `Send` bound, as `StoragePort` has. A trait the core takes
  that isn't `Send + Sync` gets an exported twin in `ffi.rs` rather than a new bound on `main`.
- **Foreign-implemented traits use `callback_interface`, not `with_foreign`.** `with_foreign`
  generates a `?` on the attribute's line that only a foreign caller reaches, so the 100% line
  gate fails, and stable Rust has no `#[coverage(off)]`. `callback_interface` gives Kotlin the
  same interface and leaves no uncovered line. The rest of the generated scaffolding counts no
  lines, so it needs no exclusion.
- **Errors crossing UniFFI are enums, and no field is named `message`.** A struct error can't be
  declared `#[uniffi::remote]`, so `crate::StorageError` gets an enum twin,
  `StorageError::Failed { reason }`, with conversions both ways. A `message` field would be
  declared twice in the generated Kotlin exception, beside `Throwable.message` (#489).
- **The foreign port's transaction is `begin`, `commit` and `rollback`, not a block.** Lending the
  core's borrowed closure to a foreign callback needed `unsafe`, and `#![forbid(unsafe_code)]` in
  `src/lib.rs` rules that out (#489, #521). `ForeignPort::transaction` makes the three calls around
  the block, so a test port needs no reentrancy: `RustPort` in `tests/ffi.rs` logs them and keeps
  its connection in a plain `Mutex`.
- **A throwing callback reads as `StorageError::Failed`.** UniFFI's generated callback catches every
  throwable the foreign side raises and hands it to Rust as an unexpected error, which
  `From<UnexpectedUniFFICallbackError>` turns into `Failed`. The core then reports
  `StorageFailed`, the answer a failure arm gives, so a `TODO()` left in a Kotlin callback fails no
  core-level test (#535). Test a port's failure arms at the port's own interface, not through the
  core. Swift's generated protocol does the same in M5.
- **`cargo test` leaves the cdylib in `target/<profile>/deps`.** Only `cargo build` copies it
  beside the binaries, so a test that runs `uniffi-bindgen` looks for it in `deps`.
