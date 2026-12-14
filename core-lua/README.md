# core-lua

The Lua core, on Lua 5.4. `make test-core CORE=lua` runs its busted specs, `make lint` runs luacheck
and `make coverage` runs luacov with a 100% line gate.

## The rocks live in `lua_modules`, built for Lua 5.4

`make lua-rocks` (part of `make bootstrap`) installs the rocks `shared-core-dev-1.rockspec` pins into
`core-lua/lua_modules`, which is gitignored. Run the tools from there (`lua_modules/bin/busted`), as
the Makefile does: each wrapper names the Lua 5.4 interpreter it was installed for.

Never the default `lua` or a bare `luarocks`. Homebrew's `lua` is 5.5 and its `luarocks` targets
that; `lua@5.4` is keg-only, so the Makefile points luarocks at the keg. It also passes
`--deps-mode one`: without it a rock in the system tree satisfies a pin, is left out of
`lua_modules`, and the tool that needs it fails at `require`.

## Pinned SQLite

`lsqlite3complete` compiles its own SQLite amalgamation. 0.9.7-1 bundles SQLite 3.53.0, the release
nearest the 3.54.1 that the Rust core's rusqlite bundles (0.9.5-1, the only other release with a
source rock, is older). Check with `sqlite3.version()` after changing the pin, and update this line.

## Coverage counts every file under `src/`

luacov reports only the files a run loads unless told otherwise, so `.luacov` sets
`includeuntestedfiles`: a module no spec requires counts as missed lines. luacov also adds to an
earlier run's `luacov.stats.out`, so `make coverage` deletes it first. luacov has no threshold of
its own; `scripts/coverage_lua.py` reads the report's Total row and fails below the gate in
`gates.mk`.

## luacheck reads no `.luacheckrc`

`make lint` passes `--no-config`, so a warning is fixed, not ignored in a config file. `spec/` is
checked apart from `src/`, with busted's globals allowed (`gates.mk`). luacheck 1.2.0 can't be told
to skip inline options, so don't write a `-- luacheck:` comment: the review treats one as a
loosened gate.

## lua-cjson decodes every number as a float

The pinned lua-cjson reads `3` and `3.0` alike as the float `3.0`, and has no option that keeps
integers, so `math.type` can't tell an integer field from a whole-number float. `product.lua` takes
any number with an integer value (`math.tointeger`) as an `id` or `stock`; #651 is where `3.0` gets
rejected. It decodes JSON `null` to `cjson.null`, a userdata, never `nil`.

## Storage: the schema grows with the issues, and how a spec makes it fail

`storage.lua` translates core-rust's schema and SQL, but a column arrives with the issue that gives it a
value: `discounted_price` with `detail` (#613), `seen_generation` with `refresh` (#617).

`spec/storage_spec.lua` fails a write with a trigger another connection creates (`RAISE(ABORT)` on one `id`,
so the rows before it are written first), and a commit with another connection's open read transaction:
its shared lock lets the ingest write but not commit. lsqlite3 raises nothing on either: `exec` and a
statement's `reset` return the result code, and `prepare` returns nil.
