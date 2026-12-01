# Sum-Type Field Types Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

## Abstract

Task 1 adds the field-type syntax to `type` declarations, the sum type rep, and sum-type
names in annotations, with their rules in `same`, `fits`, `join` and `format_type`, and
the editor's tokens and go to definition for the new syntax. Task 2 gives constructor
expressions their sum type and checks field values against field types. Task 3 makes
constructor patterns bind field types and report a pattern on the wrong type. Task 4
updates the guide, changelog and roadmap.

Constructor patterns can't appear in a destructuring `let` (the parser rejects them as
refutable), so the spec's "destructuring `let`" in Patterns has nothing to test; patterns
are tested in `match` only. The spec's "on `any` it isn't checked" is read as: no
wrong-type error, but the fields still bind their declared types, since an arm that
matches holds that constructor.

## Contents

- [Header](#header)
- [Global Constraints](#global-constraints)
- [Review Focus](#review-focus)
- [Task 1: Syntax, the sum type and annotations](#task-1-syntax-the-sum-type-and-annotations)
- [Task 2: Building a value](#task-2-building-a-value)
- [Task 3: Patterns](#task-3-patterns)
- [Task 4: Guide, changelog and roadmap](#task-4-guide-changelog-and-roadmap)

## Header

**Goal:** make a sum type's name a type, and let its constructors' fields have types
that construction and patterns are checked against.

**Architecture:** the type rep gains `{ kind = "sum", name = "Shape" }`. `to_type` takes
the set of declared sum-type names, so it can resolve them. `build_registry` collects
every type name first, then resolves each constructor's field types into `ctor_owner`.
`synth_node`'s `construct` case and `declare_pattern`'s `ctor_pat` case read those types.

**Tech Stack:** Lua 5.1 / LuaJIT and Lua 5.4+; the repository's own spec harness.

**Spec:** `docs/superpowers/specs/2026-12-01-field-types-design.md`

## Global Constraints

- Nothing changes in generated Lua, `codegen.lua` or `lsp/symbols.lua`.
- A variant's `fields` (list of name strings) and `arity` keep their shape.
- An untyped field, an unknown type name and an undeclared constructor are `any`, with
  no error.
- A sum type fits only itself, its `?` and `any`; it never fits a record or another sum.
- Types print by name: `Shape`, `Shape?`, `[Shape]`.
- New messages, exactly: `field 'radius' of 'Circle' expects number, got string`,
  `argument 1 of 'Node' expects Tree, got number`,
  `constructor pattern 'Circle' expects Shape, got Option`.
- Tests pass under `luajit spec/run.lua` and `lua spec/run.lua`; `std/*.egg` and the
  guide's examples check clean.

## Review Focus

1. **A type used before its declaration**, `let f (t: Tree) = t` above `type Tree = …`,
   and a field naming a type declared later: both resolve to the sum type. Pinned in
   Task 1.
2. **Existing untyped sum-type code**, including `(Circle { radius = 1 }).radius + 1`,
   `{ s with radius = 2 }` and the specs `sumtype_*`, `positional_ctor_*`,
   `typed_sumtype_*`: unchanged results. Pinned in Task 2.
3. **A nullary constructor** `Origin` as a value and as an argument where a `Shape` is
   expected: it is a `Shape`. Pinned in Task 2.
4. **A `Shape?` subject** in `match s with | nil -> 0 | Circle { radius } -> radius + 1 |
   Origin -> 0`: clean, and `radius` is typed after the `nil` arm. Pinned in Task 3.
5. **An `if` in a field value**, `Circle { radius = if c then 1 else "x" }`: reported
   with the branch message, once. Pinned in Task 2.

---

### Task 1: Syntax, the sum type and annotations

**Files:**
- Modify: `omelette/parser.lua` (`parse_type_decl`), `omelette/typecheck.lua`
  (`to_type`, `same`, `fits`, `join`, `format_type`, `build_registry`,
  `bind_annotation`, and every `to_type` call), `omelette/lsp/tokens.lua` (`type_decl`)
- Test: `spec/field_types_spec.lua` (new), `spec/lsp_tokens_spec.lua`,
  `spec/lsp_server_spec.lua`

**Interfaces:**
- Produces:
  - Parser, named variant: `fields` (names, as now), plus `field_toks` (name tokens) and
    `field_types` (type node or `false`, by index).
  - Parser, positional variant: `arity` (as now), plus `arg_names`, `arg_toks` and
    `arg_types` (type node or `false`, by index).
  - `to_type(node, sums) -> type`: `sums` is the table of declared type names
    (`self.types`); a `type_name` found there gives `{ kind = "sum", name = n }`.
  - `ctor_owner[C]` gains `field_types` (named: `{ name = type }`) or `arg_types`
    (positional: list of types), resolved after every type name is known.

- [ ] **Step 1: Write the failing tests** in `spec/field_types_spec.lua`, with the
  `messages` / `one` / `clean` / `type_of` helpers of `spec/collection_types_spec.lua`:
  - `type Shape = Circle { radius: number } | Rect { width: number, height } | Origin`,
    `type Tree = Leaf(n: number) | Node(l: Tree, r: Tree)`,
    `Pair { key: string, value }` and fields of type `number?`, `[number]`,
    `{ x: number }` and `(number) -> number` parse and check clean;
  - with `Shape` declared: `let s: Shape = 3` gives
    `'s' is declared Shape but assigned number`;
    `let f (s: Shape): Shape? = s` and `let f (s: Shape): any = s` are clean;
    `let f (s: Shape?): Shape = s` errors;
  - with `Shape` and `Option` declared: `let f (o: Option): Shape = o` gives
    `function 'f' returns Option, declared Shape`;
    `let f (p: { radius: number }): Shape = p` errors;
  - `let f (t: Tree) = t` above `type Tree = …` binds `t` as `Tree` (Review Focus 1);
  - `let f (s: Foo): number = s` with no `Foo` declared is clean;
  - with `s: Shape`, `s.radius` is `any` (no error, `s.radius .. "x"` clean).
- [ ] **Step 2: Run** `luajit spec/run.lua` — Expected: the new tests fail.
- [ ] **Step 3: Implement.** The parser reads an optional `: <type>` after each field
  name, in both variant forms. `same` on two sums compares names; `fits` and `join` need
  no sum-specific case beyond that. `format_type` prints the name. `build_registry`
  makes two passes over the type declarations: names first, then constructors with
  resolved field types. `bind_annotation` also walks each variant's field types, called
  from `build_registry`. Every existing `to_type` call passes `self.types`.
- [ ] **Step 4: Add the editor tests:** in `spec/lsp_tokens_spec.lua`, for
  `type Tree = Leaf(n: number) | Node(l: Tree, r: Tree)`: `n`, `l` and `r` are
  properties, `number` and both `Tree`s after `:` are types. In
  `spec/lsp_server_spec.lua`: hover on `s` in `let f (s: Shape) = s` shows `s : Shape`;
  definition on the `Tree` in `l: Tree` goes to the `type` declaration. `tokens.lua`
  marks `field_toks` and `arg_toks` as `property`.
- [ ] **Step 5: Run** both suites — Expected: 0 failures.
- [ ] **Step 6: Commit** `feat(typecheck): sum-type names and field type annotations`.

### Task 2: Building a value

**Files:**
- Modify: `omelette/typecheck.lua` (`synth_node` case `construct`)
- Test: `spec/field_types_spec.lua`

**Interfaces:**
- Consumes: `ctor_owner[C].field_types` / `arg_types` and the sum rep from Task 1.
- Produces: a declared constructor expression has type `{ kind = "sum", name = owner.type }`.

- [ ] **Step 1: Write the failing tests:**
  - `Circle { radius = 1 }` and `Origin` have type `Shape`; `Node(Leaf(1), Leaf(2))` is
    `Tree`; an undeclared constructor is `any`;
  - `Circle { radius = "big" }` gives `field 'radius' of 'Circle' expects number, got string`;
  - `Node(1, Leaf(2))` gives `argument 1 of 'Node' expects Tree, got number`;
  - an untyped field (`Rect { width = 1, height = "x" }`) accepts anything;
  - `Node(Leaf(1))` gives only the existing count error;
  - `let f (s: Shape) = 0` then `f(Origin)` is clean and `f(3)` gives
    `argument 1 expects Shape, got number` (Review Focus 3);
  - with `c` a boolean, `Circle { radius = if c then 1 else "x" }` gives exactly
    `else branch is string, declared number` (Review Focus 5);
  - `(Circle { radius = 1 }).radius + 1` and `{ (Circle { radius = 1 }) with radius = 2 }`
    are clean, and the update is `any` (Review Focus 2).
- [ ] **Step 2: Run** `luajit spec/run.lua` — Expected: the new tests fail.
- [ ] **Step 3: Implement.** Each field value goes through `check_against` with the
  field's type, then a `fits` check reporting the spec's message at the value. Positional
  values are checked only when the count matches. Return the sum type when the
  constructor is declared, `ANY` otherwise.
- [ ] **Step 4: Run** both suites and `luajit bin/omelette check std/*.egg` — Expected:
  0 failures; `no type errors`.
- [ ] **Step 5: Commit** `feat(typecheck): constructors have their sum type and check
  field values`.

### Task 3: Patterns

**Files:**
- Modify: `omelette/typecheck.lua` (`declare_pattern`)
- Test: `spec/field_types_spec.lua`

**Interfaces:**
- Consumes: `ctor_owner` field types and the sum rep from Task 1.
- Produces: `declare_pattern` on a `ctor_pat` with a declared constructor: when `ty` is
  that constructor's sum or `any`, each field or argument pattern matches its field type
  (an arm that matches holds that constructor, so the field types hold); when `ty` is
  nullable, they bind `ANY`; otherwise it reports
  `constructor pattern '<C>' expects <Sum>, got <type>` at `at` and binds `ANY`.

- [ ] **Step 1: Write the failing tests:**
  - with `s: Shape`, `match s with | Circle { radius } -> radius .. "x" | _ -> ""` gives
    `'..' expects string, got number`;
  - with `t: Tree`, `| Node(l, r) ->` binds `l` and `r` as `Tree` (`l + 1` gives
    `arithmetic '+' expects number, got Tree`), and `| Node(Leaf(n), r) -> n .. "x"`
    gives `'..' expects string, got number`;
  - with `o: Option`, `match o with | Circle { radius } -> 0 | _ -> 0` gives
    `constructor pattern 'Circle' expects Shape, got Option`;
  - on an unannotated subject (`let area s = match s with | Circle { radius } -> …`)
    there is no wrong-type error, and `radius` still has its field type, so
    `radius .. "x"` gives `'..' expects string, got number`;
  - Review Focus 4, and with `s: Shape?` a `Circle` arm before a `nil` arm binds `any`.
- [ ] **Step 2: Run** `luajit spec/run.lua` — Expected: the new tests fail.
- [ ] **Step 3: Implement** the `ctor_pat` case of `declare_pattern` as in Interfaces.
  An undeclared constructor binds `ANY` below it, as now.
- [ ] **Step 4: Run** both suites and the stdlib check — Expected: 0 failures;
  `no type errors`.
- [ ] **Step 5: Commit** `feat(typecheck): constructor patterns bind field types`.

### Task 4: Guide, changelog and roadmap

**Files:**
- Modify: `docs/guide.md`, `CHANGELOG.md`, `docs/ROADMAP.md`

- [ ] **Step 1:** In the guide's "Sum types", give the `Shape` example typed fields
  (`radius: number`, `width: number, height: number`), and add an `egg`/`error` example
  giving `field 'radius' of 'Circle' expects number, got string`. In "Optional typing
  and exhaustiveness", add a sentence that a sum type's name can be used in annotations.
- [ ] **Step 2:** In `CHANGELOG.md` `[Unreleased]`, add sum-type field types and
  sum-type names in annotations; say that a value annotated with a sum type's name used
  to accept anything and is now checked, and that a constructor's value now has its sum
  type, so passing one where another type is declared is an error.
- [ ] **Step 3:** In `docs/ROADMAP.md`, remove the cycle 2 section, add sum-type field
  types and names to the Shipped "Types" entry, and set "Last updated" to the day of the
  commit.
- [ ] **Step 4: Run** both suites and the stdlib check — Expected: 0 failures;
  `no type errors`.
- [ ] **Step 5: Commit** `docs: sum-type field types in the guide, changelog and roadmap`.
