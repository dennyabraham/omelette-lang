# Checker fixes: nine deferred correctness issues

## Abstract

This branch fixes eight of the nine open `deferred` issues about type-checker correctness: #64, #66, #68, #69, #70, #71, #77 and #81. The ninth, #80, is closed as intended behavior. Each fix is small and stands alone. Most of them make the checker report something it lets pass today. Two loosen it: #81, and #68 in one case.

## Contents

- [Intent](#intent)
- [Fixes](#fixes)
- [Closed without a change](#closed-without-a-change)
- [Non-goals](#non-goals)
- [Constraints](#constraints)
- [Docs](#docs)
- [Left to the builder](#left-to-the-builder)

## Intent

These issues came from the final reviews of the nullable, collection, sum-type, generic and typed-stdlib branches. In most of them the checker gives `any` and reports nothing where a person would expect an error. In #81 it rejects a valid program. The user chose to clear them before more feature work. Or-patterns and as-patterns are dropped from the roadmap's Soon section.

## Fixes

**#66: nullable collections in record update, destructuring and generators.** With `p: { x: number }?` and `xs: [number]?`, these are errors until the value is checked for `nil`, the same way `p.x` is today. The messages follow the existing `field access expects { x: number }, got { x: number }?`:
- `{ p with x = 2 }` reports `record update expects { x: number }, got { x: number }?`.
- `let { x } = p` reports `pattern expects { x: number }, got { x: number }?`. `let [a] = xs` reports `pattern expects [number], got [number]?`.
- `[ y | y <- xs ]` reports `generator expects [number], got [number]?`.

After the error, the result is `any`, as it is for field access. This applies to a destructuring `let` only. A `match` keeps its current handling of nullable subjects, because a `nil` arm before a record arm is valid there.

**#64: joining function types.** When two branches or arms are function types with the same number of parameters, they join one position at a time: each parameter and the return type are joined with the existing `join`. With `inc: (number) -> number` and `up: (string) -> string`, `match c with | true -> inc | false -> up` is `(any) -> any`. Then `r("s")` passes, and `r(1, 2)` reports `call expects 1 argument(s), got 2`. Function types with different parameter counts still join to `any`.

**#68: order-independent list joins.** Inside a list, an `any` element type takes the other side's element type, the way a generic sum type's `any` argument already does. `if c then [] else [1]` and `if c then [1] else []` are both `[number]`. This applies wherever two list types are joined, at any depth and inside record fields and function types: `[[]]` joined with `[[1]]` is `[[number]]`, and `{ a = [] }` joined with `{ a = [1] }` is `{ a: [number] }`. In `join`, the list case comes before the `same` shortcut, which today returns the first side when the other contains `any`. A top-level `any` still joins to `any`. The change loosens one case: `if c then [1] else ys`, with `ys: [any]`, becomes `[number]`. That case passes `check` today and still does.

**#69: field access on a list.** `xs.y` with `xs: [number]` reports `[number] has no field 'y'` and is `any`. This matches the record error. A nullable list keeps its existing `field access expects [number], got [number]?`.

**#70: a type named like a built-in.** `type number = N { v: number }` reports `'number' is a built-in type`, at the name. The built-in names are `number`, `string`, `boolean` and `any`. `nil` is a keyword and can't be parsed as a type name.

**#71: a type declared twice.** A second `type A = …` in the same file reports `type 'A' declared twice`, at the second declaration's name. The existing error for a constructor declared twice is the model. The first declaration wins. The second is otherwise ignored: its constructors aren't registered, so a pasted duplicate gives one error, not an extra `constructor 'X' declared twice` for each constructor.

**#77: list literals against an expected list type.** When a list literal is checked against an expected `[T]`, from an annotation, a parameter, a return type or a constructor field, each element is checked against `T`. A wrong element is reported at the element, in the form branch errors already use:
- `let n: [Option(number)] = [Some(1), Some("x")]` reports `element 2 is Option(string), declared Option(number)`.
- `let n: [[number]] = [[1], ["x"]]` reports at the innermost element: `element 1 is string, declared number`.
- As a call argument, the expected part reads `argument 1 expects`, as it does for branches.

A literal with an element error reports no second error for the whole literal.

**#81: nil as the value in list.contains and list.index_of.** In `std/list.egg`, the value parameter of both functions changes from `'a` to `'a?`. `list.contains([1], nil)` passes. `list.contains([1, 2], "x")` still reports `argument 2 expects number?, got string`, because `'a` is set from the list. With a list of `number?`, `nil` and `1` both pass. I tried all of these against the current checker, with a function of the same signature, and it needs no change.

## Closed without a change

**#80: `string.join` rejects a list of numbers.** The checker already rejects numbers in `..` with `'..' expects string, got number`, and `join` taking `[string]` matches that. Accepting numbers would need a string-or-number type, which is outside this cleanup. The issue is closed with a comment saying so when the PR opens.

## Non-goals

- Message and position issues #67, #73 and #76. They are the next branch.
- LSP issues #74 and #79.
- Or-patterns and as-patterns.
- A union type or a string-or-number type.
- Nullable handling inside `match` patterns.

## Constraints

- The suite passes on LuaJIT and Lua 5.4 (`luajit spec/run.lua`, `lua spec/run.lua`).
- `luajit bin/omelette check std/*.egg` reports no type errors, and the guide's examples and the site build still pass.
- Type errors only; no change to generated Lua.
- Each fix gets a test that fails before the change.

## Docs

- `CHANGELOG.md`: one Unreleased entry per fix, giving what used to happen and what happens now, with the issue number.
- `docs/ROADMAP.md`:
  - Move "Pattern-matching extras" from Soon to Later.
  - Remove the tree-sitter entry's "after … or/as-patterns" condition.
  - Update the Last updated line.
- The guide changes only if one of its examples is affected.

## Left to the builder

- Where each check sits in `omelette/typecheck.lua`.
- How the list-literal element check fits into `check_against`.
