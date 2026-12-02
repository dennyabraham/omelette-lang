# Generic functions

The first of five Generics sub-projects on the roadmap. The others, in order: generic sum types (`type Option('a) = …`), type aliases, typing the stdlib, and constructors as first-class values.

## Intent

Today a function that works on any element type, such as `map`, can only be annotated with `any`, so the checker loses the element type at every call. This sub-project lets a function's annotations name type variables. Each call works out what the variables stand for from its arguments, and the result type carries that through. The later sub-projects build on it: `Option('a)` and typed `std.list` signatures both need type variables.

## Goals

- A type variable is written with a leading quote: `'a`, `'elem`. The user chose this over bare lowercase names, so a misspelled type name such as `numbr` stays `any` as it is today.
- `let map (xs: ['a]) (f: ('a) -> 'b): ['b] = …` declares a generic function. At `map([1, 2], fn x -> x + 1)` the checker works out `'a = number` and `'b = number`, and the call has type `[number]`.
- Inside the function's body a type variable stands for a type the body doesn't know. `x + 1` on an `x: 'a` is an error, and so is returning `1` where `'a` is declared.
- A lambda checked against a function type with the same number of parameters takes its parameter types from that function type. This applies to all code, not only generic calls: a lambda passed as an argument, assigned to an annotated `let`, returned from a function with an annotated return type, or given as a constructor field.
- Hover and error messages print type variables with their quote: `map : (['a], ('a) -> 'b) -> ['b]`.

## Non-goals

- Inferring generic types for unannotated functions. Unannotated parameters and returns stay `any`.
- Type annotations on lambda parameters.
- Explicit type arguments at a call (`map<number>(…)`).
- Constraints on type variables, such as "a type that supports `+`".
- Type variables in sum-type declarations; that is sub-project 2.

## Anti-goals

- Any change to the generated Lua. Types stay erased.
- New errors in code that has no type annotations, apart from what the lambda rule adds where a lambda meets an annotated function type.

## Design

### Syntax

- The lexer reads `'` followed by a name as one type-variable token, holding the name without the quote. A `'` not followed by a letter or `_` is the existing "unexpected character" error. _(My call.)_
- `parse_type` accepts that token anywhere a type name can appear, including with `?` (`'a?`), inside lists, records and function types. The node is `{ kind = "type_var", name = … }` with the same `nullable` flag as a type name.

### Where a type variable may appear

- In a function `let`'s parameter and return annotations, top-level or local. The variables a function's signature names belong to that function.
- In the annotations of a local `let` (function or value) inside that function's body, where it means the enclosing function's variable.
- A local function inside a generic function may name new variables of its own; those belong to the local function. A name the enclosing signature already has means the enclosing one. _(My call.)_
- Anywhere else (a top-level value `let`, a local value `let` whose enclosing functions don't name it, a sum-type field) the checker reports `type variable 'a is not declared by an enclosing function's signature` at the annotation, and treats it as `any`. _(My call; sub-project 2 lifts this for sum-type fields.)_

### Inside the function's body

- A type variable is a type of its own. It fits only itself (and `any`); nothing else fits it. `'a?` is a nullable of it, so the existing nil checks narrow `'a?` to `'a`.
- Error messages name it: `arithmetic '+' expects number, got 'a`, `function 'f' returns number, declared 'a`.
- Two different variables don't fit each other: returning an `'a` where `'b` is declared is an error. This needs its own case in `same`, which today treats any kind it doesn't list as equal.
- Joining a variable with a different type (the two branches of an `if`) gives `any`, as joining any two unlike types does today; `'a` with `nil` gives `'a?`.

### At a call

- A call to a function whose type has its own type variables works out what they stand for, argument by argument in order. _(My call: in order, not all at once.)_
- Each argument's type is matched against its parameter type structurally: a variable in the parameter type that isn't set yet is set to the matching part of the argument type. `['a]` against `[number]` sets `'a = number`; `'a?` against `number?` or `number` sets `'a = number`; `'a?` against `nil` sets nothing.
- An argument of type `any` (or an `any` part) doesn't set a variable. _(My call: so an unannotated first argument doesn't block a later annotated one from deciding.)_
- Once a variable is set, later arguments are checked against the parameter type with that variable filled in. `let pair (x: 'a) (y: 'a) = …` called as `pair(1, "x")` reports `argument 2 expects number, got string`. _(My call: the first argument decides; no joining of types.)_
- A lambda argument is checked against its parameter type with the variables set so far filled in; parameters whose type is still an unset variable get `any`. The lambda's body type then sets variables in the return type. In `map(xs, fn x -> x .. "!")` with `xs: [number]`, `x` is `number` and the `..` is reported.
- The call's type is the return type with the variables filled in. A variable nothing set becomes `any`. No type variable from the callee ever appears in the caller's types.
- An argument is checked against its parameter type with set variables filled in and unset ones read as `any`. So passing `3` where `['a]` is expected is still an error (`argument 1 expects [any], got number`). _(My call.)_
- A plain `'a` may be set to a nullable type: `'a` against `number?` sets `'a = number?`. Filling `'a?` with `'a = number?` gives `number?`, not a double nullable. _(My call.)_
- A lambda argument whose body type doesn't fit an already-set return variable is reported the way any argument mismatch is, at the lambda: `argument 3 expects (number, number) -> number, got (number, number) -> string`. _(My call; it reuses the existing argument message.)_
- `xs |> map(f)` is checked as the call `map(xs, f)`, as it is today, so pipes get the same working out of variables. _(Answered by the code: the checker already treats a pipe as a call with the left side first.)_
- Calls with `_` holes keep their current checking: arguments aren't checked, and the result is the return type with every callee variable replaced by `any`. _(My call.)_
- Calling a function that is itself a parameter (`f` inside `map`) does not work anything out: `f`'s type uses the enclosing function's variables, which are fixed inside the body, so `f(x)` needs `x: 'a`.
- A recursive call to a generic function inside its own body works out its variables afresh, like any other call.
- A callee's variable may be set to the caller's own fixed variable. Inside `let f (xs: ['a]) = map(xs, g)`, `map`'s `'a` is set to `f`'s `'a`. The two are different variables even when their names match, so the type rep has to tell a variable a call is working out apart from one fixed by an enclosing function.

### A generic function used as a value

- Where a generic function is used other than by calling it directly (`let g = map`, `list.map(xs, id)`), its type variables become `any`. _(My call; keeps the rule simple and the later stdlib work doesn't need more.)_

### Lambda parameter types

- When a lambda is checked against a function type with the same number of parameters, each lambda parameter is declared with the corresponding parameter type. With a different count, the lambda is checked as today.
- This applies wherever the checker already checks a value against an expected type: call arguments, annotated `let` values, annotated return values (including through `if`/`match` branches), and constructor fields.

### Editor support

- Semantic tokens mark a type-variable token as `type`. _(My call; the legend has no type-parameter entry and adding one isn't needed.)_
- Go to definition on a type variable does nothing. _(My call.)_
- omelette.nvim's syntax file has no rule that `'` breaks, so it needs no change.

## Constraints

- The checker stays optional and erased; codegen ignores type nodes as it does today.
- Tests run under both `luajit spec/run.lua` and `lua spec/run.lua`.
- `luajit bin/omelette check std/*.egg` stays clean.
- Docs: `docs/guide.md` gets a generic-functions section, `CHANGELOG.md` `[Unreleased]` gets entries (including that lambdas against annotated function types now get parameter types, which can report new errors), and `docs/ROADMAP.md` marks generic functions done under the Generics entry.

## Left to the builder

- The type rep for a variable and how a function type records the variables it owns.
- How the substitution is stored and applied.
- Exact wording of messages not quoted above, following the existing message style.
