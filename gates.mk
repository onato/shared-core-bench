# What "passing" means for make lint and make coverage. The Makefile's targets read these values.

CLIPPY_FLAGS := -D warnings
RUST_COVERAGE_FLAGS := --fail-under-lines 100
SWIFTLINT_FLAGS := --strict
IOS_COVERAGE_FLAGS := --exclusions ios/coverage-exclusions
# luacheck exits non-zero on any warning unless a .luacheckrc quiets it.
LUACHECK_FLAGS := --no-config --std lua54
LUA_COVERAGE_FLAGS := --fail-under-lines 100
