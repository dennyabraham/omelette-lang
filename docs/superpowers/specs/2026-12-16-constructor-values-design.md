# Constructors as function values

The last of the five Generics sub-projects. Generic functions shipped in PR #75, generic sum types in PR #78 and the typed stdlib in PR #82. Type aliases moved to the roadmap's Later section.

## Intent

A positional constructor can be built only by calling it in place: `Some(1)`. Written bare, as in `list.map([1, 2], Some)`, it is read as a nullary constructor and compiles to `{ __tag = "Some" }`. `omelette check` reports `constructor 'Some' takes positional arguments, not named fields`, and with `--no-check` the program fails inside `list.map` with `attempt to call upvalue 'f' (a table value)`. This sub-project makes a bare positional constructor a function, allows `_` holes in a constructor's arguments, and gives both a function type in the checker.

## Goals

- A bare positional constructor declared in the same file with one or more fields is a function of that many arguments: `list.map([1, 2, 3], Leaf)`.
- `Pair(1, _)` is a function of the remaining arguments, as `add(1, _)` is.
- As values, both have function types in the checker, built from the declaration.
- `x |> Some` builds `Some(x)`.

## Non-goals

- Named-field constructors as functions. A bare `Circle` of `Circle { radius }` keeps today's error: named fields have no argument order. Holes in named fields, `Circle { radius = _ }`, are not supported.
- Constructors whose `type` is not declared in the same file. A bare undeclared `Foo` builds `{ __tag = "Foo" }`, as today. The checker reports nothing for it, as today.
- Working out a generic constructor's variables when it is passed as an argument. `list.map([1, 2], Some)` is `[Option(any)]`, by the existing rule for a generic function used as a value. That rule applies equally to `list.map(xs, id)` and belongs in its own roadmap item.
- The REPL. It doesn't accept `type` declarations today: a `type` line is wrapped as an expression and fails to parse.

## Anti-goals

- Generated Lua for a `type` declaration. Declarations stay erased; a program that doesn't use a constructor as a value compiles to the same Lua as today.
- A runtime library or helper function.

## Design

### Which constructors are functions

- A constructor written without `(` or `{` after it, whose declaration in the same file is positional with one or more fields: `Some(value: 'a)`, `Leaf(n)`, `Node(l, r)`.
- A nullary constructor, `None`, and one declared with empty parentheses, `Z()`, stay values.
- `type` declarations are top level only, so the set is known from the program before code generation. A declaration later in the file counts, as for other top-level names.
- The parser marks a constructor written bare, so later passes can tell `Some` from `Some {}`. _(My call: `Some {}` keeps its meaning, an empty named-field construction.)_

### Generated Lua

A bare constructor of arity n compiles to an inline function at the place it is used:

```lua
(function(a1) return { __tag = "Leaf", a1 } end)
```

_(User's choice over one function per constructor emitted at the declaration.)_ The parameter names must not collide with names in the program; the builder picks the scheme, as `__p1` is used for holes today.

### Holes

- The parser accepts `_` in a positional constructor's arguments, as it does in a call's. Today `P(1, _)` is a syntax error, `unexpected token '_'`.
- `Pair(1, _)` compiles to a function of the hole positions, in order, like a call with holes: `(function(__p1) return { __tag = "Pair", 1, __p1 } end)`.
- The checker's arity check counts holes as arguments: `Pair(_)` on a two-field `Pair` reports `constructor 'Pair' expects 2 arguments, got 1`.

### Pipes

- `x |> Some` builds `Some(x)`. Today it compiles to calling a table.
- `x |> Pair(1)` builds `Pair(x, 1)`, as `x |> f(1)` calls `f(x, 1)`. _(My call: the same rule as a call.)_
- With holes, the left side is prepended and the holes follow the hole rule: `x |> Pair(_, 1)` is `Pair(x, _, 1)`, as `x |> f(_, 1)` is `f(x, _, 1)` today. _(My call: the pipe doesn't fill a hole.)_
- A constructor on a pipe's right side is a constructor node, not a call, so the pipe's code generation and its checker case each need a branch for it.
- The checker checks both as the construction they build. _(My call: the generated Lua may also be the direct construction, without a function.)_

### Types

- A bare constructor has the function type from its declaration: `Some : ('a) -> Option('a)`, `Leaf : (any) -> Tree` for an untyped field, `Node : (any, any) -> Tree`.
- Used as a value, its type variables become `any`, as for a generic function's name: `list.map([1, 2], Some)` is `[Option(any)]`, and `let s = Some` gives `s : (any) -> Option(any)`.
- `Some(1)` and other direct constructions check as today.
- `Pair(1, _)` has a function type: its parameters are the hole positions' field types, and its result is the sum type, with variables filled from the arguments that are given. With `type Pair('a) = Pair(x: 'a, y: 'a)`, `Pair(1, _)` is `(number) -> Pair(number)`. Given arguments are checked against their fields, as today.

### Partial application of functions

The checker types a call with holes as the function's result, not as a function. Today:

```egg
let add (x: number) (y: number): number = x + y
print(list.map([1, 2], add(1, _))[1])
```

reports `argument 2 expects (number) -> any, got number`, and `run` refuses the program. Constructor holes would inherit the problem, so this sub-project fixes it for calls too, by the same rule as `Pair(1, _)` above. _(My call: found while writing this spec; the fix is shared with constructor holes.)_

- `add(1, _)` is `(number) -> number`: its parameters are the hole positions' parameter types, and its result is the function's result.
- Given arguments are checked against their parameters, and holes count toward the argument count. _(User's choice.)_ Today a hole turns off both checks, so these pass `check` and now fail it, and `build` and `run` with it:
  - `add("x", _)` reports `argument 1 expects number, got string`.
  - `add(1, 2, _)` reports `call expects 2 argument(s), got 3`.
- A generic function's variables are worked out from the given arguments; a variable they don't decide becomes `any`. `list.map(_, fn x -> x)` is `([any]) -> [any]`. _(My call: the rule for constructors above.)_
- A call with holes whose function type is unknown (`any`) stays `any`, as today.

### Where this shows up

`omelette check`, `build` and `run`, and the language server (diagnostics, hover on a bare constructor shows its function type). Semantic tokens keep classifying a bare constructor as a constructor.

## Docs and site

- **Guide.** In the Sum types section, an example that passes a positional constructor to `list.map` and one with a hole, with output. The site's guide is built from `docs/guide.md`.
- **Changelog.** Unreleased entries: constructors as values, holes in constructors, pipes into constructors, and partial application checked as a function, listing both the programs that failed `check` and now pass and those that passed and now fail.
- **Roadmap.** The Generics entry leaves Soon; the Shipped Types entry gains a sentence. Later keeps working out a generic function's variables when it is passed as an argument, as a new entry.

## Left to the builder

- How the parser marks a bare constructor, and where the set of declared positional constructors is built for code generation.
- Generated parameter names.
- Whether `x |> Some` emits a direct construction or calls the function.
