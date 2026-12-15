---
name: pr
description: "Use when writing a PR body for this repo."
---

PRs are squash-merged with the PR title and body as the commit on `main`, so both are written to
be read in `git log`: an imperative title under 72 characters. `policy / pr-shape` fails any title
that doesn't start with one of these:

- a conventional-commit type and a colon: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`,
  `test`, `build`, `ci`, `chore` or `revert`, optionally with a scope (`feat(ios): …`)
- `Structural: `, when the PR only rearranges code

Write the body with this template. Skip preambles and keep prose brief.

```markdown
Closes #<issue>

## Summary

<diagram, diff-sketch, or tree>

## Evidence

- **Before:** <the contract cases failing together in one run, then each new test failing before its own code — test names and the failure line>
  **After:** <the same tests passing; `make coverage` result per module>

## Merge Danger

**Door:** <one-way or two-way>

<optional: description>

**Blast Radius:** <one word>

<optional: what could break>

**Owned paths:** <each path in `.github/CODEOWNERS` the PR touches, and why it must change — or "none">

## Size

<changed lines counted by the size check> / 400
<coverage-exclusions entries added, with reasons — or "none">

**Lines of `main` removed or rewritten:** <each one, or each block, with the behaviour that needed it — or "none">
```

## Summary

Pick the smallest view that makes the key point clear:

- **Pseudocode** for logic or an algorithm.
- **Call tree** for runtime control flow (`ingest → decode → upsert`).
- **Component tree** for UI structure, including state and module boundaries that matter.
- **Shallow file tree** for file responsibility or a broad refactor.
- **Mermaid sequence diagram** for interaction across the native ↔ core boundary.
- **`diff`-shaped sketch** when the point is what changes and the surrounding shape already exists —
  match the diff to the topic (component tree, file tree, call tree, control flow).
- **The whole block** when most of it is new or the reader needs the exact target shape.

Place each visual next to the short text it supports. Keep only the calls, files, states and
boundaries needed to make the point; usually one or two visuals, rarely more.

## Evidence

Concrete proof the change works, before and after. For this repo the before is two kinds of red
run (see `CLAUDE.md` → TDD): the issue's contract cases failing together before any production
code, and each test from the issue's list failing for the expected reason before its own code. The
after is all of them green plus the coverage gate. Screenshots for visible UI changes when a device is available.

Every line is a run that has already happened, with its output pasted: no placeholder, no
"pending", no "next" and no prose standing in for a run. A run that can't happen yet (no device,
a blocker not merged) means the PR isn't ready: don't open it; stop with NEEDS_HUMAN and name the
missing run. After merging `main` into the branch, re-read Evidence and Size against the branch
as it now is before editing the body, and drop any claim the merge made untrue.

## Merge Danger

A two-way door is cheap to roll back; a one-way door isn't (schema changes that ship, deleted
data, public contract changes other cores must follow). The blast radius is the scope of impact:
one core, every core (contract), one app, CI.

The Claude review starts when the PR opens and checks that a PR touching owned paths names them and
says why. Fill **Owned paths** in the body you open the PR with, not in a later edit.

## Size

Before opening the PR, commit, run `git diff origin/main...HEAD` and read every `-` line. Name each
in the body with the behaviour that needed it to change. Spec and test files count, and so does a
one-line Extract Variable.

In a behavioural PR, a line whose only reason is tidiness (an extraction, a rename, a move, sharing
it with the new code) goes back as it is on `main`, with the new code inline; or the change goes
first in its own `Structural:` PR (`CLAUDE.md` → TDD and Tidy First). In a `Structural:` PR, name
the refactoring step instead of a behaviour.
