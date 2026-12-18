# Constructors as Function Values Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

## Abstract

Task 1 changes the parser and code generation. A positional constructor written bare
compiles to a function, `_` holes are allowed in a constructor's arguments, and a pipe
into a constructor builds it. Task 2 gives the checker the function types of a bare
constructor and of a constructor with holes, and checks pipes into constructors. Task 3
types a function call with holes as a function: given arguments are checked and holes
count toward the argument count. Any repo code that now fails is fixed. Task 4 updates
the guide, changelog and roadmap.

## Contents

- [Header](#header)
- [Global Constraints](#global-constraints)
- [Review Focus](#review-focus)
- [Task 1: Parser and code generation](#task-1-parser-and-code-generation)
- [Task 2: Constructor types in the checker](#task-2-constructor-types-in-the-checker)
- [Task 3: Partial application checked as a function](#task-3-partial-application-checked-as-a-function)
- [Task 4: Guide, changelog and roadmap](#task-4-guide-changelog-and-roadmap)

## Header

**Goal:** a bare positional constructor is a function, `Pair(1, _)` is a function, and
both have function types in the checker, as does `add(1, _)`.

**Architecture:** the parser marks a constructor written without `(` or `{` as `bare`
and accepts holes in positional constructor arguments. Code generation builds a map of
the file's positional constructors from its `type` declarations, and emits an inline
function for a bare one. The checker gives a bare constructor the function type of its
declaration. A call or construction with holes gets a function type over the hole
positions.

**Tech Stack:** Lua 5.1 / LuaJIT and Lua 5.4+; the repository's own spec harness.

**Spec:** `docs/superpowers/specs/2026-12-16-constructor-values-design.md`

## Global Constraints

- `type` declarations generate no Lua. A program that doesn't use a constructor as a
  value, use holes in a constructor, or pipe into one compiles to the same Lua as today.
- No runtime library or helper function.
- Only a bare constructor whose `type` is declared in the same file, positional with
  one or more fields, is a function. `None`, `Z()`, a named-field constructor and an
  undeclared constructor written bare build a table, as today.
- `Some {}` keeps its meaning, an empty named-field construction.
- Messages, exactly: `constructor 'Pair' expects 2 arguments, got 1`;
  `argument 1 expects number, got string`; `call expects 2 argument(s), got 3`;
  `argument 2 of 'Pair' expects string, got number`. A bare named-field constructor
  keeps today's message: `missing field 'radius' for constructor 'Circle'`.
- Types print as: `(any) -> Tree`, `(any, any) -> Tree`, `(any) -> Option(any)`,
  `(number) -> Pair(number)`, `(number) -> number`, `([any]) -> [any]`.
- Tests pass under `luajit spec/run.lua` and `lua spec/run.lua`; `luajit bin/omelette
  check std/*.egg` prints `no type errors`; the guide's examples check clean.

## Review Focus

1. **A bare constructor used before its declaration, or inside a function body, lambda,
   `match` arm or comprehension**: it is still a function. Pinned in Task 1.
2. **A pipe into an undeclared constructor**: `1 |> Foo` builds `{ __tag = "Foo", 1 }`,
   not a call on a table. Pinned in Task 1.
3. **A hole in a generic constructor with two variables**: with
   `type P('a, 'b) = P(x: 'a, y: 'b)`, `P(1, _)` is `(any) -> P(number, any)`. Pinned in
   Task 2.
4. **A call with holes on a function of unknown type**: `print(_)` and `f(1, _)` for an
   unannotated `f` stay `any`, with no error. Pinned in Task 3.
5. **Hover and semantic tokens on a bare constructor**: hover shows its function type,
   and the token is still classified as a constructor. Pinned in Task 2.

---

### Task 1: Parser and code generation

**Files:**
- Modify: `omelette/parser.lua` (the constructor case of `parse_primary`),
  `omelette/codegen.lua` (`construct`, `gen_pipe`, `M.program`)
- Test: `spec/constructor_values_spec.lua` (new)

**Interfaces:**
- Produces: a `construct` node written without `(` or `{` has `bare = true`. A
  positional `construct` node's `args` may contain `hole` nodes. Code generation keeps
  `ctx.ctors`, a map from tag to arity for each positional constructor declared in the
  program with arity one or more, built in `M.program` before any statement is emitted.

- [ ] **Step 1: Write the failing tests** in `spec/constructor_values_spec.lua`, with
  the `eval` helper of `spec/positional_ctor_spec.lua`:
  - parsing: `Some` gives `bare = true`; `Some {}` and `Some(1)` don't; `P(1, _)` has a
    `hole` as its second argument.
  - runtime, with `type Tree = Leaf(n) | Node(l, r)` and `std.list`:
    - `list.map([1, 2, 3], Leaf)` gives three `Leaf` values whose `[1]` are 1, 2 and 3;
    - `list.reduce([Leaf(2)], Node, Leaf(1))` gives a `Node` whose `[1][1]` is 1 and
      `[2][1]` is 2;
    - `Node(Leaf(1), _)` applied to `Leaf(2)` gives a `Node`;
    - `5 |> Leaf` gives a `Leaf` whose `[1]` is 5; `Leaf(1) |> Node(Leaf(2))` gives
      `Node(Leaf(1), Leaf(2))`; `Leaf(1) |> Node(_, Leaf(2))` is a function of one
      argument;
  - Review Focus 1: a bare `Leaf` before the `type` line, inside a function body, a
    lambda, a `match` arm and a comprehension, each called with 1, gives a `Leaf`.
  - Review Focus 2: `1 |> Foo` with no declaration gives `{ __tag = "Foo", 1 }`.
  - Unchanged output: `None`, `Z()` (declared `Z()`), an undeclared bare `Foo` and a
    bare named-field `Circle` compile to the same tables as today; a program with
    types and no bare constructor, hole or pipe into one has identical Lua before and
    after (compare against a literal expected string).
- [ ] **Step 2: Run** `luajit spec/run.lua` — Expected: the new tests fail.
- [ ] **Step 3: Implement.** A bare declared constructor emits
  `(function(a1, …) return { __tag = "Leaf", a1, … } end)`, with parameter names that
  can't collide with program names (the scheme is the builder's; `__p1` is used for
  holes). A positional construction with holes emits a function over the holes in
  order, as `gen_call` does. A pipe whose right side is a construction prepends the
  left side to its arguments (a bare one becomes positional with one argument) and
  emits the construction directly.
- [ ] **Step 4: Run** both suites — Expected: 0 failures.
- [ ] **Step 5: Commit** `feat: constructors as function values; holes and pipes in constructors`.

### Task 2: Constructor types in the checker

**Files:**
- Modify: `omelette/typecheck.lua` (`Checker:construct`, the `pipe` case of `synth`)
- Test: `spec/constructor_values_spec.lua`, `spec/lsp_server_spec.lua`,
  `spec/lsp_tokens_spec.lua`

**Interfaces:**
- Consumes: Task 1's `bare` flag and holes in `construct` args.
- Produces: the type of a bare declared positional constructor is
  `{ kind = "fun", params = <arg types, any where untyped>, ret = <sum type> }`, with the
  type's variables filled with `any`. A construction with holes has a function type over
  the hole positions' field types, with variables worked out from the given arguments
  and `any` for the rest.

- [ ] **Step 1: Write the failing tests**, with the `messages` / `one` / `clean` /
  `type_of` helpers of `spec/generic_sum_types_spec.lua`:
  - with `type Tree = Leaf(n) | Node(l, r)`: `Leaf` is `(any) -> Tree`, `Node` is
    `(any, any) -> Tree`; `list.map([1, 2], Leaf)` is `[Tree]` and clean;
  - with `type Option('a) = Some(value: 'a) | None`: `Some` is `(any) -> Option(any)`;
    `list.map([1, 2], Some)` is `[Option(any)]`; `Some(1)` is still `Option(number)`;
  - with `type Pair('a) = Pair(x: 'a, y: 'a)`: `Pair(1, _)` is
    `(number) -> Pair(number)`; `list.map([1], Pair("a", _))` reports an error on
    argument 2 (the hole's type is `string`, the list's elements `number`); `Pair(_)` gives
    `constructor 'Pair' expects 2 arguments, got 1`;
  - with `type Shape = Circle { radius: number } | Origin`: a bare `Circle` still
    reports `missing field 'radius' for constructor 'Circle'`; `Origin` is `Shape`;
  - pipes: `5 |> Some` is `Option(number)`; `"x" |> Pair(1)` reports
    `argument 2 of 'Pair' expects string, got number`;
  - Review Focus 3, as written there;
  - Review Focus 5: hover on a bare `Leaf` contains `Leaf : (any) -> Tree`; its semantic
    token is still classified as a constructor.
- [ ] **Step 2: Run** — Expected: the new tests fail.
- [ ] **Step 3: Implement** per the Interfaces block. A bare declared positional
  constructor skips the field checks of a construction. A pipe whose right side is a
  construction is checked as the construction with the left side prepended.
- [ ] **Step 4: Run** both suites and the stdlib check — Expected: 0 failures,
  `no type errors`.
- [ ] **Step 5: Commit** `feat(typecheck): function types for bare constructors and constructor holes`.

### Task 3: Partial application checked as a function

**Files:**
- Modify: `omelette/typecheck.lua` (`synth_call`)
- Test: `spec/constructor_values_spec.lua`; any spec, example or doc that uses holes
  and now fails

**Interfaces:**
- Consumes: Task 2's rule for the type of a construction with holes.
- Produces: a call with holes on a function type has a function type: its parameters
  are the hole positions' parameter types, filled from the given arguments, and its
  result is the function's result. Given arguments are checked; holes count toward the
  argument count. On a non-function callee the result stays `any`.

- [ ] **Step 1: Write the failing tests**, with
  `let add (x: number) (y: number): number = x + y`:
  - `add(1, _)` is `(number) -> number`; `list.map([1, 2], add(1, _))` is clean and is
    `[number]`;
  - `add("x", _)` gives `argument 1 expects number, got string`;
  - `add(1, 2, _)` gives `call expects 2 argument(s), got 3`;
  - `list.map(_, fn x -> x)` is `([any]) -> [any]`;
  - `3 |> add(_, 1)`: pipe prepends, so this is `add(3, _, 1)` and gives
    `call expects 2 argument(s), got 3`;
  - Review Focus 4, as written there.
- [ ] **Step 2: Run** — Expected: the new tests fail.
- [ ] **Step 3: Implement** per the Interfaces block, sharing the hole rule with Task 2.
- [ ] **Step 4: Run** both suites, the stdlib check, and `luajit bin/omelette check` on
  every `.egg` under `tests/`, `site/` and `std/` — Expected: 0 failures. Fix any repo
  code that now fails, and note each fix in the ledger.
- [ ] **Step 5: Commit** `feat(typecheck): a call with holes has a function type`.

### Task 4: Guide, changelog and roadmap

**Files:**
- Modify: `docs/guide.md`, `CHANGELOG.md`, `docs/ROADMAP.md`

- [ ] **Step 1: Guide.** In the Sum types section, after the `Tree` example: one
  sentence that a positional constructor written without arguments is a function, and
  `_` leaves an argument open, as in a call; a runnable example with
  `list.map([1, 2, 3], Leaf)` and one with a hole, each printing a value.
- [ ] **Step 2: Changelog.** Under Unreleased: constructors as function values; holes
  in constructors; pipes into constructors; a call with holes is checked as a function,
  with `list.map([1, 2], add(1, _))` as a program that now passes and `add("x", _)` as
  one that now fails `check`, `build` and `run`.
- [ ] **Step 3: Roadmap.** Last updated `2026-12-16 — constructors are function values`.
  Remove the Generics entry from Soon. Add to Later: working out a generic function's
  variables when it is passed as an argument (`list.map(xs, Some)` is
  `[Option(any)]`). The Shipped Types entry gains a sentence.
- [ ] **Step 4: Run** both suites and `luajit site/build.lua` from the repo root —
  Expected: 0 failures; the site builds.
- [ ] **Step 5: Commit** `docs: constructors as function values in the guide, changelog and roadmap`.
