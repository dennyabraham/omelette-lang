# Generic Functions Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

## Abstract

Task 1 adds the `'a` syntax: a lexer token, a `type_var` type node, and its semantic
token. Task 2 makes a type variable a type inside the function whose signature names
it: the type rep, the scoping rules, the "not declared" error, and how `same`, `join` and
`format_type` treat it. Task 3 gives a lambda its parameter types from an expected
function type, in every context the checker already checks a value against a type.
Task 4 works out a generic function's variables at each call, and turns them into `any`
where a generic function is used as a value or called with holes. Task 5 updates the
guide, changelog and roadmap.

Task 3 comes before Task 4 because a lambda passed to a generic call relies on it.

## Contents

- [Header](#header)
- [Global Constraints](#global-constraints)
- [Review Focus](#review-focus)
- [Task 1: Syntax](#task-1-syntax)
- [Task 2: Type variables in signatures and bodies](#task-2-type-variables-in-signatures-and-bodies)
- [Task 3: Lambda parameter types](#task-3-lambda-parameter-types)
- [Task 4: Calls](#task-4-calls)
- [Task 5: Guide, changelog and roadmap](#task-5-guide-changelog-and-roadmap)

## Header

**Goal:** let a function's annotations name type variables (`'a`), worked out from the
arguments at each call and fixed inside the body.

**Architecture:** a type variable is `{ kind = "var", name = "a" }`, compared by
identity. A function `let` makes one var per new name in its signature, kept per node so
pass 1 and pass 2 share them; its function type lists those in `vars`. Scopes carry the
variables in force, so a body and local `let`s resolve names to the same vars. A call to
a type with `vars` fills a substitution argument by argument and returns the filled-in
return type.

**Tech Stack:** Lua 5.1 / LuaJIT and Lua 5.4+; the repository's own spec harness.

**Spec:** `docs/superpowers/specs/2026-12-01-generic-functions-design.md`

## Global Constraints

- Nothing changes in generated Lua, `codegen.lua` or `lsp/symbols.lua`.
- Unannotated parameters and returns stay `any`; no inference for them.
- Type variables print with their quote: `'a`, `['a]`, `(['a], ('a) -> 'b) -> ['b]`.
- No callee variable appears in a caller's types: unset ones become `any`.
- Messages, exactly: `type variable 'a is not declared by an enclosing function's signature`;
  `argument 2 expects number, got string`; `argument 1 expects [any], got number`;
  `argument 3 expects (number, number) -> number, got (number, number) -> string`.
- Tests pass under `luajit spec/run.lua` and `lua spec/run.lua`; `luajit bin/omelette
  check std/*.egg` prints `no type errors`; the guide's examples check clean.

## Review Focus

1. **Existing annotated code with lambdas** (the stdlib, the guide, the current specs):
   only errors the lambda rule is meant to add. Pinned in Task 3 by the stdlib check and
   the full suite.
2. **The same name in two functions**: `let f (x: 'a): 'a = x` and
   `let g (y: 'a): number = f(y)` give `function 'g' returns 'a, declared number`; `f`'s
   `'a` and `g`'s don't merge. Pinned in Task 4.
3. **A generic call with the wrong argument count**: `map([1])` gives only the count
   error, and its type is `any`, not `['b]`. Pinned in Task 4.
4. **A generic call nested in another**: `map(map([1], fn x -> x + 1), fn y -> y .. "")`
   reports `'..' expects string, got number`. Pinned in Task 4.
5. **A lambda with a different parameter count** than the expected function type:
   checked as today, no crash. Pinned in Task 3.

---

### Task 1: Syntax

**Files:**
- Modify: `omelette/lexer.lua`, `omelette/parser.lua` (`parse_type`),
  `omelette/lsp/tokens.lua`
- Test: `spec/generic_functions_spec.lua` (new), `spec/lsp_tokens_spec.lua`

**Interfaces:**
- Produces: lexer token `{ type = "tyvar", value = "a" }` (name without the quote);
  `parse_type` node `{ kind = "type_var", name = "a", nullable = bool }`. The checker
  reads an unknown node kind as `any` until Task 2.

- [ ] **Step 1: Write the failing tests.** In `spec/generic_functions_spec.lua`, with
  the `messages` / `one` / `clean` / `type_of` helpers of `spec/field_types_spec.lua`:
  `'a` lexes as one `tyvar` token with value `a` at the quote's column; `'_x1` lexes;
  a lone `'` and `' a` give `unexpected character '''`; `let f (x: 'a) (xs: ['b?]) (g:
  ('a) -> { k: 'c }): 'a? = x` parses, with `type_var` nodes in each position and
  `nullable` true on `'b?` and `'a?`. In `spec/lsp_tokens_spec.lua`: in
  `let f (x: 'a) = x`, the `'a` is a `type` token of length 2.
- [ ] **Step 2: Run** `luajit spec/run.lua` — Expected: the new tests fail.
- [ ] **Step 3: Implement.** The lexer reads `'` followed by `[%a_]` and then `[%w_]*`.
  `parse_type` takes a `tyvar` where it takes a type name. `tokens.lua` marks a
  `type_var` node as `type`.
- [ ] **Step 4: Run** both suites — Expected: 0 failures.
- [ ] **Step 5: Commit** `feat(parser): type variable syntax`.

### Task 2: Type variables in signatures and bodies

**Files:**
- Modify: `omelette/typecheck.lua` (`to_type`, `same`, `join`, `format_type`, `scope`,
  `decl_type`, `check_binding`, `build_registry`, `new_checker`)
- Test: `spec/generic_functions_spec.lua`, `spec/lsp_server_spec.lua`

**Interfaces:**
- Consumes: the `type_var` node from Task 1.
- Produces:
  - `to_type(node, sums, tvars)`: `tvars` is a function `name -> var rep or nil`; a
    `type_var` it can't resolve gives `ANY` and is reported by the caller (below).
  - `Checker:sig_vars(node, env) -> { name = var }`: for a function `let`, the vars its
    signature names, memoized in `self.sig_vars[node]`: a name in force in `env` maps to
    that var, a new name to a new var. The function type from `decl_type` gets
    `vars` = the list of new ones (absent when there are none).
  - Scopes gain `tvars` (name → var); the scope a function body runs in holds its
    `sig_vars`. `lookup_in(env, "tvars", name)` finds the var in force.
  - `Checker:annot(node, env, tvars) -> type`: `to_type` plus the error
    `type variable 'a is not declared by an enclosing function's signature` at each
    unresolved `type_var` node. Every `to_type` call on a user annotation goes through
    it (`decl_type`, `check_binding`, `build_registry`).

- [ ] **Step 1: Write the failing tests:**
  - `let f (x: 'a) = x + 1` gives `arithmetic '+' expects number, got 'a`;
  - `let f (x: 'a): 'a = 1` gives `function 'f' returns number, declared 'a`;
  - `let f (x: 'a) (y: 'b): 'b = x` gives `function 'f' returns 'a, declared 'b`;
  - `let f (x: 'a): 'a = x` and `let f (x: 'a?) (d: 'a): 'a = if x == nil then d else x`
    are clean;
  - with `c: boolean` and `x: 'a`, `let f (c: boolean) (x: 'a): number = if c then x else nil`
    gives `function 'f' returns 'a?, declared number`, and with `else 1` it is clean
    (the join is `any`);
  - the block `let f (x: 'a) =\n  let y: 'a = x\n  y` is clean, and with `let y: 'b = x`
    it gives exactly the not-declared error;
  - a local function `let go (z: 'a): 'a = z` inside `f (x: 'a)` called as `go(x)` is
    clean, and `go(1)` gives `argument 1 expects 'a, got number` (shared var);
  - `let v: 'a = 1` at top level and `type S = S(v: 'a)` each give exactly the
    not-declared error;
  - `type_of("let f (x: 'a) (g: ('a) -> 'b): 'b = g(x)", "f")` is
    `('a, ('a) -> 'b) -> 'b`.
  - In `spec/lsp_server_spec.lua`: hover on `x` in `let f (x: 'a) = x` shows `x : 'a`.
- [ ] **Step 2: Run** `luajit spec/run.lua` — Expected: the new tests fail.
- [ ] **Step 3: Implement** as in Interfaces. `same` on two vars is `a == b`;
  `format_type` prints `"'" .. name`; `join` needs no var case beyond `same`.
- [ ] **Step 4: Run** both suites and the stdlib check — Expected: 0 failures;
  `no type errors`.
- [ ] **Step 5: Commit** `feat(typecheck): type variables in function signatures`.

### Task 3: Lambda parameter types

**Files:**
- Modify: `omelette/typecheck.lua` (`lambda_scope`, `check_against`)
- Test: `spec/generic_functions_spec.lua`

**Interfaces:**
- Produces: `Checker:lambda_scope(node, env, param_types)` declares parameter `i` with
  `param_types[i]` (or `ANY` when `param_types` is nil). `check_against` on a lambda
  whose expected type is a function type with the same parameter count uses it, with or
  without `branch`: with a branch the body is checked as now; without one the body is
  synthesized. The result is a function type of those parameters and the body's type.

- [ ] **Step 1: Write the failing tests:**
  - `let f (g: (number) -> number) = 0` then `f(fn x -> x .. "!")` gives
    `'..' expects string, got number`;
  - `let h: (number) -> string = fn x -> x .. "!"` gives the same;
  - `let k (c: boolean): (string) -> number = if c then fn s -> s + 1 else fn s -> 0`
    gives `arithmetic '+' expects number, got string`;
  - `type B = B(run: (number) -> number)` then `B(fn x -> x .. "")` gives
    `'..' expects string, got number`;
  - Review Focus 5: `f(fn x y -> x)` with the `f` above gives the existing argument
    mismatch message for `(any, any) -> any` and nothing else.
- [ ] **Step 2: Run** `luajit spec/run.lua` — Expected: the new tests fail.
- [ ] **Step 3: Implement** as in Interfaces.
- [ ] **Step 4: Run** both suites and the stdlib check — Expected: 0 failures;
  `no type errors` (Review Focus 1). An existing test that now fails because a lambda
  got a parameter type is a ruling: update it only when the new error is the one the
  spec intends.
- [ ] **Step 5: Commit** `feat(typecheck): lambdas take parameter types from the expected function type`.

### Task 4: Calls

**Files:**
- Modify: `omelette/typecheck.lua` (`synth_call`, `synth_node` case `ident`)
- Test: `spec/generic_functions_spec.lua`, `spec/lsp_server_spec.lua`

**Interfaces:**
- Consumes: `vars` on function types (Task 2); lambda checking (Task 3).
- Produces:
  - `match_type(pattern, actual, subst, owned)`: walks both types and sets
    `subst[var]` for each unset var in `owned` (a set) from the matching part of
    `actual`; `any` parts set nothing; `'a?` against `T?` or `T` sets `T`, against `nil`
    nothing; a plain var takes `T?` whole.
  - `fill(t, subst, owned) -> type`: replaces each var in `owned` by its `subst`
    entry, or `ANY` if unset; nullables go through `nullable()` so they don't double.
  - `Checker:callee_type(fnnode, env)`: for an `ident`, the bound type as declared,
    vars included, recorded in `type_of` and `binding_of`; otherwise `synth`.
  - `synth_node` on an `ident` whose type has `vars` returns it filled with an empty
    substitution (vars become `any`).
  - `synth_call` with `vars`: each argument is checked against `fill(param)`, then
    matched against `param`; a mismatch with the filled parameter is reported with the
    existing `argument N expects …, got …` message; the result is `fill(ret)`. With
    holes or a count mismatch, the result is `fill(ret)` with an empty substitution.

- [ ] **Step 1: Write the failing tests**, with
  `MAP = "let map (xs: ['a]) (f: ('a) -> 'b): ['b] = []"`:
  - `map([1, 2], fn x -> x + 1)` has type `[number]`, and so does
    `[1, 2] |> map(fn x -> x + 1)`;
  - `map([1], fn x -> x .. "!")` gives `'..' expects string, got number`;
  - `let pair (x: 'a) (y: 'a) = 0` then `pair(1, "x")` gives
    `argument 2 expects number, got string`;
  - `map(3, fn x -> x)` gives `argument 1 expects [any], got number`;
  - `let fold (xs: ['a]) (init: 'b) (f: ('b, 'a) -> 'b): 'b = init` then
    `fold([1], 0, fn acc x -> "s")` gives
    `argument 3 expects (number, number) -> number, got (number, number) -> string`;
  - `let id (x: 'a): 'a = x` then `id(nil)` has type `nil`; with `let n: number? = 1`,
    `id(n)` has type `number?`; `let o (x: 'a?): 'a? = x` then `o(n)` and `o(1)` both
    have type `number?`;
  - an `any` argument sets nothing: `let f u = pair(u, "x")` is clean, and so is
    `let f u = pair(u, 1)`;
  - a variable nothing sets is `any`: `let mk (n: number): ['a] = []` then `mk(1)` has
    type `[any]`;
  - `let g = id` has type `(any) -> any`; with `let xs: [number] = [1]`, `map(xs, _)`
    has type `[any]`;
  - recursion: `let len (xs: ['a]): number = if #xs == 0 then 0 else 1 + len(xs)` is
    clean;
  - Review Focus 2, 3 and 4 as written there.
  - In `spec/lsp_server_spec.lua`: hover on `map` in a call `map([1], fn x -> x)` shows
    `map : (['a], ('a) -> 'b) -> ['b]`.
- [ ] **Step 2: Run** `luajit spec/run.lua` — Expected: the new tests fail.
- [ ] **Step 3: Implement** as in Interfaces. A pipe already calls `synth_call` with the
  left side first, so it needs no change.
- [ ] **Step 4: Run** both suites and the stdlib check — Expected: 0 failures;
  `no type errors`.
- [ ] **Step 5: Commit** `feat(typecheck): work out type variables at each call`.

### Task 5: Guide, changelog and roadmap

**Files:**
- Modify: `docs/guide.md`, `CHANGELOG.md`, `docs/ROADMAP.md`

- [ ] **Step 1:** In the guide's "Optional typing and exhaustiveness", add a
  "Generic functions" part: the `map` signature, a call whose type is `[number]`, an
  `egg`/`error` example of `x + 1` on an `'a`, and a sentence that a lambda takes its
  parameter types from the function type it's passed as.
- [ ] **Step 2:** In `CHANGELOG.md` `[Unreleased]`, add type variables in function
  signatures, and that a lambda checked against an annotated function type now gets
  parameter types, which can report errors in its body that weren't reported before.
- [ ] **Step 3:** In `docs/ROADMAP.md`, change the Generics entry to write variables as
  `'a`, mark generic functions done, and set "Last updated" to the day of the commit.
- [ ] **Step 4: Run** both suites and the stdlib check — Expected: 0 failures;
  `no type errors`.
- [ ] **Step 5: Commit** `docs: generic functions in the guide, changelog and roadmap`.
