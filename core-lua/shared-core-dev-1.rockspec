package = "shared-core"
version = "dev-1"
source = { url = "git+https://github.com/onato/shared-core-bench.git" }
dependencies = {
    "lua ~> 5.4",
    -- The core's runtime: JSON and SQLite in C (SPEC.md → Per-technology stack).
    "lua-cjson == 2.1.0.10-1",
    "lsqlite3complete == 0.9.7-1",
    -- The dev tools, here too because `luarocks install --only-deps` skips test_dependencies.
    "busted == 2.3.0-1",
    "luacov == 0.17.0-1",
    "luacheck == 1.2.0-1",
    -- The contract runner's: dkjson reads a case's `10` and `10.0` as different numbers, lua-cjson as one.
    "dkjson == 2.11-1",
    "luafilesystem == 1.9.0-1",
}
build = {
    type = "builtin",
    modules = {
        shared_core = "src/shared_core/init.lua",
        ["shared_core.ingest"] = "src/shared_core/ingest.lua",
        ["shared_core.product"] = "src/shared_core/product.lua",
        ["shared_core.remote_paging"] = "src/shared_core/remote_paging.lua",
        ["shared_core.storage"] = "src/shared_core/storage.lua",
    },
}
