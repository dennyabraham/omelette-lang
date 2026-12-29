# Changelog

All notable changes to Omelette are documented here (Keep a Changelog format).

## [Unreleased]
- `omelette check` reports an `if` branch or `match` arm whose type doesn't fit a declared return type, value annotation or annotated parameter, such as `else branch is string, declared number`. It used to give the whole `if` or `match` the type `any`.
- A lambda in such a branch has its body checked against the declared return type, and a wrong body is reported where it is, such as `then branch returns string, declared (number) -> number` (#60).
- Nullable types: `T?`, such as `number?`, is a `T` or `nil`. A `T?` can't be used as a `T` until it's checked with `x == nil`, `x ~= nil` or a `match` with a `nil` arm; inside the check, `x` is a `T`. `x or d`, with `d` a `T`, is a `T`.
- Unannotated code now gets inferred `T?` types: `let x = if c then 1 else nil` followed by `x + 1` used to pass `omelette check` and is now an error.
- In a `match` on an annotated value, a variable pattern such as `| n ->` now has that value's type instead of `any`.
- List and record types: `[T]`, such as `[number]`, and `{ x: T, y: U }`. List and record literals, ranges and comprehensions have these types, and `xs[i]` and `r.x` have the element and field types. A record can have more fields than its type names. Reading a field a record's type doesn't have is an error, such as `{ x: number } has no field 'y'`.
- Unannotated code now gets list and record types: `let p = { x = 1 }` followed by `p.y` used to pass `omelette check` and is now an error.
- Array, tuple and record patterns, in `match` and in a destructuring `let`, bind names with the element and field types of the value they match.
- Sum-type fields can have types: `Circle { radius: number }`, `Node(l: Tree, r: Tree)`. Building a value checks each typed field, such as `field 'radius' of 'Circle' expects number, got string`, and a constructor pattern binds its fields with their types. A field without a type is `any`.
- A constructor pattern binds its fields' types even when the matched value has no annotation: `match s with | Circle { radius } -> radius .. "x"` used to pass `omelette check` and is now an error.
- A sum type's name is a type in annotations, such as `let area (s: Shape)`. A value annotated with a sum type's name used to accept anything and is now checked. A constructor's value now has its sum type, so passing `Circle { radius = 1 }` where a `number` is declared is an error.
- Type variables: a function's annotations can name `'a`, `'b` and so on, such as `let map (xs: ['a]) (f: ('a) -> 'b): ['b]`. Each call works out the variables from its arguments, so `map([1, 2], fn x -> x + 1)` is a `[number]`. Inside the function, a type variable is a type of its own: `x + 1` on an `x: 'a` is an error. A type variable outside a function's signature is reported.
- A lambda checked against a function type with the same number of parameters takes its parameter types from it: as a call argument, an annotated value, an annotated return value or a constructor field. Errors in such a lambda's body, such as `x .. "!"` on a `number` parameter, used to pass `omelette check` and are now reported.
- Generic sum types: `type Option('a) = Some(value: 'a) | None` names a type variable, and an annotation gives it, as in `Option(number)`. Building a value works out the variables from its fields, so `Some(1)` is an `Option(number)`, and a `match` binds a constructor's fields with the filled-in types. `None` is an `Option(any)`, and fits any `Option`.
- A generic type's name without its arguments is an error, such as `'Option' takes 1 type argument, got 0`.
- The stdlib has types. `let list = require("std.list")` gives `list` the type `std.list`, and calls through it are checked: `list.sum(["a"])` reports `element 1 of argument 1 is string, expected number`, a lambda passed to `list.map` takes its parameter type from the list, and `list.nope` reports `std.list has no field 'nope'`. `std.table`'s dict parameters are `any`. Other modules' `require`s are `any`, as before.
- `list.min`, `list.max`, `list.find` and `list.index_of` return a nullable type. `list.min(xs) + 1` used to pass `omelette check`, `build` and `run`, and is now an error until the result is checked for `nil` or given a default with `or`.
- A positional constructor written without arguments is a function of its fields, when its `type` is declared in the same file: `list.map([1, 2, 3], Leaf)` builds three `Leaf`s. Its type comes from the declaration, such as `(any) -> Tree`; a generic constructor's variables are `any`, so `list.map([1, 2], Some)` is `[Option(any)]`. A constructor with named fields, a nullary constructor and one declared in another file still build a value when written bare.
- `_` leaves a positional constructor's argument open, as in a call: `Pair(1, _)` is a function of the second field, of type `(number) -> Pair(number)` when `Pair`'s fields are `'a`.
- `x |> Some` builds `Some(x)`, and `x |> Pair(1)` builds `Pair(x, 1)`. Both used to compile to a call on a table, which failed at runtime.
- A call with `_` has a function type: `add(1, _)` is `(number) -> number`. `list.map([1, 2], add(1, _))` used to fail `omelette check` with `argument 2 expects (number) -> any, got number` and now passes.
- The arguments given to a call with `_` are checked, and holes count toward the argument count. `add("x", _)` and `add(1, 2, _)` used to pass `omelette check`, `build` and `run`, and now fail with `argument 1 expects number, got string` and `call expects 2 argument(s), got 3`.
- A pipe into a call with `_` puts the piped value first and leaves the hole open: `xs |> list.map(_, f)` is `list.map(xs, _, f)`. It used to pass `omelette check` and return a function; it now fails with `call expects 2 argument(s), got 3 (the piped value is argument 1)`.
- Names starting with `__` are reserved, and a program that binds or uses one, such as `let __p1 = 5`, is a syntax error. The compiler uses such names for its own locals, and a program's `__p1` could be captured by the function made for a hole. Field names, such as `r.__a`, may still start with `__`.
- A pipe into a constructor with named fields, such as `1 |> Circle { radius = 1 }`, is a syntax error. It used to pass `omelette check` and compile to Lua that failed to load.
- Giving an argument to a constructor with no fields, as in `Origin(1)` or `1 |> Origin`, reports `constructor 'Origin' takes no arguments` instead of `takes named fields, not positional arguments`.
- `if` branches or `match` arms that are functions with the same number of parameters join one parameter at a time: `(number) -> number` and `(string) -> string` give `(any) -> any`. They used to give `any`, so calling the result with the wrong number of arguments passed `omelette check` (#64).
- Joining an empty list with a typed one no longer depends on the order: `if c then [] else [1]` is `[number]`, as `if c then [1] else []` already was. It used to be `[any]`. The same holds inside lists and record fields (#68).
- A nullable list or record can't be used in a record update, a destructuring `let` or a generator until it's checked for `nil`, the same as for field access. With `p: { x: number }?`, `{ p with x = 2 }` reports `record update expects { x: number }, got { x: number }?`. These used to pass `omelette check` and give `any` (#66).
- Reading a field of a list, such as `xs.y` with `xs: [number]`, reports `[number] has no field 'y'`. It used to pass `omelette check` and give `any` (#69).
- A `type` declaration named `number`, `string`, `boolean` or `any` reports `'number' is a built-in type`. It used to be accepted, but its name couldn't be used, since the annotation `number` still meant the built-in type (#70).
- A second `type` declaration with the same name reports `type 'A' declared twice`, and is otherwise ignored. The two used to merge silently, so `A` had the constructors of both (#71).
- A list or record literal checked against an expected type has each element or field checked against its part of that type, and a wrong one is reported where it is. This applies to annotations (including `T?`), parameters, return types, constructor fields, the fields of an enclosing record literal and a lambda's body. `let n: [string] = ["a", 2]` reports `element 2 is number, declared string`. As an argument, the message names it: `f([1, "x"])`, with `f (xs: [number])`, reports `element 2 of argument 1 is string, expected number`. A literal with elements of unlike types, such as `let n: [[number]] = [[1], ["x"]]`, used to pass `omelette check`, since its elements joined to `any`. A record literal with a wrong field, such as `let r: { x: number } = { x = "a" }`, now reports `field 'x' is string, declared number` instead of `'r' is declared { x: number } but assigned { x: string }` (#77).
- A lambda passed as an argument has its body checked against the parameter's return type: with `g (h: (number) -> number)`, `g(fn x -> if c then 1 else "a")` reports `else branch is string, expected number`. It used to pass `omelette check`, since the branches joined to `any`.
- A test for `nil` narrows through `and`, `or` and `not`: `p ~= nil and p.x`, `p == nil or p.x > 0` and `if not (p == nil) then p.x else 0` pass `omelette check`. They used to report `field access expects { x: number }, got { x: number }?`.
- Reading a field of a value known to be `nil` reports `nil has no field 'x'`. With `p: { x: number }?`, `p ~= nil or p.x` reports it, since `p` is `nil` on the right of the `or`. It used to pass `omelette check` and fail at runtime.
- `list.contains` and `list.index_of` take `nil` as the value: `list.contains([1], nil)` used to fail `omelette check` with `argument 2 expects number, got nil`, and now passes. A value of another type is still an error, now worded `argument 2 expects number?, got string` (#81).
- Errors in a pattern are reported at the pattern: a missing record field at the field's name, and a wrong or wrong-arity constructor pattern at that pattern. They used to be reported at the whole `match` or destructuring `let`, so several arms' errors shared one position. A constructor pattern of another type, such as `| A { n } ->` on a `B`, is reported once, as `constructor pattern 'A' expects A, got B`; it used to also report its shape, such as `takes positional arguments, not named fields` (#67).
- A constructor pattern on a value of another type prints a generic expected type with its variables: `constructor pattern 'Rec' expects Rec('a), got Option(number)`. It used to print `Rec` (#76).
- An argument error prints a type variable no argument has set by its name: `mp([1], fn a b -> a)`, with `mp (xs: ['a]) (f: ('a) -> 'b)`, reports `argument 2 expects (number) -> 'b, got (any, any) -> any`. It used to print the variable as `any` (#73).
- LSP hover on a generic function used as a value, such as `id` in `ap(1, id)` or `let w = id`, shows its declared type `id : ('a) -> 'a`, as hover at a call does. It used to show `id : (any) -> any` (#74).
- A long-running `omelette lsp` picks up edits to `std/*.egg` on the next check. It used to keep the stdlib types it first read until it restarted (#79).
- **Breaking:** in a `match` on a sum type, a constructor matched only by arms with a `when` guard counts as missing. `match o with | S(v) when v > 0 -> 1 | N -> 0` reports `non-exhaustive match on 'O': missing S (only guarded arms)`. It used to pass `omelette check` and fail at run time with `match: no matching case` when the guard was false. Add an unguarded arm, such as `| S(_) -> …` or `| _ -> …`.
- `omelette check` warns about a `match` arm that the unguarded arms above it already cover, judged together and through nested patterns. With `type O = S(v: O) | N` and `o: O`, in `match o with | S(N) -> 1 | S(S(_)) -> 2 | S(_) -> 3 | N -> 0`, the third arm reports `unreachable arm: earlier arms already match S(_)`. A sum type's constructors, and `true` with `false`, cover a later `_` only where the value is declared to be of that type; for `O?`, `nil` is needed too. List, tuple and record patterns are only flagged after a catch-all or when they repeat an earlier pattern.
- Diagnostics have a severity, error or warning. A warning prints as `warning: … (line, col)`, and the LSP sends it with severity 2. Warnings don't stop `build` or `run`, which print them to stderr and carry on. `omelette check` exits 0 when it finds only warnings, ending with `no type errors, 1 warning`.
- `omelette check --fail-on-warnings` exits 1 when there are warnings.
- `luarocks install omelette` builds the stdlib with the compiler being installed. On a machine with an older omelette rock already installed, the build used to load the installed compiler from the system Lua path, and failed on syntax that version doesn't know, such as the stdlib's type variables.

## [0.3.1]
- `omelette --version` (or `-v`) prints the version.
- Type errors name a function type by its signature, such as `(number) -> number`, instead of `function`.
- Hover text is cut to 12 lines of 120 bytes. Hover on a parameter or pattern variable of unknown type shows `x : any` instead of its declaration line (#50, #52).
- In the outline, a constructor's range covers its fields, not only its name (#51).
- Nesting more than 200 levels deep is reported as a syntax error instead of overflowing the stack; the editor keeps the statements around it (#44).
- An unterminated string's escapes are processed, as in a terminated string (#42).

## [0.3.0]
- `omelette lsp` answers hover, go to definition and document symbols. Hover shows a name's type, or its declaration when the type is `any`; on a constructor or a type name it shows the `type` declaration. Definitions are found within the same file.
- Semantic tokens classify each use of a name by what it refers to: a call of a function is highlighted as a function, a use of a parameter as a parameter.
- `omelette check` now reports type errors inside comprehensions, which it used to skip.
- On a line that ends in CRLF, a comment or a cut-off unterminated string no longer includes the `\r`, so its highlight and error range end at the last visible character (#41).

## [0.2.0]
- `omelette lsp`: a language server over stdio. It sends diagnostics as you type and highlights `.egg` files with semantic tokens. For Neovim, see [omelette.nvim](https://github.com/dennyabraham/omelette.nvim).
- `omelette check` reports every syntax error in a file, not only the first, then the type errors in the statements that parsed.
- Positions: a string that spans several lines is now reported at the line where it starts (it was the line where it ends), and an unterminated string's error points at the line where the string starts.
- A stray non-ASCII character outside a string is reported once, covering the whole character, instead of once per byte. A byte that is not valid UTF-8 is shown as an escape such as `\xff`.

## [0.1.7]
- Installed CLI: the LuaRocks launcher is generated with the rock's Lua module directory baked in (and a portable `lua` shebang instead of `luajit`), so an installed `omelette` resolves its own modules and `std.*` without needing `luarocks path` set in the shell.

## [0.1.6]
First release published to LuaRocks.
- CI: the release/publish job now runs under PUC Lua 5.4 instead of LuaJIT — `luarocks install`/`upload` load the luarocks.org manifest, a giant table that exceeds LuaJIT's per-function constants limit. (The suite/amalgam build run identically; the CI matrix already covers 5.4.)
- Carries the earlier release fixes: `dkjson` installed for `luarocks upload`, the `release` environment attachment, and the destructuring-`let` checker crash fix.

## [0.1.5]
Cut a GitHub Release; the LuaRocks upload still failed (LuaJIT couldn't load the luarocks manifest — fixed in 0.1.6).
- CI: installed `dkjson` for `luarocks upload` (0.1.4 lacked a JSON library).

## [0.1.4]
Cut a GitHub Release but did not publish to LuaRocks (the upload step lacked a JSON library — fixed in 0.1.5).
- Fixed: `omelette check` no longer crashes on destructuring `let` bindings (the checker assumed every `let` has a name).
- Release CI now attaches to the `release` environment (and its allowlist includes `canon`) so the `LUAROCKS_API_KEY` secret is available to the publish step.

(0.1.3 was tagged but never released — its release run was blocked by the environment policy; 0.1.4 supersedes it.)

## [0.1.2]
Maintenance release — no language changes since 0.1.1.
- CI: releases are now cut automatically when `omelette/init.lua`'s version changes (auto-tag → release), alongside the existing manual-tag path.

## [0.1.1]
Maintenance release — no language changes since 0.1.0.
- Version bump so the first LuaRocks-published release can be cut once the repository is public and `LUAROCKS_API_KEY` is set (the v0.1.0 GitHub Release was published while private, so it did not reach LuaRocks).

## [0.1.0]
Initial release of Omelette — a small ML-family language that transpiles to readable Lua 5.1.

### Language
- Lexer, parser, resolver, codegen, compiler, CLI, and REPL.
- Immutable values; output reads like hand-written Lua.
- List comprehensions, `[a to b]` ranges, key/value generators, `xs[i]` indexing, `#xs` length.
- Pattern matching with variable/array/record destructuring and `when` guards.
- `if` and `match` as first-class expressions.
- Sum / variant types (capitalized constructors, `{ __tag = … }` runtime rep) with structural
  exhaustiveness checking, construction validation, and constructor-pattern validation.
- Optional, erased type annotations with an opt-in `omelette check`.

### Standard library
- `std.list`, `std.string`, `std.table` — bundled into the single-file binary, so
  `require("std.*")` resolves from any working directory.

### Tooling & docs
- `omelette run` / `build` / `check`, a `.egg` require-hook, and a single-file distributable binary.
- A runnable guide (`docs/guide.md`) whose every example is compiled and run in CI.
- A static site with a browser playground (runs the real compiler client-side) and syntax highlighting.
