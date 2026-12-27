# Checker Fixes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

## Abstract

Task 1 changes `join`: function types with the same number of parameters join one position at a time (#64), and list joins no longer depend on branch order (#68). Task 2 reports nullable collections in record update, destructuring `let` and generators (#66), and field access on a list (#69). Task 3 rejects a type named like a built-in (#70) and a type declared twice (#71). Task 4 checks each element of a list literal against an expected list type (#77). Task 5 lets `list.contains` and `list.index_of` take `nil` (#81) and updates the roadmap. Each task adds its own changelog entries.

## Contents

- [Header](#header)
- [Global Constraints](#global-constraints)
- [Review Focus](#review-focus)
- [Task 1: join](#task-1-join)
- [Task 2: Nullable collections and list fields](#task-2-nullable-collections-and-list-fields)
- [Task 3: Type declarations](#task-3-type-declarations)
- [Task 4: List literals against an expected type](#task-4-list-literals-against-an-expected-type)
- [Task 5: Stdlib and roadmap](#task-5-stdlib-and-roadmap)

## Header

**Goal:** fix deferred issues #64, #66, #68, #69, #70, #71, #77 and #81 in the checker and stdlib.

**Architecture:** every change is in `omelette/typecheck.lua`, except #81, which is in `std/list.egg`. No change to the parser or code generation.

**Tech Stack:** Lua 5.1 / LuaJIT and Lua 5.4+; the repository's own spec harness.

**Spec:** `docs/superpowers/specs/2026-12-27-checker-fixes-design.md`

## Global Constraints

- Type errors only; no change to generated Lua.
- Messages, exactly:
  - `record update expects { x: number }, got { x: number }?`
  - `pattern expects { x: number }, got { x: number }?`
  - `pattern expects [number], got [number]?`
  - `generator expects [number], got [number]?`
  - `[number] has no field 'y'`
  - `'number' is a built-in type`
  - `type 'A' declared twice`
  - `element 2 is Option(string), declared Option(number)`
  - `element 1 is string, declared number`
  - `argument 2 expects number?, got string`
  - `call expects 1 argument(s), got 2`
- Types print as: `(any) -> any`, `[number]`, `[[number]]`, `{ a: [number] }`.
- Each fix gets a test that fails before the change.
- Tests pass under `luajit spec/run.lua` and `lua spec/run.lua`; `luajit bin/omelette check std/*.egg` prints `no type errors`; `luajit site/build.lua` builds.

## Review Focus

1. **A nullable collection after a nil check:** with `p: { x: number }?`, `if p == nil then {} else { p with x = 2 }` is clean. Narrowing still applies to the new checks. Pinned in Task 2.
2. **An empty list literal against an annotation:** `let n: [number] = []` is clean, and so is a list literal checked against `[any]`. Pinned in Task 4.
3. **Function types with more than one parameter:** `(number, string) -> number` joined with `(string, string) -> number` is `(any, string) -> number`. Pinned in Task 1.
4. **Field access on an `any` value:** `let f u = u.y` stays clean; only a known list type errors. Pinned in Task 2.
5. **A lowercase type name that isn't built-in:** `type shape = S { r: number }` stays clean. Pinned in Task 3.

---

### Task 1: join

**Files:**
- Modify: `omelette/typecheck.lua` (`join`), `CHANGELOG.md`
- Test: `spec/checker_fixes_spec.lua` (new)

**Interfaces:**
- Produces: `join(a, b)` with two rules added. Two `fun` types of equal parameter count join to a `fun` whose parameters and result are the `join` of each pair. Two `list` types join to a list whose element is the other side's when one element is `any`, and otherwise the `join` of the elements. The list case runs before the `same` shortcut.

- [ ] **Step 1: Write the failing tests** in `spec/checker_fixes_spec.lua`, with the `messages` / `one` / `clean` / `type_of` helpers of `spec/constructor_values_spec.lua`:
  - #64, with `let inc (x: number): number = x` and `let up (s: string): string = s`:
    - `match c with | true -> inc | false -> up` is `(any) -> any`;
    - `r("s")` through it is clean;
    - `r(1, 2)` gives `call expects 1 argument(s), got 2`.
  - Review Focus 3, as written there.
  - #68: `if c then [] else [1]` and `if c then [1] else []` are both `[number]`; `[[]]` joined with `[[1]]` is `[[number]]`; `{ a = [] }` joined with `{ a = [1] }` is `{ a: [number] }`.
- [ ] **Step 2: Run** `luajit spec/run.lua` — Expected: the new tests fail.
- [ ] **Step 3: Implement** per the Interfaces block.
- [ ] **Step 4: Run** both suites and the stdlib check — Expected: 0 failures, `no type errors`.
- [ ] **Step 5: Changelog.** One Unreleased entry each for #64 and #68, giving the old and new behavior.
- [ ] **Step 6: Commit** `fix(typecheck): join function types by position; list joins don't depend on order`.

### Task 2: Nullable collections and list fields

**Files:**
- Modify: `omelette/typecheck.lua` (the `record_update` and comprehension cases of `synth`, destructuring `let`, the `field` case), `CHANGELOG.md`
- Test: `spec/checker_fixes_spec.lua`

- [ ] **Step 1: Write the failing tests**, with `let p: { x: number }? = nil` and `let xs: [number]? = nil`:
  - #66:
    - `{ p with x = 2 }` gives `record update expects { x: number }, got { x: number }?`;
    - `let { x } = p` gives `pattern expects { x: number }, got { x: number }?`;
    - `let [a] = xs` gives `pattern expects [number], got [number]?`;
    - `[ y | y <- xs ]` gives `generator expects [number], got [number]?`.
  - Review Focus 1, as written there.
  - #69: with `let ys: [number] = [1]`, `ys.y` gives `[number] has no field 'y'` and is `any`.
  - Review Focus 4, as written there.
- [ ] **Step 2: Run** — Expected: the new tests fail.
- [ ] **Step 3: Implement.** Each nullable check reports once and gives `any`, like the existing field-access check. A `match` subject is not changed.
- [ ] **Step 4: Run** both suites, the stdlib check, and `luajit bin/omelette check` on every `.egg` under `tests/`, `site/` and `std/` — Expected: 0 failures. Fix any repo code that now fails, and note each fix in the ledger.
- [ ] **Step 5: Changelog.** One entry each for #66 and #69.
- [ ] **Step 6: Commit** `fix(typecheck): nullable collections in update, destructuring and generators; fields on lists`.

### Task 3: Type declarations

**Files:**
- Modify: `omelette/typecheck.lua` (the `type_decl` passes), `CHANGELOG.md`
- Test: `spec/checker_fixes_spec.lua`

**Interfaces:**
- Produces: the first `type` declaration of a name wins. A later one is reported and skipped by both passes, so its constructors aren't registered.

- [ ] **Step 1: Write the failing tests:**
  - #70: `type number = N { v: number }` gives `'number' is a built-in type`, at the name (check `line`/`col`). The same holds for `string`, `boolean` and `any`.
  - Review Focus 5, as written there.
  - #71: `type A = X { n: number }` then `type A = Y { m: string }` gives exactly `type 'A' declared twice`, at the second name. Two identical declarations `type A = X { n: number }` also give only that one error.
- [ ] **Step 2: Run** — Expected: the new tests fail.
- [ ] **Step 3: Implement** per the Interfaces block.
- [ ] **Step 4: Run** both suites and the stdlib check — Expected: 0 failures.
- [ ] **Step 5: Changelog.** One entry each for #70 and #71.
- [ ] **Step 6: Commit** `fix(typecheck): reject built-in type names and duplicate type declarations`.

### Task 4: List literals against an expected type

**Files:**
- Modify: `omelette/typecheck.lua` (`check_against`), `CHANGELOG.md`
- Test: `spec/checker_fixes_spec.lua`

**Interfaces:**
- Produces: `check_against` on a list literal with an expected `list` type checks each element against the element type, with the branch label `element <i>`. The literal's type is the expected type, so no second error is reported for the whole literal.

- [ ] **Step 1: Write the failing tests:**
  - with `type Option('a) = Some(value: 'a) | None`: `let n: [Option(number)] = [Some(1), Some("x")]` gives exactly `element 2 is Option(string), declared Option(number)`;
  - `let n: [[number]] = [[1], ["x"]]` gives exactly `element 1 is string, declared number`;
  - as an argument, with `let f (xs: [number]) = 0`, `f([1, "x"])` gives one error that begins `element 2 is string, argument 1 expects`;
  - Review Focus 2, as written there.
- [ ] **Step 2: Run** — Expected: the new tests fail.
- [ ] **Step 3: Implement** per the Interfaces block.
- [ ] **Step 4: Run** both suites, the stdlib check, and the `.egg` check of Task 2 — Expected: 0 failures.
- [ ] **Step 5: Changelog.** One entry for #77.
- [ ] **Step 6: Commit** `fix(typecheck): check list literal elements against an expected list type`.

### Task 5: Stdlib and roadmap

**Files:**
- Modify: `std/list.egg` (`contains`, `index_of`), `CHANGELOG.md`, `docs/ROADMAP.md`
- Test: `spec/checker_fixes_spec.lua`

- [ ] **Step 1: Write the failing tests**, through `require("std.list")`:
  - `list.contains([1], nil)` and `list.index_of([1], nil)` are clean;
  - `list.contains([1, 2], "x")` gives `argument 2 expects number?, got string`.
- [ ] **Step 2: Run** — Expected: the clean tests fail.
- [ ] **Step 3: Implement.** Change the value parameter of both functions from `'a` to `'a?`.
- [ ] **Step 4: Changelog.** One entry for #81.
- [ ] **Step 5: Roadmap.**
  - Last updated: `2026-12-27 — checker fixes`.
  - Move "Pattern-matching extras" from Soon to Later.
  - Remove "and or/as-patterns" from the tree-sitter entry's last line.
- [ ] **Step 6: Run** both suites, the stdlib check and `luajit site/build.lua` — Expected: 0 failures; the site builds.
- [ ] **Step 7: Commit** `fix(std): list.contains and list.index_of take nil; roadmap`.
