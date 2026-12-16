# core-lua

The Lua core, on Lua 5.4. `make test-core CORE=lua` runs its busted specs, `make lint` runs luacheck
and `make coverage` runs luacov with a 100% line gate. The C bridge in `bridge/` has its own tests and
gate, below.

## A ported feature takes the twins of core-rust's own tests

The contract cases don't reach everything core-rust tests, and the line gate can't tell: a guard or
a character class on one line counts as covered whichever way it goes. Before writing a feature
that core-rust already has, read its tests in `core-rust/tests/`: `storage.rs` (a failed write,
soft delete and read, one read per call), `query.rs` (search escaping, a sort cursor),
`storage_port.rs`, `ingest.rs`, `product.rs`, `boundary.rs` and `workloads.rs`. A Lua module's
twins are in the file of its name; `remote_paging.lua` and `init.lua` have none, and theirs are in
`ingest.rs`.

Each test there that no contract case stands in for gets a Lua spec in the inner loop, red before
its code, also when the issue says "Tests to write first: none". Every new storage read needs its
`storage-failed` spec this way. The review asked for these twins on #660 and #666.

## The rocks live in `lua_modules`, built for Lua 5.4

`make lua-rocks` installs the rocks `shared-core-dev-1.rockspec` pins into `core-lua/lua_modules`,
which is gitignored. The test, lint and coverage targets run it first when the tree is missing or
older than the rockspec, so a fresh worktree needs no setup beyond `make bootstrap`'s Lua 5.4 and
luarocks. Run the tools from there (`lua_modules/bin/busted`), as the Makefile does: each wrapper
names the Lua 5.4 interpreter it was installed for.

lua-cjson comes from upstream's 2.1.0.14 tag (`LUA_CJSON_ROCKSPEC` in the Makefile): luarocks.org stops at
2.1.0.10. Move that URL, the rockspec's pin and `vendor/lua-cjson` together.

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

luacov reports a `return` that opens a multi-line long string and calls a method on it as missed,
though it runs: `return ([[` … `]]):format(key)` cost #669 a red gate at 99.6%. Hold the string in
a local and format that, as `storage.lua` does with `SUMMARIES_AFTER`.

## The specs run from `core-lua/`

The Makefile runs busted inside `core-lua/`, so a spec opens a file by its path from there: a
contract fixture is `../contract/fixtures/<name>.json`, as in `spec/workloads_spec.lua`.

## luacheck reads no `.luacheckrc`

`make lint` passes `--no-config`, so a warning is fixed, not ignored in a config file. `spec/` is
checked apart from `src/`, with busted's globals allowed (`gates.mk`). luacheck 1.2.0 can't be told
to skip inline options, so don't write a `-- luacheck:` comment: the review treats one as a
loosened gate.

## lua-cjson keeps integers

It decodes `3` to a Lua integer, and `3.0`, `3.5` and `1e2` to floats, so `math.type` tells an integer field
from a whole-number float. An integer past the i64 range saturates and stays one: `99999999999999999999`
decodes to `9223372036854775807`. Its `_VERSION` says `2.1.0.11`: upstream didn't move it with the tag.

After decoding, a saturated integer looks the same as a real limit, so `product.lua` rejects
`9223372036854775807` and `-9223372036854775808` as an `id` or `stock` even when the API sends exactly that,
where Rust and KMP accept them. An integer `price`, `discountPercentage` or `rating` past the range still
saturates. No contract case may pin either difference.

## What else lua-cjson does by default

- JSON `null` decodes to `cjson.null`, a userdata. It is truthy and never equal to `nil`, so
  `if page.total then` and `page.total ~= nil` both let it through. Test for the type wanted
  (`type(value) == "number"`).
- `[]` and `{}` both decode to an empty table with no metatable. `ingest.lua` calls
  `decode_array_with_array_mt(true)` on its own `cjson.new()` instance, and from then on an array,
  and only an array, carries the metatable `cjson.array_mt`. Encoding reads the same mark: an empty
  table encodes as `{}` unless it carries `array_mt`.
- `NaN`, `Infinity` and hex numbers decode as numbers, though none is JSON, unless the instance
  sets `decode_invalid_numbers(false)`, as `ingest.lua` does.
- `cjson.safe` returns `nil` and a message for a body that isn't JSON. Plain `cjson` raises.

## dkjson is vendored, and the specs load that copy

`vendor/dkjson/dkjson.lua` is the file the iOS framework and Android's benchmark APK ship for
`workloads.decode_dkjson`, so `.busted`'s `lpath` puts it ahead of the rock in `lua_modules`: the contract
runner's `require("dkjson")` gets it too. Keep the rockspec's pin on the vendored version. luacov and luacheck
read `src/` and `spec/`, so neither sees it.

What it does differently from lua-cjson:

- An array carries the metatable passed as `decode`'s fifth argument, or by default a fresh one whose
  `__jsontype` is `"array"`. `decode_dkjson` passes `cjson.array_mt`, the mark `product.is_valid` looks for.
- An integer past the i64 range decodes to a float, not to the nearer limit. `product.is_valid` rejects both
  as an `id` or `stock`.
- JSON `null` decodes to `decode`'s third argument, `nil` by default, and a `nil` element leaves nothing in
  its array: `[1, null]` has one element. `decode_dkjson` passes `cjson.null`, so a null among the products
  or in a product's `tags` is still there to be rejected.
- A body that isn't JSON answers `nil`, a position and a message. With a `nil` null, a body of `null` answers
  `nil` and a position alone, so test the message, not the value.
- It recurses once per level of nesting with no depth limit, so a body nested some 55,000 deep raises
  `stack overflow` where lua-cjson stops at 1000 and answers `nil`. `decode_dkjson` calls it through `pcall`.
- It is a looser parser than lua-cjson, and `decode_dkjson` counts pages that `decode` answers `invalid-json`
  for. No benchmark page is one. Among them: text after the first value (`{"products": []} junk`), a trailing
  comma (`[1,]`), a missing comma (`[1 2]`, `{"a": 1 "b": 2}`), a bare decimal point (`1.`), `//` and
  `/* */` comments and a UTF-8 BOM, which it skips as white space, and an unknown escape (`"\x"`), kept as
  the character itself.

## A spec compares a call that returns nothing through a local

`assert.are.equal(nil, f())` errors with "the 'equals' function requires a minimum of 2 arguments"
when `f` returns no value, as `run_case` does on a pass: the call adds no argument.
Assign the result to a local and compare that, as `spec/contract/runner_spec.lua` does.

## Storage: how a spec makes it fail

`storage.lua` translates core-rust's schema and SQL.

`spec/storage_spec.lua` fails a write with a trigger another connection creates (`RAISE(ABORT)` on one `id`,
so the rows before it are written first), and a commit with another connection's open read transaction:
its shared lock lets the ingest write but not commit. lsqlite3 raises nothing on either: `exec` and a
statement's `reset` return the result code, and `prepare` returns nil.

## The storage port is a table of plain functions

`storage_port.lua` gives a port `storage.lua`'s methods, so the core runs the same either way. It calls a port
function without `self` (`port.upsert(rows, generation)`), as a host function registered from C is called. The
specs' port is `spec/support/sqlite_port.lua`, over lsqlite3 with its own copy of the schema and SQL, as the
app's ports have.

A port function that returns `nil` and a message, or raises, is `storage-failed` from the call that made it:
`storage_port.lua` makes every port call through `pcall`. A failed write ends the transaction's block with
`nil` and the message, and the port rolls back. `spec/storage_port_spec.lua`'s `failing_port` makes one
function of the spec port fail from its nth call on, either way.

## The C bridge has host tests and a gate of its own

`bridge/` is plain C. `make test-core CORE=lua` also builds it with clang and runs `bridge/tests`, each
a `.c` file linked into one binary that exits non-zero on a failure. `make coverage` reads that run
with llvm-cov and `scripts/coverage_llvm.py` fails it below the 100% lines or the 95% branches in `gates.mk`.

- Only `bridge/*.c` is compiled with `-fcoverage-mapping`, so the report holds the bridge and not its
  tests, with no filter to keep. A source no test calls is still linked in, and counts as missed lines.
- `llvm-profdata` and `llvm-cov` are the ones `clang -print-prog-name` names. A raw profile is read
  only by the LLVM that wrote it, and neither tool is on the `PATH` on macOS.
- `scb_version()` repeats the rockspec's version; its test reads the rockspec, so the two can't drift.
- `scb_open` links `vendor/`: Lua 5.4, lua-cjson and lsqlite3 over its SQLite amalgamation, the sources
  of the rocks the rockspec pins. The Makefile builds them once into `vendor/build/libvendor.a`, without
  the bridge's warning flags or coverage. That Lua has no `dlopen`, so a state from `scb_open` can't
  load a rock's `.so`: a C module is there only if `scb_open` put it in `package.preload`.
- A core that must fail to load is a directory under `bridge/tests/cores/`. luacheck reads only `src`
  and `spec`, so one with a syntax error doesn't fail the lint.
- `scb_open` has no test for a state Lua can't allocate, so it doesn't check for one.
