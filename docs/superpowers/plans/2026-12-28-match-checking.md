# Match Checking Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

## Abstract

Task 1 makes a constructor matched only by guarded arms count as missing. Task 2 adds a warning severity to the checker and a usefulness check that warns about unreachable arms. Task 3 carries warnings through `errors.render`, `compiler.compile`, the CLI (`check` summary, `--fail-on-warnings`, stderr for `build` and `run`), the LSP and the playground. Task 4 adds the guide examples, a `warning` fence for the guide's example checker, and the roadmap update. Each task adds its own changelog entries.

## Contents

- [Header](#header)
- [Global Constraints](#global-constraints)
- [Review Focus](#review-focus)
- [Task 1: Guarded arms](#task-1-guarded-arms)
- [Task 2: Unreachable arms](#task-2-unreachable-arms)
- [Task 3: Warnings outside the checker](#task-3-warnings-outside-the-checker)
- [Task 4: Guide and roadmap](#task-4-guide-and-roadmap)

## Header

**Goal:** guarded-only constructors are non-exhaustive, unreachable arms get a warning, and warnings are a diagnostic severity that never blocks a build.

**Architecture:** the checks are in `omelette/typecheck.lua`, next to `Checker:check_exhaustive`. Severity is a field on the diagnostic table that `errors.new` builds; consumers branch on it. No change to the parser or code generation.

**Tech Stack:** Lua 5.1 / LuaJIT and Lua 5.4+; the repository's own spec harness.

**Spec:** `docs/superpowers/specs/2026-12-28-match-checking-design.md`

## Global Constraints

- No change to generated Lua.
- Messages, exactly:
  - `non-exhaustive match on 'O': missing S (only guarded arms)`
  - `non-exhaustive match on 'O': missing S (only guarded arms), N` (missing constructors in declaration order; the suffix follows each constructor that has only guarded arms)
  - `unreachable arm: earlier arms already match S(_)`
  - `no type errors, 1 warning` and `no type errors, 2 warnings`
- Rendered prefix: `warning: ` for a warning, `error: ` otherwise.
- A diagnostic without a `severity` field is an error.
- Each behavior gets a test that fails before the change.
- Tests pass under `luajit spec/run.lua` and `lua spec/run.lua`; `luajit bin/omelette check std/*.egg` prints `no type errors` and no warnings; `luajit site/build.lua` builds.

## Review Focus

1. **A match checked through a declared type:** `let f (o: O): number = match o with …` goes through `check_against`. Each warning and each exhaustiveness error appears once. Pinned in Task 2.
2. **Open records and varying list lengths:** `| { x } -> … | { x, y } -> …` and `| [a] -> … | [a, b] -> …` give no warning; `| [a] -> … | [b] -> …` gives one. Pinned in Task 2.
3. **`build` to stdout with a warning:** stdout is exactly the generated Lua, and the warning is on stderr. Pinned in Task 3.
4. **An undeclared constructor:** `| Foo -> 1 | _ -> 2` gives no warning; `| Foo -> 1 | Foo -> 2` gives one. Pinned in Task 2.
5. **A `nil` arm and nullary constructors:** with `o: O?`, `| nil -> 0 | S(_) -> 1 | N -> 2` gives no warning and no error. Pinned in Task 2.

---

### Task 1: Guarded arms

**Files:**
- Modify: `omelette/typecheck.lua` (`Checker:check_exhaustive` and its comment), `CHANGELOG.md`
- Test: `spec/match_checking_spec.lua` (new)

**Interfaces:**
- Produces: in `check_exhaustive`, `seen[tag]` is set only by an unguarded constructor arm. A tag seen only in guarded arms is recorded as guarded-only, and the message gets the suffix.

- [ ] **Step 1: Write the failing tests** in `spec/match_checking_spec.lua`, with the `messages` / `one` / `clean` helpers of `spec/message_fixes_spec.lua`, and `type O = S(v) | N`:
  - `| S(v) when v > 0 -> 1 | N -> 0` gives `non-exhaustive match on 'O': missing S (only guarded arms)`.
  - `| S(v) when v > 0 -> 1` alone gives `non-exhaustive match on 'O': missing S (only guarded arms), N`.
  - `| S(v) when v > 0 -> 1 | S(_) -> 2 | N -> 0` is clean.
  - `| S(v) when v > 0 -> 1 | _ -> 0` is clean.
  - `| N when true -> 0 | S(_) -> 1` gives `non-exhaustive match on 'O': missing N (only guarded arms)`.
- [ ] **Step 2: Run** `luajit spec/run.lua` — Expected: the new tests fail with the current, clean result.
- [ ] **Step 3: Implement** per the Interfaces block.
- [ ] **Step 4: Run** both suites, the stdlib check, and `luajit bin/omelette check` on every `.egg` under `tests/`, `site/` and `std/` — Expected: 0 failures. Fix any repo code or test that relied on a guarded arm covering its constructor, and note each fix in the ledger.
- [ ] **Step 5: Changelog.** One Unreleased entry, marked as a breaking change: the old and new behavior, the message, and the fix (an unguarded arm such as `| S(_) -> …` or `| _ -> …`).
- [ ] **Step 6: Commit** `feat(typecheck)!: a constructor matched only by guarded arms is non-exhaustive`.

### Task 2: Unreachable arms

**Files:**
- Modify: `omelette/typecheck.lua`, `CHANGELOG.md`
- Test: `spec/match_checking_spec.lua`

**Interfaces:**
- Produces:
  - `Checker:warn(msg, node)`: as `Checker:err`, and sets `severity = "warning"` on the diagnostic.
  - `Checker:check_arms(node)`: warns about each unreachable arm of a `match` node. It's called next to both `check_exhaustive` calls. A set `self.arms_checked` (initialized in the Checker constructor) makes a second call on the same node do nothing.
  - `pattern_text(pat)`: a local function printing a pattern in source form: `_`, a variable's name, `1`, `-1`, `"s"`, `true`, `nil`, `S(_)`, `P(1, _)`, `N` (nullary), `Named { n, m: _ }`, `[a, b]`, `(a, b)` is printed as `[a, b]`, `{ x, y: 1 }`. A record or named field whose pattern is a variable of the same name prints as the bare name.

- [ ] **Step 1: Write the failing tests**, with a `warnings(src)` helper that returns the messages of diagnostics whose `severity` is `"warning"`, and a `located` helper as in `spec/message_fixes_spec.lua`:
  - Each example in the spec's "Unreachable arms" section: the four with one warning on the last arm (`unreachable arm: earlier arms already match N`, `… S(_)`, `… P(1, 2)`, `… _`), and the two with none.
  - `| 1 -> "a" | 1 -> "b" | _ -> "c"` warns on the second arm; `| true -> 1 | false -> 2 | _ -> 3` warns on `_`; `| S(true) -> 1 | S(false) -> 2 | S(_) -> 3 | N -> 0` warns on `S(_)`.
  - A guarded arm after a catch-all: `| _ -> 0 | S(v) when v > 0 -> 1` warns on the guarded arm.
  - A named-field pattern: with `type R = R { a, b }`, `| R { a } -> 1 | R { a, b } -> 2` warns on the second arm.
  - The warning's position is the arm's pattern (`located`, start and end).
  - Review Focus 1, 2, 4 and 5, as written there.
  - An exhaustiveness error and a warning in one match: `| S(_) -> 1 | S(x) -> 2` gives the missing-`N` error and a warning on `S(x)`.
  - Existing error diagnostics have no `severity` field.
- [ ] **Step 2: Run** — Expected: the new tests fail.
- [ ] **Step 3: Implement** `check_arms` as the usefulness check of Maranget's "Warnings for pattern matching": arm i is unreachable when its pattern is not useful against the matrix of the unguarded arms before it. In the specialization step:
  - The heads in a column are the constructor tags, `true` and `false`, and other literals (each value its own head, with no complete set).
  - A column's constructor set is complete when it holds every constructor of the declared sum type that owns the first tag (`self.ctor_owner`, `self.types[owner].ctors`), or both `true` and `false`. An undeclared tag never completes a set.
  - A constructor's arity is its declared field count; a named-field pattern is read in field order, with a missing field read as `_`.
  - List, tuple and record patterns are opaque: a query that is one of them is covered only by an unguarded row that is `_` or a variable at that position, or one that is equal to it up to variable names.
- [ ] **Step 4: Run** both suites, the stdlib check, and `check` over the repo's `.egg` files — Expected: 0 failures, and no warnings in `std/`. Remove any dead arm in repo code that now warns, and note it in the ledger.
- [ ] **Step 5: Changelog.** One entry for unreachable-arm warnings, with an example and its message.
- [ ] **Step 6: Commit** `feat(typecheck): warn about unreachable match arms`.

### Task 3: Warnings outside the checker

**Files:**
- Modify: `omelette/errors.lua` (`render`), `omelette/compiler.lua` (`compile`), `omelette/cli.lua` (`cmd_check`, `cmd_build`, `cmd_run`, `USAGE`), `omelette/lsp/server.lua` (diagnostic severity), `site/src/play.js` (`CHECK`), `README.md`, `CHANGELOG.md`
- Test: `spec/errors_spec.lua`, `spec/compiler_spec.lua`, `spec/cli_spec.lua`, `spec/lsp_server_spec.lua`

**Interfaces:**
- Consumes: diagnostics with `severity = "warning"` from Task 2.
- Produces:
  - `compiler.compile(source, opts)` returns `lua, nil, warnings` on success, where `warnings` is a list (empty when there are none, or when `opts.check` is off). On an error it returns `nil, err`, as today, and stops at the first error, skipping warnings.
  - `cmd_check` prints diagnostics sorted by line, then column (stable), then the summary line when there are no errors.

- [ ] **Step 1: Write the failing tests**, using the file `W` = `type O = S(v) | N` plus a function whose match has an unreachable `| _ -> 2` after `S(_)` and `N`:
  - `errors.render` of a warning starts with `warning: `; of a diagnostic without `severity`, with `error: `.
  - `compiler.compile(W, { check = true })` returns Lua, `nil` and one warning.
  - `omelette check` on `W`: output is the rendered warning then `no type errors, 1 warning`, exit 0. With two such arms: `no type errors, 2 warnings`. With `--fail-on-warnings`: same output, exit 1. On a clean file with `--fail-on-warnings`: `no type errors`, exit 0. On a file with an error and a warning: both printed in source order, no summary, exit 1.
  - `omelette build W` without `--out`: stdout is the generated Lua only, stderr holds the rendered warning, exit 0 (Review Focus 3). `omelette run` on a `W` that prints: the program's output on stdout, the warning on stderr.
  - The LSP publishes the warning with `severity = 2` and an error with `severity = 1`.
  - CLI tests call `cli.main` in process, as `spec/cli_spec.lua` does, with its `capture` helper extended to capture `io.stderr` writes separately. A test that spawns a process uses `arg[-1]`, as `spec/lsp_e2e_spec.lua` does, not a hardcoded `luajit`.
- [ ] **Step 2: Run** — Expected: the new tests fail.
- [ ] **Step 3: Implement** per the Interfaces block. `build` and `run` write each rendered warning to `io.stderr`. `--fail-on-warnings` is read only by `cmd_check`, and is added to `USAGE` and to the `omelette check` line of `README.md`. In `play.js`, the `CHECK` snippet prefixes a warning's message with `warning: `.
- [ ] **Step 4: Run** both suites, the stdlib check, and `luajit site/build.lua` — Expected: 0 failures, builds.
- [ ] **Step 5: Changelog.** Entries for the warning severity (render prefix, LSP severity 2, `build` and `run` print to stderr and continue, the `check` summary and exit 0) and for `--fail-on-warnings`.
- [ ] **Step 6: Commit** `feat(cli): warnings don't fail check or build; check --fail-on-warnings`.

### Task 4: Guide and roadmap

**Files:**
- Modify: `spec/support/doctest.lua`, `docs/guide.md`, `docs/ROADMAP.md`
- Test: `spec/doctest_spec.lua`, `spec/doc_guide_spec.lua`

**Interfaces:**
- Produces: a `warning` fence after an `egg` block. Its block passes when `compiler.check` returns a diagnostic with `severity = "warning"` whose message contains the fence's text. An `error` fence keeps matching any diagnostic, as today.

- [ ] **Step 1: Write the failing tests** in `spec/doctest_spec.lua`: an `egg` block followed by a `warning` fence passes when the code has a matching warning, and fails when the code is clean or has only a matching error.
- [ ] **Step 2: Run** — Expected: the new tests fail.
- [ ] **Step 3: Implement** the `warning` mode in `spec/support/doctest.lua`.
- [ ] **Step 4: Guide.** In `docs/guide.md`, after the `non-exhaustive match on 'Shape': missing Origin` example, add two examples, each with a sentence before it: a guarded-only `Circle` arm with an `error` fence `non-exhaustive match on 'Shape': missing Circle (only guarded arms)`, and an arm after a catch-all with a `warning` fence holding its `unreachable arm: …` message. Say in one sentence that a warning doesn't stop `build` or `run`, and that `omelette check --fail-on-warnings` fails on one.
- [ ] **Step 5: Roadmap.** In `docs/ROADMAP.md`, remove "Sum-type checker depth" from Soon; add "Nested exhaustiveness" to Later, giving its contents only: exhaustiveness over nested patterns with messages such as `missing S(S(_))`, using Task 2's usefulness check; update the Last updated line.
- [ ] **Step 6: Run** both suites, the guide check and `luajit site/build.lua` — Expected: 0 failures, builds.
- [ ] **Step 7: Commit** `docs: guarded-arm and unreachable-arm examples; roadmap`.
