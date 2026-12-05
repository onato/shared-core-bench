# What "passing" means for make lint and make coverage. The Makefile's targets read these values.

CLIPPY_FLAGS := -D warnings
RUST_COVERAGE_FLAGS := --fail-under-lines 100
SWIFTLINT_FLAGS := --strict
IOS_COVERAGE_FLAGS := --exclusions ios/coverage-exclusions
