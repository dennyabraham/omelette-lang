# The Omelette Guide

Omelette is a small ML that compiles to plain Lua 5.1. Every ` ```egg ` example
below is compiled and run by the test suite (`spec/doc_guide_spec.lua`), so the
guide can't drift from the language.

Work with `.egg` files through the CLI:

- `omelette run file.egg` — compile and execute.
- `omelette build file.egg` — compile to Lua and print or write it.
- `omelette check file.egg` — type-check and report diagnostics.
- `omelette --version` — print the version.

## Values and bindings

`let` binds a name to a value. Names are immutable; once bound, a name can't be
reassigned. `pub let` exports the binding from its module.

```egg
let name = "Ada"
pub let greeting = "Hello, " .. name
print(greeting)
```
```output
Hello, Ada
```

## Functions and partial application

Parameters follow the name by juxtaposition — no `fn` keyword, no commas. Calls
take parens. An `_` hole leaves that argument open and yields a partially
applied function.

```egg
let add x y = x + y
let inc = add(1, _)
print(inc(4))
```
```output
5
```

## Pipes

`|>` feeds its left side as the first argument of the call on its right. It
doesn't fill an `_` hole: `xs |> list.map(_, f)` is `list.map(xs, _, f)`.

```egg
let list = require("std.list")
print([1, 2, 3] |> list.sum)
```
```output
6
```

## Control flow

`if`/`then`/`else` is an expression, not a statement. It always yields a value.

```egg
print(if 3 > 2 then "yes" else "no")
```
```output
yes
```

## Pattern matching

`match` dispatches on a value's shape: literals, variable binds, array patterns
`[a, b]`, record patterns `{ x, y }`, and `when` guards.

```egg
let describe pt =
  match pt with
  | { x, y } when x == y -> "diagonal"
  | { x, y } when x == 0 -> "on y-axis"
  | { x, y }             -> "off-axis"
print(describe({ x = 1, y = 1 }))
```
```output
diagonal
```

Copy a record with some fields changed — the original is untouched:

```egg
let p = { x = 1, y = 2 }
print({ p with y = 9 }.y)
```
```output
9
```

A `let` binding can destructure a record, array, or tuple directly:

```egg
let { x, y } = { x = 3, y = 4 }
print(x * y)
```
```output
12
```

Arrays and tuples bind positionally:

```egg
let [first, second] = [10, 20]
let (label, total)  = ("area", first * second)
print(label)
print(total)
```
```output
area
200
```

Array patterns discriminate by length:

```egg
let sum_first_two v =
  match v with
  | [a]    -> a
  | [a, b] -> a + b
  | _      -> 0
print(sum_first_two([3, 4]))
```
```output
7
```

Parentheses with commas make a tuple, matched positionally:

```egg
let minmax a b = if a < b then (a, b) else (b, a)
print(match minmax(5, 2) with | (lo, hi) -> hi - lo)
```
```output
3
```

Number patterns can be negative:

```egg
let sign n =
  match n with
  | -1 -> "neg one"
  | 0  -> "zero"
  | _  -> "other"
print(sign(-1))
```
```output
neg one
```

## Comprehensions and ranges

`[a to b]` builds an inclusive range. List comprehensions read
`[ f(x) | x <- xs ]`; dict comprehensions, `{ k => v | k, v <- d }`.

```egg
let list = require("std.list")
print(list.length([ x * x | x <- [1 to 3] ]))
```
```output
3
```

A comprehension can filter with a trailing condition:

```egg
let list = require("std.list")
print(list.sum([ x | x <- [1 to 10], x > 5 ]))
```
```output
40
```

A dict comprehension builds a table from `key, value` pairs:

```egg
let doubled = { k => v * 2 | k, v <- { a = 1, b = 2 } }
print(doubled.a + doubled.b)
```
```output
6
```

## Sum types

`type` declares a tagged union of constructors. A constructor carries either **named
fields** — `Circle { radius }`, built with `Circle { radius = 5 }` — or **positional
arguments** — `Some(a)`, built with `Some(3)` — or nothing at all (nullary). `match`
dispatches on the constructor.

```egg
type Option = | Some { value } | None
let unwrap opt fallback =
  match opt with
  | Some { value } -> value
  | None           -> fallback
print(unwrap(Some { value = 42 }, 0))
```
```output
42
```

Constructors can be nullary; `match` dispatches on the tag. A field can have a type,
written as in a record type; a field without one can hold anything:

```egg
type Shape = | Circle { radius: number } | Rect { width: number, height: number } | Origin
let area s =
  match s with
  | Circle { radius }      -> 3 * radius * radius
  | Rect { width, height } -> width * height
  | Origin                 -> 0
print(area(Circle { radius = 2 }) + area(Origin))
```
```output
12
```

Building a value checks each typed field:

```egg
type Shape = | Circle { radius: number } | Origin
let c = Circle { radius = "big" }
```
```error
field 'radius' of 'Circle' expects number, got string
```

Positional constructors carry their payload by position — a natural fit for shapes like a tree:

```egg
type Tree = Leaf(n) | Node(l, r)
let sum t =
  match t with
  | Leaf(n)    -> n
  | Node(l, r) -> sum(l) + sum(r)
print(sum(Node(Leaf(1), Node(Leaf(2), Leaf(3)))))
```
```output
6
```

A positional constructor written without arguments is a function of its fields, so it
can be passed where a function is expected:

```egg
let list = require("std.list")
type Tree = Leaf(n) | Node(l, r)
let leaves = list.map([1, 2, 3], Leaf)
print(match leaves[3] with | Leaf(n) -> n | Node(l, r) -> 0)
```
```output
3
```

`_` leaves a constructor's argument open, as in a call:

```egg
type Pair = Pair(a, b)
let with_one = Pair(1, _)
print(match with_one(2) with | Pair(a, b) -> a + b)
```
```output
3
```

## Optional typing and exhaustiveness

Annotate values and signatures with `:`. `omelette check` checks the
annotations; the compiled Lua erases them.

```egg
let add (x: number) (y: number): number = x + y
print(add(2, 3))
```
```output
5
```

A mismatched annotation is a type error:

```egg
let x: number = "hi"
```
```error
'x' is declared number but assigned string
```

Each branch of an `if` or `match` is checked against the declared type:

```egg
let sign (x: number): number = if x > 0 then 1 else "negative"
```
```error
else branch is string, declared number
```

`T?` is a `T` or `nil`. It can't be used as a `T` until it's checked for `nil`, with
`== nil`, `~= nil` or a `match` with a `nil` arm. The check also holds on the right
of `and`, as in `x ~= nil and x > 0`, and its opposite on the right of `or`. `x or d`
is a `T` when `d` is.

```egg
let next (x: number?): number = if x == nil then 0 else x + 1
print(next(nil))
print(next(2))
```
```output
0
3
```

```egg
let bump (x: number?) = x + 1
```
```error
arithmetic '+' expects number, got number?
```

`[T]` is a list of `T`s, and `{ x: T, y: U }` is a record with those fields. A record
can have more fields than its type names. `xs[i]` and `r.x` have the element and field
types.

```egg
let total (xs: [number]) = xs[1] + xs[2]
let label (p: { name: string }) = "point " .. p.name
print(total([3, 4]))
print(label({ name = "a", x = 1 }))
```
```output
7
point a
```

Reading a field the record doesn't have is an error:

```egg
let p = { x = 1 }
print(p.y)
```
```error
{ x: number } has no field 'y'
```

A name with a leading quote, such as `'a`, is a type variable. A function whose
signature names one works on any type, and each call works out what the variable
stands for from the arguments:

```egg
let map (xs: ['a]) (f: ('a) -> 'b): ['b] = [ f(x) | x <- xs ]
let lengths = map(["a", "bb"], fn s -> #s)
print(lengths[2])
```
```output
2
```

Here `lengths` is a `[number]`. Inside the function, `'a` is a type it doesn't know, so
it can't be used as a number:

```egg
let first_plus_one (xs: ['a]) = xs[1] + 1
```
```error
arithmetic '+' expects number, got 'a
```

A lambda passed where a function type is expected takes its parameter types from that
type: in `map([1, 2], fn x -> x .. "!")`, `x` is a `number`, and the `..` is an error.

A sum type can name type variables too, after its name. An annotation gives them, as in
`Option(number)`; a generic type's name always needs its arguments. Building a value
works the variables out from its fields, so `Some(1)` is an `Option(number)`, and a
`match` binds the fields with those types:

```egg
type Option('a) = Some(value: 'a) | None
let unwrap (o: Option('a)) (d: 'a): 'a =
  match o with
  | Some(value) -> value
  | None        -> d
print(unwrap(Some(5), 0) + unwrap(None, 1))
```
```output
6
```

```egg
type Option('a) = Some(value: 'a) | None
let o: Option(number) = Some("x")
```
```error
argument 1 of 'Some' expects number, got string
```

A sum type's name is a type: `let area (s: Shape)` accepts a value built with one of
`Shape`'s constructors, and rejects a number or a value of another sum type.

On a declared sum type, `match` must cover every constructor. Miss one and the
checker names it:

```egg
type Shape = | Circle { radius } | Origin
let area s = match s with | Circle { radius } -> radius
```
```error
non-exhaustive match on 'Shape': missing Origin
```

An arm with a `when` guard doesn't cover its constructor, because the guard can be
false. Add an unguarded arm for it, such as `| Circle { radius } -> 0` or `| _ -> 0`:

```egg
type Shape = | Circle { radius } | Origin
let area s = match s with | Circle { radius } when radius > 0 -> radius | Origin -> 0
```
```error
non-exhaustive match on 'Shape': missing Circle (only guarded arms)
```

An arm that the arms above it already cover can never run, and the checker warns
about it. Here `s` is declared a `Shape`, so `Circle` and `Origin` cover every value;
without the annotation, `s` could be `nil` or anything else, and `_` would catch it:

```egg
type Shape = | Circle { radius } | Origin
let area (s: Shape) = match s with | Circle { radius } -> radius | Origin -> 0 | _ -> 1
```
```warning
unreachable arm: earlier arms already match _
```

A warning doesn't stop `build` or `run`. `omelette check --fail-on-warnings` exits
with an error when there is one.

## Standard library tour

`require` loads a stdlib module by dotted path. `std.list`, `std.string`, and
`std.table` hold the common immutable operations. Each takes its collection
first: `list.map(xs, f)`, `list.sum(xs)`.

```egg
let list = require("std.list")
let str = require("std.string")
let tbl = require("std.table")
print(list.sum([1, 2, 3]))
print(str.upper("hi"))
print(tbl.size({ a = 1, b = 2 }))
```
```output
6
HI
2
```

The checker knows the stdlib's types, such as `map(xs: ['a], f: ('a) -> 'b): ['b]` and
`split(s: string, sep: string): [string]`, and checks calls through a `require`d
module. `min`, `max`, `find` and `index_of` return `nil` when there is nothing to
return, so their results are nullable:

```egg
let list = require("std.list")
let lowest = list.min([3, 1]) + 1
```
```error
arithmetic '+' expects number, got number?
```

`or` gives a value for the `nil` case:

```egg
let list = require("std.list")
print((list.min([3, 1]) or 0) + 1)
```
```output
2
```

`std.table` works on dicts, which have no type of their own, so its dict parameters
are `any`.

The full set (each takes its collection first, returns a new value):

**`std.list`** — 26 functions.
- access: `length(xs)` `is_empty(xs)` `first(xs)` `last(xs)` `get(xs, i)`
- transform: `map(xs, f)` `filter(xs, pred)` `reduce(xs, f, init)` `each(xs, f)`
- reorder: `reverse(xs)` `sort(xs)` `sort_by(xs, cmp)`
- slice: `take(xs, n)` `drop(xs, n)` `concat(a, b)` `range(a, b)`
- fold: `sum(xs)` `product(xs)` `min(xs)` `max(xs)`
- search: `all(xs, pred)` `any(xs, pred)` `count(xs, pred)` `find(xs, pred)` `contains(xs, v)` `index_of(xs, v)`

**`std.string`** — 11 functions.
- `length(s)` `upper(s)` `lower(s)` `trim(s)` `rep(s, n)`
- test: `starts_with(s, prefix)` `ends_with(s, suffix)` `contains(s, sub)`
- build: `join(xs, sep)` `split(s, sep)` `replace(s, old, new)`

**`std.table`** — 6 functions, over dicts.
- `keys(d)` `values(d)` `size(d)` `get(d, k)` `has(d, k)` `merge(a, b)`
- `merge` prefers `b` on shared keys.

```egg
let list = require("std.list")
let evens = list.filter([1, 2, 3, 4, 5, 6], fn x -> x % 2 == 0)
print(list.sum(evens))
```
```output
12
```

## Lua interop

Omelette compiles straight to Lua, so it calls Lua globals directly: `print`,
`string.*`, `table.*`, anything in scope. `lua "..."` splices raw Lua source as
an expression when you need an escape hatch.

```egg
print(string.upper("interop"))
print(lua "1 + 1")
```
```output
INTEROP
2
```

## Editor support

`omelette lsp` runs a language server on stdin and stdout. It reports syntax and
type errors as you type, and highlights the file with semantic tokens: keywords,
strings, numbers, comments, operators, types, constructors, functions, parameters,
fields and variables. After a syntax error it continues at the next top-level `let`,
`pub` or `type` in column 1, so the rest of the file is still checked.

The server also answers hover (a name's type, or its declaration), go to definition,
and an outline of the file's top-level `let`s and `type`s. Definitions are found within
the same file; a name from another module or a Lua global has none.

For Neovim 0.11 or later, install
[omelette.nvim](https://github.com/dennyabraham/omelette.nvim). It sets the file type
for `.egg` files and starts the server.
