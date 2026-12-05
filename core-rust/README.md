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
