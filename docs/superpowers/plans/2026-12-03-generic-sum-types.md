# Generic Sum Types Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

## Abstract

Task 1 adds the syntax: type variables after a `type` declaration's name, and type
arguments after a type name in an annotation. Task 2 gives a sum type its arguments in
the type rep: the registry keeps each type's own variables, annotations are read with
arguments and checked for the right count, and `same`, `fits`, `join` and
`format_type` handle arguments. Task 3 works out the variables when a value is built,
from the field values and from an expected type, and extends call matching to sum types.
Task 4 binds pattern fields with the filled-in types and covers hover. Task 5 updates
the guide, changelog and roadmap.

## Contents

- [Header](#header)
- [Global Constraints](#global-constraints)
- [Review Focus](#review-focus)
- [Task 1: Syntax](#task-1-syntax)
- [Task 2: Sum types with arguments](#task-2-sum-types-with-arguments)
- [Task 3: Building values and calls](#task-3-building-values-and-calls)
- [Task 4: Patterns and hover](#task-4-patterns-and-hover)
- [Task 5: Guide, changelog and roadmap](#task-5-guide-changelog-and-roadmap)

## Header

**Goal:** let a sum type's declaration name type variables, given as arguments in
annotations (`Option(number)`) and worked out from field values when a value is built.

**Architecture:** a sum type rep gains `args`, a list of types; a non-generic sum has
none. The registry entry for a generic type keeps `params`, one var per header name,
and its constructors' field types use those vars. Building a value fills a substitution
over `params` (from an expected type first, then from field values) with the existing
`match_type` and `fill`, which gain a sum case.

**Tech Stack:** Lua 5.1 / LuaJIT and Lua 5.4+; the repository's own spec harness.

**Spec:** `docs/superpowers/specs/2026-12-03-generic-sum-types-design.md`

## Global Constraints

- Nothing changes in generated Lua or `codegen.lua`.
- Sum types without type variables behave as today, and `Shape` prints as `Shape`.
- A sum type prints with its arguments: `Option(number)`, `Pair(number, string)`,
  `Option(number)?`.
- Messages, exactly: `'Option' takes 1 type argument, got 0`;
  `'Shape' takes 0 type arguments, got 1`; `'Pair' takes 2 type arguments, got 1`;
  `argument 1 of 'Some' expects number, got string`;
  `type variable 'b is not declared by an enclosing function's signature`.
- Tests pass under `luajit spec/run.lua` and `lua spec/run.lua`; `luajit bin/omelette
  check std/*.egg` prints `no type errors`; the guide's examples check clean.

## Review Focus

1. **A recursive generic type built bottom-up**: `Node(Leaf(1), Leaf(2))` with
   `type Tree('a) = Leaf(v: 'a) | Node(l: Tree('a), r: Tree('a))` is a `Tree(number)`,
   and `Node(Leaf(1), Leaf("x"))` reports `argument 2 of 'Node' expects Tree(number),
   got Tree(string)`. Pinned in Task 3.
2. **`None` in a branch**: `if c then None else Some(1)` and the reverse are both
   `Option(number)`. Pinned in Task 2 (join) and Task 3.
3. **A nullable subject in a match**: `match o with | nil -> 0 | Some(v) -> v | None -> 0`
   on `o: Option(number)?` binds `v: number`. Pinned in Task 4.
4. **A generic function taking a generic type**: `unwrap(Some(1), 0)` is a `number`,
   and `unwrap(Some(1), "x")` reports `argument 2 expects number, got string`. Pinned in
   Task 3.
5. **Existing sum types without variables**: their errors and messages are unchanged,
   and the existing sum-type and field-type specs pass untouched. Pinned by the
   non-generic test in Task 3 and the full suite in every task.

---

### Task 1: Syntax

**Files:**
- Modify: `omelette/parser.lua` (`parse_type_decl`, `parse_type`)
- Test: `spec/generic_sum_types_spec.lua` (new)

**Interfaces:**
- Produces: `type_decl` node gains `params` (list of names, without the quote) and
  `param_toks` (their tokens); both absent when there is no list. A `type_name` node gains
  `args`, a list of type nodes, absent when there are none. The checker ignores both
  until Task 2.

- [ ] **Step 1: Write the failing tests.** In `spec/generic_sum_types_spec.lua`, with the
  `messages` / `one` / `clean` helpers of `spec/generic_functions_spec.lua` and a parse
  helper:
  - `type Pair('a, 'b) = Pair(x: 'a, y: 'b)` parses with `params` `{ "a", "b" }`;
  - `type Option() = None` and `type P('a, 'a) = P(x: 'a)` are parse errors
    (`a type's variable list needs at least one variable`;
    `type variable 'a listed twice`);
  - `let f (o: Option(number)?) (p: Pair([string], 'a)): Option('a) = o` parses: the
    first annotation is a `type_name` with one `args` entry and `nullable` true, the second
    has two args, the return type has a `type_var` arg;
  - `type T = A | B` still parses with no `params`.
- [ ] **Step 2: Run** `luajit spec/run.lua` — Expected: the new tests fail.
- [ ] **Step 3: Implement.** After the name in `parse_type_decl`, an optional
  `( tyvar, … )`. In `parse_type`, a type name followed by `(` reads a comma-separated
  list of types, then the optional `?`.
- [ ] **Step 4: Run** both suites — Expected: 0 failures.
- [ ] **Step 5: Commit** `feat(parser): type variables on sum types and type arguments`.

### Task 2: Sum types with arguments

**Files:**
- Modify: `omelette/typecheck.lua` (`sum_of`, `name_type`, `to_type`, `each_type_var`,
  `same`, `fits`, `join`, `format_type`, `build_registry`, `annot`, `bind_annotation`)
- Test: `spec/generic_sum_types_spec.lua`

**Interfaces:**
- Consumes: Task 1's `params` and `args`.
- Produces:
  - `sum_of(name, args)`: `{ kind = "sum", name = name, args = args }`; `args` is nil
    for a non-generic type.
  - `self.types[name].params`: the list of the type's own vars (nil when none). The
    constructors' `arg_types` / `field_types` are built with those vars in force.
  - `to_type` reads a `type_name` with `args` as the sum with each argument converted; a
    generic type with the wrong number of arguments becomes the sum with every argument
    `ANY`. `annot` reports the count error once, at the annotation.
  - `owned_of(sum_type_name) -> set` of the type's params, for Task 3.

- [ ] **Step 1: Write the failing tests:**
  - with `type Option('a) = Some(value: 'a) | None` above each: `let o: Option(number) =
    nil` gives `'o' is declared Option(number) but assigned nil`;
  - `let o: Option = nil` gives `'Option' takes 1 type argument, got 0` (and nothing
    else); `let s: Shape(number) = nil` with `type Shape = Dot` gives
    `'Shape' takes 0 type arguments, got 1`; `let p: Pair(number) = nil` with a two-param
    `Pair` gives `'Pair' takes 2 type arguments, got 1`;
  - `let f (x: Foo(number)) = x` is clean; `let v: Foo('z) = 1` gives the not-declared
    error;
  - `type T('a) = A(x: 'b)` gives exactly the not-declared error for `'b`, at the `'b`;
    `type T('a) = A(x: 'a) | B` and an unused header var `type U('a) = U` are clean;
  - fits: `let f (o: Option(number?)) = o` called with an `o: Option(number)` is clean;
    with an `Option(string)` gives `argument 1 expects Option(number?), got
    Option(string)`; `type Box('a) = Box(v: 'a)` value of `Box(number)` passed as
    `Option(number)` is an error;
  - join: with `a: Option(number)` and `b: Option(any)` read from annotated parameters,
    `if c then a else b` and `if c then b else a` both have type `Option(number)`
    (use the `type_of` helper).
- [ ] **Step 2: Run** — Expected: the new tests fail.
- [ ] **Step 3: Implement** per the Interfaces block. `same`/`fits` compare arguments
  pairwise (a missing `args` list counts as no arguments); `join` of two sums of the same
  name joins argument by argument, an `any` argument taking the other side's.
  `bind_annotation` and `each_type_var` walk `args`.
- [ ] **Step 4: Run** both suites and the stdlib check — Expected: 0 failures,
  `no type errors`.
- [ ] **Step 5: Commit** `feat(typecheck): sum types with type arguments`.

### Task 3: Building values and calls

**Files:**
- Modify: `omelette/typecheck.lua` (`match_type`, `fill`, the `construct` case of
  `synth_node`, `check_against`)
- Test: `spec/generic_sum_types_spec.lua`

**Interfaces:**
- Consumes: Task 2's `sum_of`, `params`, `owned_of`.
- Produces: `match_type` and `fill` handle `sum` (argument by argument, same name only).
  `Checker:construct(node, env, want_type)` builds a value: when `want_type` is a sum of
  the constructor's type, its arguments seed the substitution; field values then set the
  rest in order; each field is checked with `check_field` against its filled-in type; the
  result is `sum_of(owner.type, filled params)`. `synth_node` calls it with nil;
  `check_against` calls it for a `construct` node.

- [ ] **Step 1: Write the failing tests** (`type_of` gives the value's type):
  - `Some(1)` is `Option(number)`; `None` is `Option(any)`; `Some { value = "x" }` on a
    record-style `Option` is `Option(string)`; `Some([1])` is `Option([number])`;
  - with `type Pair('a) = Pair(x: 'a, y: 'a)`: `Pair(1, "x")` gives
    `argument 2 of 'Pair' expects number, got string`;
  - `let o: Option(number) = Some("x")` gives exactly
    `argument 1 of 'Some' expects number, got string`;
  - `let o: Option((number) -> number) = Some(fn x -> x .. "!")` reports the lambda body
    error the generic-function tests use for a typed parameter;
  - Review Focus 1: `Node(Leaf(1), Leaf(2))` is `Tree(number)`, and
    `Node(Leaf(1), Leaf("x"))` gives
    `argument 2 of 'Node' expects Tree(number), got Tree(string)`;
  - Review Focus 2: `if c then None else Some(1)` and the reverse are `Option(number)`;
  - Review Focus 4: with `let unwrap (o: Option('a)) (d: 'a): 'a = match o with
    | Some(value) -> value | None -> d`, `unwrap(Some(1), 0)` is `number`, and
    `unwrap(Some(1), "x")` gives `argument 2 expects number, got string`;
  - inside `let wrap (x: 'a): Option('a) = Some(x)` there is no error, and
    `wrap(1)` is `Option(number)`;
  - non-generic: `type Shape = Circle(r: number)`, `Circle("x")` still gives
    `argument 1 of 'Circle' expects number, got string`.
- [ ] **Step 2: Run** — Expected: the new tests fail.
- [ ] **Step 3: Implement** per the Interfaces block. Arity, unknown-field and
  missing-field errors stay where they are.
- [ ] **Step 4: Run** both suites and the stdlib check — Expected: 0 failures,
  `no type errors`.
- [ ] **Step 5: Commit** `feat(typecheck): work out a sum type's variables when building a value`.

### Task 4: Patterns and hover

**Files:**
- Modify: `omelette/typecheck.lua` (the `ctor_pat` case of `declare_pattern`)
- Test: `spec/generic_sum_types_spec.lua`, `spec/lsp_server_spec.lua`

**Interfaces:**
- Consumes: Task 3's `fill` on sums, Task 2's `params`.
- Produces: a constructor pattern on a subject of type `Name(args)` binds each field
  with its declared type filled from `args`; on `any`, a sum without arguments, or a
  nullable of the sum, as today but with the type's vars filled as `any` (or from the
  nullable's base).

- [ ] **Step 1: Write the failing tests:**
  - `let f (o: Option(string)) = match o with | Some(value) -> value + 1 | None -> 0`
    gives `arithmetic '+' expects number, got string`, and with `Option(number)` it is
    clean;
  - record-style: `| Some { value } -> value + 1` on `Option(string)` gives the same;
  - on an unannotated `o`, `| Some(value) -> value + 1` is clean (`value` is `any`);
  - Review Focus 3: on `o: Option(string)?`, `match o with | nil -> 0 | Some(value) ->
    value + 1 | None -> 0` gives `arithmetic '+' expects number, got string`;
  - `spec/lsp_server_spec.lua`: hover on `o` in `let o = Some(1)` shows
    `o : Option(number)`.
- [ ] **Step 2: Run** — Expected: the new tests fail (the hover test may already pass
  after Task 3; if so, note it in the ledger).
- [ ] **Step 3: Implement** per the Interfaces block.
- [ ] **Step 4: Run** both suites — Expected: 0 failures.
- [ ] **Step 5: Commit** `feat(typecheck): constructor patterns bind filled-in field types`.

### Task 5: Guide, changelog and roadmap

**Files:**
- Modify: `docs/guide.md`, `CHANGELOG.md`, `docs/ROADMAP.md`

- [ ] **Step 1: Guide.** After the lambda paragraph of the type-variables section, a
  paragraph and two examples: `type Option('a) = Some(value: 'a) | None` with an
  `unwrap` that runs and prints a value, and an `error` block for
  `let o: Option(number) = Some("x")` with `argument 1 of 'Some' expects number, got
  string`. One sentence: a generic type's name needs its arguments.
- [ ] **Step 2: Changelog.** Under Unreleased, one entry for generic sum types (syntax,
  construction, matching) and one for the argument-count error.
- [ ] **Step 3: Roadmap.** Last updated: `2026-12-03 — generic sum types shipped`. The
  Generics entry says generic functions and generic sum types are done, next is type
  aliases. The Shipped Types entry gains a sentence.
- [ ] **Step 4: Run** both suites (the guide spec runs the new examples) — Expected:
  0 failures.
- [ ] **Step 5: Commit** `docs: generic sum types in the guide, changelog and roadmap`.
