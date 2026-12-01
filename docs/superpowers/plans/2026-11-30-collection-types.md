# Collection Types Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

## Abstract

Task 1 adds the `[T]` and `{ x: T }` annotation syntax, the list and record type reps, and
their rules in `same`, `fits`, `join` and `format_type`. Task 2 gives types to list and
record literals, tuples, ranges, comprehensions, `xs[i]`, `r.x` and record update, with
the new errors. Task 3 makes patterns bind element and field types, in `match` and in
destructuring `let`. Task 4 updates the guide, changelog and roadmap.

## Contents

- [Header](#header)
- [Global Constraints](#global-constraints)
- [Review Focus](#review-focus)
- [Task 1: Syntax and the list and record types](#task-1-syntax-and-the-list-and-record-types)
- [Task 2: Types of expressions](#task-2-types-of-expressions)
- [Task 3: Patterns](#task-3-patterns)
- [Task 4: Guide, changelog and roadmap](#task-4-guide-changelog-and-roadmap)

## Header

**Goal:** give lists and records types, `[T]` and `{ x: T }`, so the checker sees inside
them.

**Architecture:** the type rep gains `{ kind = "list", elem = T }` and
`{ kind = "record", fields = { name = T }, order = { names } }`. `fits` is covariant in
list elements and record fields, with extra record fields allowed. `synth_node` types
the collection expressions; `declare_pattern` walks the pattern with the matched type.

**Tech Stack:** Lua 5.1 / LuaJIT and Lua 5.4+; the repository's own spec harness.

**Spec:** `docs/superpowers/specs/2026-11-30-collection-types-design.md`

## Global Constraints

- Nothing changes in generated Lua.
- Types print as written: `[number]`, `[number]?`, `{ x: number, y: string }`, fields in
  declared or written order.
- `xs[i]` on a `[T]` is `T`, not `T?`.
- Field order never matters for `same`, `fits` or `join`.
- Field access and indexing on `number`, a function type or a sum-type value stay `any`
  with no error. Dict comprehensions and key/value generators stay `any`.
- New messages, exactly: `{ x: number } has no field 'z'`,
  `index expects number, got string`, `range expects number, got string`,
  `field access expects { x: number }, got { x: number }?`,
  `index expects [number], got [number]?`.
- Tests pass under `luajit spec/run.lua` and `lua spec/run.lua`; `std/*.egg` and the
  guide's examples check clean.

## Review Focus

1. **Semantic tokens over `{ x: number }` and `[Shape]` in an annotation:** no crash;
   `x` is a property, `number` and `Shape` are types, and the tokens after it don't
   shift. Pinned in Task 1.
2. **A record field that holds a function**, `let r = { f = fn x -> x + 1 }` then
   `r.f(1)`: no error, and hover on `r` shows `{ f: (any) -> number }`. Pinned in Task 2.
3. **Field access on a sum-type value**, `(Circle { radius = 1 }).radius`, and on a Lua
   global such as `string.upper`: `any`, no error. Pinned in Task 2.
4. **A nullable record after a nil check**, `let f (p: { x: number }?) = if p == nil
   then 0 else p.x`: no error. Pinned in Task 2.
5. **A record literal used as a dict**, `let d = { a = 1 }` then `d["a"]` and
   `tbl.size(d)`: no error. Pinned in Task 2.

---

### Task 1: Syntax and the list and record types

**Files:**
- Modify: `omelette/parser.lua` (`parse_type`), `omelette/typecheck.lua` (`nullable`,
  `to_type`, `same`, `fits`, `join`, `format_type`, `bind_annotation`)
- Test: `spec/collection_types_spec.lua` (new), `spec/lsp_tokens_spec.lua`,
  `spec/lsp_server_spec.lua`

**Interfaces:**
- Produces:
  - Parser: `{ kind = "list_type", elem = <type node>, nullable = true|nil }` and
    `{ kind = "record_type", fields = { { key, key_tok, type } }, nullable = true|nil }`.
    `?` follows `]` or `}` as it follows a type name.
  - Parse errors: `field 'x' named twice in a record type`,
    `a record type needs at least one field`; `{ x }` fails on the expected `:`.
  - `list_of(t) -> { kind = "list", elem = t }` and
    `record_of(order, fields) -> { kind = "record", fields = fields, order = order }`.
  - `same`, `fits` and `join` handle both kinds as the spec's "What fits where" and
    "Combining branch types" say.

- [ ] **Step 1: Write the failing tests** in `spec/collection_types_spec.lua`, with the
  `diags` / `messages` / `one` / `clean` / `parse_fails` helpers of
  `spec/nullable_spec.lua`:
  - `[number]`, `{ x: number, y: string }`, `[[number]]`, `{ pts: [number] }`,
    `[number]?`, `{ x: number }?`, `[number?]` parse as a value annotation, a parameter,
    a return and inside `([number]) -> { x: number }`;
  - `{ x: number, x: string }`, `{}` and `{ x }` as types fail to parse;
  - `let g (ys: [string]): [number] = ys` gives
    `function 'g' returns [string], declared [number]`;
  - `let g (ys: [number]): [number?] = ys`, `(ys: [number]): [any]` and
    `(ys: [any]): [number]` are clean;
  - `let g (p: { x: number, y: number }): { x: number } = p` is clean;
    `(p: { y: number }): { x: number? }` gives
    `function 'g' returns { y: number }, declared { x: number? }`;
  - `(p: { x: number, y: string }): { y: string, x: number }` is clean;
  - `(xs: [number]): { x: number }` errors; `(xs: [number]?): [number]` errors;
  - `if c then xs else ys` with `xs: [number]`, `ys: [number?]` hovers as `[number?]`;
    with `{ x: number }` and `{ y: number }` records it's `any` (assert through
    `let z: number = …` being clean, or hover).
- [ ] **Step 2: Run** `luajit spec/run.lua` — Expected: the new tests fail.
- [ ] **Step 3: Implement** the parser nodes and the type reps. `to_type` builds them;
  `nullable` wraps lists and records like other types. `same` on records compares the
  field sets and each field's type, ignoring order; `fits` on records checks each of the
  expected fields exists and fits; `fits` on lists checks `fits(a.elem, e.elem)`; `join`
  per the spec. `format_type` prints `[T]` and `{ a: T, b: U }` in `order`.
  `bind_annotation` recurses into `elem` and each field's `type`.
- [ ] **Step 4: Add the editor tests:** in `spec/lsp_tokens_spec.lua`, tokens for
  `let f (p: { x: number }) (xs: [Shape]) = p` with `type Shape = Origin` above: `x` is a
  property, `number` and `Shape` are types, `p` after `=` is a parameter. In
  `spec/lsp_server_spec.lua`: hover on `xs` in `let f (xs: [number]) = xs` shows
  `xs : [number]`; definition on `Shape` in `[Shape]` goes to the `type` declaration.
- [ ] **Step 5: Run** `luajit spec/run.lua` and `lua spec/run.lua` — Expected: 0 failures.
- [ ] **Step 6: Commit** `feat(typecheck): list and record types [T] and { x: T }`.

### Task 2: Types of expressions

**Files:**
- Modify: `omelette/typecheck.lua` (`synth_node` cases `array`, `table`, `range`,
  `comprehension`, `dict_comprehension`, `index`, `field`, `record_update`)
- Test: `spec/collection_types_spec.lua`

**Interfaces:**
- Consumes: `list_of`, `record_of`, `join`, `fits`, `nullable` from Task 1.
- Produces: `elem_type(t) -> type`: `t.elem` for a list, `ANY` otherwise. Task 3 uses it.

- [ ] **Step 1: Write the failing tests**, each through hover or through a following
  `let z: number = …` / arithmetic error:
  - `[1, 2]` is `[number]`, `[1, nil]` is `[number?]`, `[1, "a"]`, `[]` and `(1, "a")`
    are `[any]`; `(1, 2)` is `[number]`;
  - `{ x = 1, name = "a" }` is `{ x: number, name: string }`; `{}` is `any`;
  - `[1 to 3]` is `[number]`; `["a" to 3]` gives `range expects number, got string`;
  - `[ x .. "!" | x <- [1, 2] ]` gives `'..' expects string, got number`;
    `[ x * 2 | x <- xs ]` with `xs: [number]` is `[number]`; a generator over `any`
    binds `any`; `{ k => v | k, v <- d }` is `any`;
  - with `xs: [number]`: `xs[1]` is `number`, `xs["a"]` gives
    `index expects number, got string`;
  - `let p = { x = 1 }` then `p.y` gives `{ x: number } has no field 'y'`; `p.x + 1` is
    clean; `p.x .. "s"` gives `'..' expects string, got number`;
  - with `p: { x: number }?`: `p.x` gives
    `field access expects { x: number }, got { x: number }?`; with `xs: [number]?`,
    `xs[1]` gives `index expects [number], got [number]?`;
  - `{ p with x = "s" }` is `{ x: string }`; `{ p with y = 2 }` is
    `{ x: number, y: number }`; on `any` it's `any`;
  - Review Focus 2–5 as written above.
- [ ] **Step 2: Run** `luajit spec/run.lua` — Expected: the new tests fail.
- [ ] **Step 3: Implement** the cases. List items combine with `join`, starting from the
  first item; an empty list is `list_of(ANY)`. A comprehension's generator over a list
  binds `elem_type(source)`, and its result is `list_of(yield type)`. Field and index on
  a nullable report the spec's message and give `ANY`. Errors go at the field or index
  node; the range error at the offending end.
- [ ] **Step 4: Run** both suites and `luajit bin/omelette check std/*.egg` — Expected: 0
  failures; `no type errors`.
- [ ] **Step 5: Commit** `feat(typecheck): type list and record literals, fields,
  indexing and comprehensions`.

### Task 3: Patterns

**Files:**
- Modify: `omelette/typecheck.lua` (`declare_pattern`, `enter_case`, `check_binding`
  for destructuring `let`)
- Test: `spec/collection_types_spec.lua`

**Interfaces:**
- Consumes: `elem_type` from Task 2.
- Produces: `Checker:declare_pattern(pat, env, ty, at)`: walks the pattern with `ty`.
  A `var` binds `ty`; an `array_pat` matches each element against `elem_type(ty)`; a
  `record_pat` on a record type matches each field against its type and reports
  `<type> has no field '<f>'` at `at` for a missing one; anything else binds `ANY`
  below it. A nullable `ty` binds `ANY` below an array or record pattern.

- [ ] **Step 1: Write the failing tests:**
  - with `xs: [number]`: `match xs with | [a, b] -> a .. b` gives
    `'..' expects string, got number`; `let [a, b] = xs` then `a .. "s"` gives the same;
    `let (a, b) = (1, 2)` then `a .. "s"` too;
  - with `p: { x: number }`: `match p with | { x } -> x .. "s"` errors;
    `let { x } = p` the same; `match p with | { z } -> z` gives
    `{ x: number } has no field 'z'`;
  - nested: with `ps: [{ x: number }]`, `match ps with | [{ x }] -> x .. "s"` errors;
  - with `p: { x: number }?`: `match p with | nil -> 0 | { x } -> x + 1` is clean, and
    `| { x } -> x .. "s"` after the `nil` arm errors; before a `nil` arm, `{ x }` binds
    `any`;
  - an unannotated subject still binds `any`.
- [ ] **Step 2: Run** `luajit spec/run.lua` — Expected: the new tests fail.
- [ ] **Step 3: Implement** `declare_pattern` as above. `enter_case` passes the match
  node as `at`. A destructuring `let` passes the value's type and the `let` node; pass 1
  of `M.check` keeps declaring `any`, and `check_binding` re-declares with the types.
- [ ] **Step 4: Run** both suites and the stdlib check — Expected: 0 failures;
  `no type errors`.
- [ ] **Step 5: Commit** `feat(typecheck): patterns bind element and field types`.

### Task 4: Guide, changelog and roadmap

**Files:**
- Modify: `docs/guide.md`, `CHANGELOG.md`, `docs/ROADMAP.md`

- [ ] **Step 1:** In the guide's "Optional typing and exhaustiveness", after the `T?`
  examples, add a paragraph on `[T]` and `{ x: T }`, an `egg`/`output` example using a
  `[number]` parameter and a record annotation, and an `egg`/`error` example giving
  `{ x: number } has no field 'y'`.
- [ ] **Step 2:** In `CHANGELOG.md` `[Unreleased]`, add list and record types; say that
  unannotated code such as `let p = { x = 1 }` followed by `p.y` used to pass
  `omelette check` and is now an error; and that array and record patterns bind typed
  names.
- [ ] **Step 3:** In `docs/ROADMAP.md`, remove the collection-types bullet from cycle 2,
  add list and record types to the Shipped "Types" entry, and set "Last updated" to the
  day of the commit.
- [ ] **Step 4: Run** both suites (the guide test runs the new examples) and the stdlib
  check — Expected: 0 failures; `no type errors`.
- [ ] **Step 5: Commit** `docs: collection types in the guide, changelog and roadmap`.
