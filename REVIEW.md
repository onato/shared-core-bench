# Review rules

What the Claude review checks here beyond `CODING_STANDARDS.md`, `CLAUDE.md` and `SPEC.md`.
Report every finding below in the Standards pass, with the `[Standards]` label.

## Evidence

The PR body's Evidence section must show, before the code, the issue's new contract cases
failing together in one run (the outer loop), and each new test failing for the expected reason
before its own code (the inner loop). It must then show them all passing, with the coverage
result. A contract case that went green partway through the inner loop is expected.

- A red run made by breaking code on purpose, or a test that passed on its first run and was
  kept, is a **hard** finding.
- A red run that came from hitting a stub (`TODO()`, `todo!()`, `fatalError("TODO")`) of the code
  under test is a **hard** finding too. For code that didn't exist, the red run is the compile error
  (`CLAUDE.md` → TDD). The contract cases' one run together is the outer loop and isn't held to this.
- Missing or unconvincing evidence is a **hard** finding.
- A listed test that was dropped stays unticked and struck through in the issue, with the reason on
  its line (`- [ ] ~~A failed commit …~~ dropped: passed on its first run, pinned by <spec>`), so a
  tick always means a test that exists.
- A test added after its code, such as one the review asks for, shows its red by running against the
  code from before the feature (`main`'s source, or the commit before). That is not breaking code on
  purpose. When no such state can fail it, the body names what the test now tells apart instead, and
  keeping it is not a finding. A test listed in the issue is still written before its code.
- A change with no new behaviour (docs, config, `Structural:`) needs no red run but must say why.

Start each such finding's top-level entry with `Evidence:`, so it reads apart from the other
Standards findings.

## Coverage exclusions

A new `coverage-exclusions` entry must fit a category `CODING_STANDARDS.md` → Coverage allows,
and be named in the PR body. Otherwise it is a **hard** finding.

## Gates

What passing lint and coverage means lives in the gate files, which the owner approves:
`gates.mk` and `android/build-logic/src/main/kotlin/coverage-gate.gradle.kts`. The `Makefile`
and the build files only wire them in. A lint flag, a coverage threshold or a coverage filter
set or loosened anywhere else, such as a `--fail-under` or `-A` in a `Makefile` recipe or a
`kover { verify { … } }` block in a module's build file, is a **hard** finding.

## Vendored files

The vendored folders `.github/pr-size-exclude` matches (the agent skills under `.claude/skills/`,
and each library's folder under a folder named `vendor`, such as `core-lua/vendor/dkjson/`) are
copied unchanged from upstream. Don't review their content. Check only that each such folder has
the upstream `LICENSE` and a `SOURCE.md` naming the repo and the tag or commit it came from, and
that `THIRD_PARTY_NOTICES.md` names its authors. A missing one is a **hard** finding.
