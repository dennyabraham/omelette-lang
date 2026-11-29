# Nullable Types Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

## Abstract

Task 1 adds the `?` syntax, a nullable type, and a directed `fits` rule that replaces
`consistent` at every check. Task 2 infers `T?` when `if` branches and `match` arms
combine `T` and `nil`, and types `x or d`. Task 3 narrows a name inside `== nil` /
`~= nil` branches and after a `nil` arm, and gives a top-level variable pattern the
subject's type. Task 4 updates the guide, changelog and roadmap.

## Contents

- [Header](#header)
- [Global Constraints](#global-constraints)
- [Review Focus](#review-focus)
- [Task 1: Syntax, the nullable type and fits](#task-1-syntax-the-nullable-type-and-fits)
- [Task 2: Inferred T? and or](#task-2-inferred-t-and-or)
- [Task 3: Narrowing](#task-3-narrowing)
- [Task 4: Guide, changelog and roadmap](#task-4-guide-changelog-and-roadmap)

## Header

**Goal:** add `T?`, a type for a value that is a `T` or `nil`, which can't be used as a
`T` until it is checked for `nil`.

**Architecture:** the type rep gains `{ kind = "nullable", base = T }`. A directed
`fits(actual, expected)` replaces the symmetric `consistent` at each check site. A new
`join(a, b)` combines branch types. Narrowing is a child scope that sets the name's
type without a declaration, so `binding_of` still finds the original one.

**Tech Stack:** Lua 5.1 / LuaJIT and Lua 5.4+; the repository's own spec harness.

**Spec:** `docs/superpowers/specs/2026-11-28-nullable-types-design.md`

## Global Constraints

- Nothing changes in generated Lua.
- `T?` prints as `number?`, `string?`, `boolean?`. `any?` is `any`; `nil?` is `nil`.
- No new error messages; the existing ones print `T?` as written.
- No nullable function types: a function type joined with `nil` gives `any`.
- Inside a function type, parameter and return types must match exactly, apart from
  `any`.
- Only a plain name narrows. A guarded `nil` arm doesn't narrow.
- Tests pass under `luajit spec/run.lua` and `lua spec/run.lua`; `std/*.egg` and the
  guide's examples check clean.

## Review Focus

1. **Semantic tokens and hover over `number?`** in an annotation: no crash, the type
   name is still classified as a type, and the `?` doesn't shift other tokens. Pinned in
   Task 1.
2. **A recursive function with a nullable return**, e.g.
   `let go (i: number): number? = if i > 3 then nil else go(i + 1)`: no error. Pinned in
   Task 2.
3. **A narrowed name used inside a lambda or a nested `if` in the branch**: still
   narrowed. Pinned in Task 3.
4. **A name shadowed inside a narrowed branch**, e.g. `else (let x = "s"\n x .. "!")`:
   the inner `let` wins, and nothing leaks out of the branch. Pinned in Task 3.
5. **A variable pattern on a non-nullable subject** now binds the subject's type, so
   `match v with | n -> n .. "x"` with `v: number` is an error; on an unannotated subject
   it stays `any`. Pinned in Task 3, and noted in the changelog.

---

### Task 1: Syntax, the nullable type and fits

**Files:**
- Modify: `omelette/lexer.lua` (`PUNCT` gains `?`), `omelette/parser.lua`
  (`parse_type`), `omelette/typecheck.lua` (`to_type`, `format_type`, new `fits`,
  every `consistent` call site)
- Test: `spec/nullable_spec.lua` (new), `spec/lsp_server_spec.lua`

**Interfaces:**
- Produces:
  - Parser: a `type_name` node has `nullable = true` when followed by `?`. Its range
    covers the `?`. A second `?` is a syntax error.
  - `nullable(t) -> type`: `t` for `any`, `nil` or an existing nullable; `ANY` for a
    function type; otherwise `{ kind = "nullable", base = t }`.
  - `fits(actual, expected) -> boolean`, following the spec's "What fits where". Inside
    a function type it compares with an exact-match rule (`any` still matches anything).
  - `format_type` prints a nullable as `format_type(base) .. "?"`.

- [ ] **Step 1: Write the failing tests** in `spec/nullable_spec.lua`, with the
  `diags` / `messages` / `one_error` / `clean` helpers of `spec/branch_check_spec.lua`:
  - Syntax: `let x: number? = nil`, `let f (x: number?): string? = nil`, and
    `let g (h: (number?) -> string?) = h` parse and check clean. `let x: number?? = nil`
    and `let y = 1 ? 2` fail to parse.
  - Fits: `let x: number? = 1` and `= nil` are clean;
    `let a: number? = nil\nlet b: number = a` gives `'b' is declared number but assigned number?`;
    `let f (x: number?): number = x` gives `function 'f' returns number?, declared number`;
    `let g (n: number): number = n\nlet r (x: number?) = g(x)` gives
    `argument 1 expects number, got number?`;
    `let f (x: number?) = x + 1` gives `arithmetic '+' expects number, got number?`;
    `-x` and `x .. "s"` (with `string?`) give the unary and `..` messages.
  - `any`: `let u v = v\nlet x: number? = u(1)` is clean, and so is
    `let f (x: number?) = print(x)`.
  - Function types: `let k (f: (number?) -> number) = f\nlet j (g: (number) -> number) = k(g)`
    gives `argument 1 expects (number?) -> number, got (number) -> number`.
  - `let x: any? = "s"` and `let y: nil? = nil` are clean; `let z: nil? = 1` gives
    `'z' is declared nil but assigned number`.

- [ ] **Step 2: Run** `luajit spec/run.lua`. Expected: the parse tests fail on the
  unknown `?` character, and the fits tests fail with no diagnostics.

- [ ] **Step 3: Implement** the lexer, parser and checker changes above. Replace each
  `consistent(a, b)` with `fits(actual, expected)` in the order the call site means
  (actual first). The `if` join at `synth_node`'s `if` case keeps its current behavior
  until Task 2.

- [ ] **Step 4: Add the editor tests** (Review Focus 1) to `spec/lsp_server_spec.lua`:
  in `let a: number? = nil\nlet b = a`, semantic tokens classify `number` as a type and
  `b`, `a` as before, and hover on the second-line `a` shows `a : number?`.

- [ ] **Step 5: Run** `luajit spec/run.lua` and `lua spec/run.lua`. Expected: all pass.

- [ ] **Step 6: Commit** `feat(typecheck): nullable types T? and a directed fits rule`.

### Task 2: Inferred T? and or

**Files:**
- Modify: `omelette/typecheck.lua` (new `join`; `synth_node`'s `if`, `match` and
  `binop` `or` cases)
- Test: `spec/nullable_spec.lua`

**Interfaces:**
- Consumes: `nullable`, `fits` from Task 1.
- Produces: `join(a, b) -> type`, following the spec's "Inferred types". A `match`
  folds its arms' types with `join`.

- [ ] **Step 1: Write the failing tests:**
  - `let c = true\nlet x = if c then 1 else nil\nlet y = x + 1` gives
    `arithmetic '+' expects number, got number?`.
  - `let y = (match 1 with | 1 -> 1 | _ -> nil) + 1` gives
    `arithmetic '+' expects number, got number?`.
  - `if c then nil else u(1)` (with unannotated `u`) gives `any`: `+ 1` is clean.
    `if c then fn x -> x else nil` gives `any`.
  - `if c then 1 else "a"` stays `any` (clean with `+ 1`).
  - `or`: `let f (x: number?): number = x or 0` is clean;
    `let f (x: number?): number = x or nil` gives
    `function 'f' returns number?, declared number`; `let f (x) = (x or 0) .. "s"` is
    clean.
  - Review Focus 2: `let go (i: number): number? = if i > 3 then nil else go(i + 1)` is
    clean.

- [ ] **Step 2: Run** `luajit spec/run.lua`. Expected: the inference and `or` tests fail;
  the `any` and Review Focus 2 tests pass.

- [ ] **Step 3: Implement** `join`, use it in the `if` and `match` cases, and type `or`
  as the spec's "`or`" section says.

- [ ] **Step 4: Run** `luajit spec/run.lua`, `lua spec/run.lua`, and
  `luajit bin/omelette check` on each `std/*.egg`. Expected: all pass; the stdlib checks
  clean.

- [ ] **Step 5: Commit** `feat(typecheck): infer T? from branches, and type x or d`.

### Task 3: Narrowing

**Files:**
- Modify: `omelette/typecheck.lua` (`synth_node`'s `if` and `match` cases,
  `check_against`'s `if` and `match` cases, `enter_case`, `declare_pattern`)
- Test: `spec/nullable_spec.lua`, `spec/lsp_server_spec.lua`

**Interfaces:**
- Consumes: `join`, `fits`, `nullable` from Tasks 1 and 2.
- Produces:
  - `Checker:nil_test(cond, env) -> name, base, is_eq` (or nil): recognizes
    `x == nil`, `nil == x`, `x ~= nil`, `nil ~= x` where `x` is an `ident` whose type is
    nullable.
  - `narrowed(env, name, t) -> env`: a child scope with `vars[name] = t` and no decl.
  - `declare_pattern(pat, env, ty)`: a top-level `var` pattern is declared with `ty`
    (default `ANY`); nested pattern variables stay `any`.
  - `enter_case(c, node, env, subject_t)` passes `subject_t` to `declare_pattern`. Both
    `match` cases track the subject type: it starts as the subject's synthesized type
    and becomes its base after an unguarded arm whose pattern is `lit` with
    `lit_kind == "nil"`; from then on, a subject that is an `ident` is also narrowed in
    each arm's scope.

- [ ] **Step 1: Write the failing tests** (with `let f (x: number?) = …` unless noted):
  - `if x == nil then 0 else x + 1` and `if nil == x then 0 else x + 1` are clean;
    `if x == nil then x + 1 else 0` gives `arithmetic '+' expects number, got nil`.
  - `if x ~= nil then x + 1 else 0` and `nil ~= x` are clean;
    `if x ~= nil then 0 else x + 1` errors.
  - `match x with | nil -> 0 | n -> n + 1` and `| nil -> 0 | _ -> x + 1` are clean;
    `match x with | n -> n + 1` errors; `| nil when true -> 0 | n -> n + 1` errors.
  - In a checked branch: `let f (x: number?): number = if x == nil then 0 else x` is
    clean.
  - Not narrowing: `if x then x + 1 else 0`, `if not (x == nil) then 0 else x + 1`, and
    with `r` a record, `if r.x == nil then 0 else r.x + 1` (clean, since fields are
    `any`). The first two error.
  - Review Focus 3: `if x == nil then 0 else (fn y -> x + y)(1)` and
    `if x == nil then 0 else (if true then x + 1 else 2)` are clean.
  - Review Focus 4: `if x == nil then "a" else (let x = "s"\n x .. "!")` is clean, and
    `let g (x: number?) = (if x == nil then 0 else x) + x` errors on the last `x`.
  - Review Focus 5: `let m (v: number) = match v with | n -> n .. "x"` gives
    `'..' expects string, got number`; `let m v = match v with | n -> n .. "x"` is clean.
  - A non-nullable `x` compared with `nil` narrows nothing and gives no error.

- [ ] **Step 2: Run** `luajit spec/run.lua`. Expected: the narrowing and Review Focus 5
  tests fail; the "not narrowing" and non-nullable tests pass.

- [ ] **Step 3: Implement** `nil_test`, `narrowed`, the `declare_pattern` and
  `enter_case` changes, and use them in both `if` and both `match` cases.

- [ ] **Step 4: Add the hover test** to `spec/lsp_server_spec.lua`: in
  `let f (x: number?) = if x == nil then 0 else x`, hover on the last `x` shows
  `x : number`, and go to definition finds the parameter.

- [ ] **Step 5: Run** `luajit spec/run.lua` and `lua spec/run.lua`, and check each
  `std/*.egg`. Expected: all pass.

- [ ] **Step 6: Commit** `feat(typecheck): narrow T? in nil checks and after a nil arm`.

### Task 4: Guide, changelog and roadmap

**Files:**
- Modify: `docs/guide.md`, `CHANGELOG.md`, `docs/ROADMAP.md`

- [ ] **Step 1: Guide.** In "Optional typing and exhaustiveness", after the branch
  example, add one sentence on `T?`, then an `egg` example with output:
  `let next (x: number?): number = if x == nil then 0 else x + 1` and
  `print(next(nil))` / `print(next(2))` printing `0` and `3`; then an `error` example
  `let bump (x: number?) = x + 1` with `arithmetic '+' expects number, got number?`.

- [ ] **Step 2: Changelog.** Under `[Unreleased]`: nullable types `T?`, the nil checks
  that narrow, and `x or d`. Then: unannotated code such as
  `let x = if c then 1 else nil` followed by `x + 1` used to pass and is now an error;
  and a variable pattern in a `match` on an annotated value now has that value's type.

- [ ] **Step 3: Roadmap.** Remove the "Nullable types" bullet from cycle 2 and extend
  the Shipped "Types" line with it. Change the "Collection types" bullet to say typing
  `std.list` uses `T?` for `min`, `max`, `find` and `index_of`. Update "Last updated".

- [ ] **Step 4: Run** `luajit spec/run.lua` and `lua spec/run.lua`. Expected: all pass,
  including the guide's examples.

- [ ] **Step 5: Commit** `docs: nullable types in the guide, changelog and roadmap`.
