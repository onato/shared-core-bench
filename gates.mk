# What "passing" means for make lint and make coverage. The Makefile's targets read these values.

CLIPPY_FLAGS := -D warnings
RUST_COVERAGE_FLAGS := --fail-under-lines 100
SWIFTLINT_FLAGS := --strict
IOS_COVERAGE_FLAGS := --exclusions ios/coverage-exclusions
# luacheck exits non-zero on any warning unless a .luacheckrc quiets it. 1.2.0 can't be told to skip an inline
# `-- luacheck:` option, so one of those in a Lua file is for the review to catch.
LUACHECK_FLAGS := --no-config --std lua54
LUACHECK_SPEC_FLAGS := --no-config --std lua54+busted
LUA_COVERAGE_FLAGS := --fail-under-lines 100
LUA_BRIDGE_COVERAGE_FLAGS := --fail-under-lines 100 --fail-under-branches 95
LUA_JNI_COVERAGE_FLAGS := --fail-under-lines 100 --fail-under-branches 95
LUA_BRIDGE_WARNING_FLAGS := -Wall -Wextra -Werror
