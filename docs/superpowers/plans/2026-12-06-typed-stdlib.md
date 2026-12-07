# Typing the Stdlib Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

## Abstract

Task 1 annotates `std/*.egg` with the spec's signatures and adds
`typecheck.module_type`, which checks a module's source and returns a record of its
`pub` functions, named after the module. Task 2 loads the stdlib's module types once per
process and gives a `require` of a stdlib module that type, so calls through it are
checked; any repo code that now fails is fixed. Task 3 carries the stdlib's `.egg`
source into the single-file binary and the LuaRocks install. Task 4 updates the guide,
changelog and roadmap.

## Contents

- [Header](#header)
- [Global Constraints](#global-constraints)
- [Review Focus](#review-focus)
- [Task 1: Stdlib signatures and module types](#task-1-stdlib-signatures-and-module-types)
- [Task 2: Typed stdlib requires](#task-2-typed-stdlib-requires)
- [Task 3: Carrying the types into installs](#task-3-carrying-the-types-into-installs)
- [Task 4: Guide, changelog and roadmap](#task-4-guide-changelog-and-roadmap)

## Header

**Goal:** a `require` of `std.list`, `std.string` or `std.table` has the module's
types, taken from annotations in `std/*.egg`.

**Architecture:** the checker checks a stdlib module's source and keeps the types of its
`pub let`s as a record type that carries the module's name. The source is found first in
a preloaded `omelette.stdsrc` table (the single-file binary), then as `std/<leaf>.egg`
next to the `omelette/` directory the checker was loaded from (the repo and a LuaRocks
install). Results are cached per process, keyed by source text.

**Tech Stack:** Lua 5.1 / LuaJIT and Lua 5.4+; the repository's own spec harness.

**Spec:** `docs/superpowers/specs/2026-12-06-typed-stdlib-design.md`

## Global Constraints

- No change to generated Lua, of user code or of the stdlib; `codegen.lua` is untouched.
- The annotations in `std/*.egg` are the only source of the stdlib's types.
- Only `require("std.list")`, `require("std.string")`, `require("std.table")`, with one
  string-literal argument and `require` not bound by the program, are typed; anything
  else is `any`.
- A module type prints as its module name: `std.list`.
- Messages, exactly: `std.list has no field 'nope'`;
  `arithmetic '+' expects number, got number?`; `argument 1 expects [number], got [string]`;
  `'..' expects string, got number`.
- Loading failures are silent: the `require` is `any`.
- Tests pass under `luajit spec/run.lua` and `lua spec/run.lua`; `luajit bin/omelette
  check std/*.egg` prints `no type errors`; the guide's examples check clean.

## Review Focus

1. **A value whose type differs from the list's elements**: `list.contains([1, 2], "x")`
   and `list.index_of([1, 2], "x")` report `argument 2 expects number, got string`, the
   first argument having set `'a`. Pinned in Task 2.
2. **A stdlib function used as a value**: `let f = list.map` and `[1, 2] |> list.sum` leak
   no `'a` into the caller's types; `let s: string = list.map` is reported with `any` in
   place of each variable. Pinned in Task 2.
3. **The checker run from another directory**: the binary built in Task 3, run as
   `omelette check` from a temporary directory with no `std/`, still reports
   `list.sum(["a"])`. Pinned in Task 3.
4. **A stdlib source that fails to parse**: `require("std.list")` is `any` and no error
   is reported. Pinned in Task 2.
5. **A program that binds its own `require`**: `let require m = 1` then
   `let l = require("std.list")` gives `l` the type `number`. Pinned in Task 2.

---

### Task 1: Stdlib signatures and module types

**Files:**
- Modify: `std/list.egg`, `std/string.egg`, `std/table.egg`, `omelette/typecheck.lua`
- Test: `spec/typed_stdlib_spec.lua` (new)

**Interfaces:**
- Produces: `typecheck.module_type(source, modname) -> type | nil`: parses and checks
  `source`; on a parse error returns nil; otherwise a `record` type whose `fields` are
  the `pub let`s' types (generic variables kept) and whose `module` is `modname`.
  `format_type` prints a record with `module` as the module name.

- [ ] **Step 1: Write the failing tests** in `spec/typed_stdlib_spec.lua`, with the
  `messages` / `one` / `clean` / `type_of` helpers of `spec/generic_sum_types_spec.lua`:
  - for each of `std/list.egg`, `std/string.egg`, `std/table.egg`: checking the source
    gives no diagnostics;
  - `module_type(<std/list.egg source>, "std.list")` prints as `std.list`; its field
    `map` prints as `(['a], ('a) -> 'b) -> ['b]`, `min` as `(['a]) -> 'a?`, `index_of` as
    `(['a], 'a) -> number?`, `sum` as `([number]) -> number`; it has no field
    `reduce_go`;
  - `std.string`: `split` prints `(string, string) -> [string]`;
    `std.table`: `size` prints `(any) -> number`, `keys` `(any) -> [any]`;
  - `module_type("let x =", "std.list")` is nil.
- [ ] **Step 2: Run** `luajit spec/run.lua` — Expected: the new tests fail.
- [ ] **Step 3: Implement.** Annotate every `pub let` with the spec's signature,
  keeping parameter names. Add `module_type` and the printing case. If a body can't
  check against its listed signature without changing what it does, change the
  signature and record a ruling.
- [ ] **Step 4: Run** both suites and `luajit bin/omelette check std/*.egg` —
  Expected: 0 failures, `no type errors`.
- [ ] **Step 5: Commit** `feat(std): annotate the stdlib; module types`.

### Task 2: Typed stdlib requires

**Files:**
- Modify: `omelette/typecheck.lua` (the `call` case of `synth_node`, the `field` case,
  a stdlib loader)
- Test: `spec/typed_stdlib_spec.lua`, `spec/lsp_server_spec.lua`; any spec, example or
  doc that calls the stdlib and now fails

**Interfaces:**
- Consumes: Task 1's `module_type`.
- Produces: `typecheck.std_type(modname) -> type | nil`: for one of the three names,
  the module type, loaded from `package.preload`/`package.loaded`
  `"omelette.stdsrc"` (a table `modname -> source`) when present, else from
  `std/<leaf>.egg` beside the directory holding `omelette/typecheck.lua` (found with
  `debug.getinfo`); nil on any failure. Cached by source text. Loading guards against
  re-entry.

- [ ] **Step 1: Write the failing tests** (prefix `L = 'let list = require("std.list")\n'`):
  - `type_of` of `list` is `std.list`; `list.nope` gives `std.list has no field 'nope'`;
  - `list.sum(["a"])` gives `argument 1 expects [number], got [string]`;
  - `list.map([1, 2], fn x -> x .. "!")` gives `'..' expects string, got number`;
  - `list.min([3, 1]) + 1` gives `arithmetic '+' expects number, got number?`;
    `(list.min([3, 1]) or 0) + 1` is clean;
  - `list.map([1], fn x -> x + 1)` has type `[number]`; `require("std.string").split("a b", " ")`
    has type `[string]`;
  - Review Focus 1, 2, 5 as written there;
  - Review Focus 4: with `package.loaded["omelette.stdsrc"]` set to
    `{ ["std.list"] = "let x =" }` (restored after), `list` is `any` and the program is
    clean;
  - `require("std.nope")` and `require(name)` are `any`;
  - `spec/lsp_server_spec.lua`: hover on `list` shows `list : std.list`.
- [ ] **Step 2: Run** — Expected: the new tests fail.
- [ ] **Step 3: Implement** per the Interfaces block. Reading a field of a module record
  without calling it fills its variables with `any`, as for a generic name used as a
  value; a call through the field keeps them for `synth_call`.
- [ ] **Step 4: Run** both suites, the stdlib check, and `luajit bin/omelette check` on
  every `.egg` under `tests/` and `site/` — Expected: 0 failures. Fix any repo code that
  now fails, and note each fix in the ledger.
- [ ] **Step 5: Commit** `feat(typecheck): a stdlib require has the module's types`.

### Task 3: Carrying the types into installs

**Files:**
- Modify: `build/build-std.lua`, `build/amalgamate.lua`,
  `rockspecs/omelette.rockspec.template`
- Test: `spec/build_std_spec.lua`, `spec/amalgamate_spec.lua`, `spec/rockspec_spec.lua`,
  `spec/browser_bundle_spec.lua`

**Interfaces:**
- Consumes: Task 2's `omelette.stdsrc` table and the beside-`omelette/` path.
- Produces: `build_std.source_block() -> string`: a
  `package.preload["omelette.stdsrc"]` entry returning `{ ["std.list"] = <source>, … }`,
  included by `amalgamate.build()`. The rockspec's install command also copies
  `std/*.egg` into `$(LUADIR)/std/`.

- [ ] **Step 1: Write the failing tests:**
  - `source_block()` loads as Lua and its table's `"std.list"` equals `std/list.egg`;
  - `amalgamate.build()` contains `package.preload["omelette.stdsrc"]`;
  - Review Focus 3: write the built amalgam to a temporary file, and run it with
    `arg[-1]` (not a hardcoded `luajit`) as `check` on a file holding
    `let list = require("std.list")\nlet n = list.sum(["a"])`, from a temporary
    directory; the output contains `argument 1 expects [number], got [string]`;
  - the rendered rockspec's install command copies `std/*.egg`;
  - the browser bundle still loads `omelette.typecheck` and checks a program with a
    stdlib `require` without error.
- [ ] **Step 2: Run** — Expected: the new tests fail.
- [ ] **Step 3: Implement** per the Interfaces block.
- [ ] **Step 4: Run** both suites — Expected: 0 failures.
- [ ] **Step 5: Commit** `build: carry the stdlib's source for the checker`.

### Task 4: Guide, changelog and roadmap

**Files:**
- Modify: `docs/guide.md`, `CHANGELOG.md`, `docs/ROADMAP.md`

- [ ] **Step 1: Guide.** In the stdlib tour: one sentence that the checker knows the
  stdlib's types; an `error` block for `let list = require("std.list")` /
  `let lowest = list.min([3, 1]) + 1` with `arithmetic '+' expects number, got number?`;
  a runnable example using `or` that prints `2`. Where a line fits, show signatures in
  the function list (`map(xs: ['a], f: ('a) -> 'b): ['b]`).
- [ ] **Step 2: Changelog.** Under Unreleased: the stdlib is typed; `min`, `max`,
  `find`, `index_of` return a nullable type; programs that misuse the stdlib now fail
  `check`, `build` and `run`, with an example.
- [ ] **Step 3: Roadmap.** Last updated `2026-12-06 — the stdlib is typed`. The Generics
  entry says the stdlib is typed and constructors as first-class values are next. Later
  gains three entries: type aliases; a dict type (`std.table`'s parameters are `any`
  without one); the types of any required `.egg` module. The Shipped Types entry gains a
  sentence.
- [ ] **Step 4: Run** both suites and `luajit site/build.lua` from the repo root —
  Expected: 0 failures; the site builds.
- [ ] **Step 5: Commit** `docs: the typed stdlib in the guide, changelog and roadmap`.
