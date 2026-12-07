# Typing the stdlib

The third Generics sub-project to be built. Generic functions shipped in PR #75 and generic sum types in PR #78. Type aliases, which were next, move to the roadmap's Later section (user's choice). Constructors as first-class values follow this one.

## Intent

`let list = require("std.list")` gives `list` the type `any`, so the checker checks nothing about a stdlib call: `list.sum(["a"])`, `list.map([1, 2], fn x -> x .. "!")` and `list.min(xs) + 1` all pass `omelette check`, `build` and `run`. This sub-project annotates `std.list`, `std.string` and `std.table`, and has the checker give a `require` of one of them the module's types.

## Goals

- A `require` of `std.list`, `std.string` or `std.table` has a type that lists the module's `pub` functions and their signatures.
- A call through it is checked like a call to an annotated function, with type variables worked out per call and lambdas taking their parameter types from the signature.
- `min`, `max`, `find` and `index_of` return a nullable type, so `list.min(xs) + 1` is an error until the result is checked for `nil`.
- A name the module doesn't have is reported: `list.nope`.
- The types come from annotations in `std/*.egg`, and work in the repo, in the single-file binary, and in a LuaRocks install.

## Non-goals

- Types for any module other than the three stdlib modules. Another `require` stays `any`. (User's choice: stdlib only. Reading any `.egg` module goes on the roadmap's Later section.)
- A dict type. `std.table`'s dict parameters stay `any`. (User's choice; a dict type goes on the roadmap's Later section.)
- Checking in the playground or the REPL, which don't run the checker today.
- Hover or go to definition on a stdlib function's name (`map` in `list.map`).

## Anti-goals

- Any change to the generated Lua, of user code or of the stdlib.
- A second copy of the stdlib's types kept by hand. The annotations in `std/*.egg` are the only source.

## Design

### Which `require`s are typed

- A call `require("std.list")`, `require("std.string")` or `require("std.table")`, with one string-literal argument, where `require` is not a name the program binds. _(My call: a program that binds its own `require` gets what it binds.)_
- It works wherever the call appears: `let list = require("std.list")` and `require("std.list").sum(xs)`.
- Any other `require`, or a stdlib `require` whose types can't be loaded, is `any`, as today.

### The module's type

- A record type with one field per `pub` function, holding the function's type, generic variables included. _(My call.)_
- The record carries the module's name and prints as it: hover shows `list : std.list`, and a missing name is reported as `std.list has no field 'nope'`. Printing the record's fields would put 26 signatures in one message. _(My call.)_
- A call through a field, `list.map(xs, f)`, works out the function's variables per call, as a call by name does today.
- A field read without a call, `let f = list.map` or `xs |> list.sum`, follows the rule for a generic function's name used as a value: its variables become `any`. A pipe is a call, and is checked as one. _(My call: the existing rule for names; without it the variables would leak into the caller's types.)_
- Only `pub let`s are fields. A non-`pub` helper (`reduce_go`) is not.

### The signatures

Written as annotations in `std/*.egg`. Function-type syntax follows the existing `(T, U) -> R` form.

`std.list`:

- `length`, `is_empty`: `(xs: ['a])` → `number`, `boolean`
- `first`, `last`: `(xs: ['a]): 'a`; `get (xs: ['a]) (i: number): 'a`. _(My call: not `'a?`, to match `xs[i]`, whose type is the element type. The roadmap names only the four functions below as nullable.)_
- `map (xs: ['a]) (f: ('a) -> 'b): ['b]`; `filter (xs: ['a]) (pred: ('a) -> boolean): ['a]`
- `reduce (xs: ['a]) (f: ('b, 'a) -> 'b) (init: 'b): 'b`; `each (xs: ['a]) (f: ('a) -> any): nil`
- `reverse`, `sort`: `(xs: ['a]): ['a]`; `sort_by (xs: ['a]) (cmp: ('a, 'a) -> boolean): ['a]`
- `take`, `drop`: `(xs: ['a]) (n: number): ['a]`; `concat (a: ['a]) (b: ['a]): ['a]`; `range (a: number) (b: number): [number]`
- `sum`, `product`: `(xs: [number]): number`
- `min`, `max`: `(xs: ['a]): 'a?`. _(My call: `['a]`, not `[number]`, so strings still work. The checker doesn't check the operands of `<`, so the body type-checks.)_
- `all`, `any`, `count`: `(xs: ['a]) (pred: ('a) -> boolean)` → `boolean`, `boolean`, `number`
- `find (xs: ['a]) (pred: ('a) -> boolean): 'a?`; `contains (xs: ['a]) (v: 'a): boolean`; `index_of (xs: ['a]) (v: 'a): number?`

`std.string`:

- `length (s: string): number`; `upper`, `lower`, `trim`: `(s: string): string`
- `starts_with`, `ends_with`, `contains`: `(s: string) (x: string): boolean`, keeping each parameter's current name
- `rep (s: string) (n: number): string`; `join (xs: [string]) (sep: string): string`
- `split (s: string) (sep: string): [string]`; `replace (s: string) (old: string) (new: string): string`

`std.table`:

- `keys`, `values`: `(d: any): [any]`; `size (d: any): number`; `has (d: any) (k: any): boolean`
- `get (d: any) (k: any): any`; `merge (a: any) (b: any): any`

Non-`pub` helpers may be annotated where it helps the module check, but don't have to be.

The stdlib must still pass `luajit bin/omelette check std/*.egg` with no errors, so the bodies are checked against these signatures. Where a body can't be made to check against a listed signature without changing what it does, the builder may change that signature and must say so in the plan.

### Loading the types

- In the repo, the types come from checking `std/*.egg`.
- The single-file binary and the LuaRocks install today carry only the stdlib's compiled Lua (`build/build-std.lua`), so the build also has to carry the types. Either embed the `.egg` source for the checker to read, or embed a table generated from it at build time.
- The checker loads each module's types once per process. The language server keeps running between edits, so it doesn't reload them on every edit.
- If loading fails (no source and no table, or a parse error), that module's `require` is `any`. No error is shown to the user.
- The browser bundle (`site/build.lua`) includes the checker but doesn't run it; it must still load without the stdlib types.

### Where this shows up

`omelette check`, `build` and `run` (unless `--no-check`), and the language server's diagnostics and hover. A program that misuses the stdlib and passes today fails `build` and `run` after this change. The changelog says so.

## Docs and site

- **Guide.** The stdlib tour says the checker knows the stdlib's types. It gives one error example, `list.min(xs) + 1` with `arithmetic '+' expects number, got number?`, and shows how to handle `nil` with `or`. The function list gives signatures where they fit on a line. The site's guide is built from `docs/guide.md`.
- **Changelog.** Entries under Unreleased, including the programs that used to pass and now fail.
- **Roadmap.**
  - The Generics entry says the stdlib is typed.
  - Type aliases move to Later.
  - Later gains a dict type (`std.table`'s parameters are `any` without one) and reading the types of any required `.egg` module.
  - The Shipped Types entry gains a sentence.

## Left to the builder

- Whether the build embeds `.egg` source or a generated table.
- How the module record carries and prints its name.
- Where in the checker a stdlib `require` is recognized.
- Annotations on non-`pub` helpers.
