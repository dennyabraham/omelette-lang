# Omelette — Sum-Type Field Types Design

**Date:** 2026-12-01
**Status:** Draft design, pre-implementation
**Part of:** optional typing cycle 2, sub-project 4 (after collection types; the last item
of cycle 2).

## Abstract

A sum type's name becomes a type, and its constructors' fields can have types. With
`type Shape = Circle { radius: number } | Origin`, the value `Circle { radius = 1 }` has
type `Shape`, an annotation `s: Shape` rejects a number or an `Option`, building a
`Circle` checks `radius` against `number`, and `| Circle { radius } -> …` binds `radius`
as a `number`. Positional fields take a name and a type: `Node(l: Tree, r: Tree)`.

Fields without a type stay `any`, so existing declarations keep working. Some code that
passes `omelette check` today will start failing, in two ways. A value annotated with a
sum type's name is checked, so `let s: Shape = 3` is an error. And a constructor
expression has its sum type even in unannotated code, so passing `Circle { radius = 1 }`
where a `number` is declared is an error. Nothing changes at runtime; annotations are
erased, as now.

A constructor is not a type. There is no way to declare that a function takes only a
`Circle`, and no subtyping between sum types.

## Contents

- [Syntax](#syntax)
- [The sum type](#the-sum-type)
- [Building a value](#building-a-value)
- [Patterns](#patterns)
- [Errors](#errors)
- [Editor data](#editor-data)
- [Non-goals](#non-goals)
- [Docs and roadmap](#docs-and-roadmap)
- [Tests](#tests)

## Syntax

- A named field can take a type after `:`, as in a record type:
  `Circle { radius: number }`, `Rect { width: number, height: number }`.
- A positional field can take a type the same way, after its name:
  `Node(l: Tree, r: Tree)`, `Some(value: number)`.
- Any type can follow the `:`, including `T?`, `[T]`, a record type, a function type and
  a sum type's name.
- Typed and untyped fields can be mixed in one constructor: `Pair { key: string, value }`.
  An untyped field has type `any`. _(My call.)_
- A field type may name any sum type declared at the top level of the file, including
  its own type and one declared later: `type Tree = Leaf(n: number) | Node(l: Tree, r: Tree)`.
- In the syntax tree, a variant's existing `fields` list (named) and `arity` (positional)
  keep their current shape; the field types, and the positional field names, are added
  alongside them. Code generation and the outline need no change. The separate editor
  repositories (omelette.nvim, omelette-lsp, omelette-editor-parsing) are not changed.
  _(My call.)_

## The sum type

- A sum type's name in an annotation is that type: `let area (s: Shape) = …`,
  `[Shape]`, `{ s: Shape }`, `Shape?`, `(Shape) -> number`. Today it is `any`.
- A type name that isn't `number`, `string`, `boolean`, `nil`, `any` or a sum type
  declared at the top level of the file stays `any`, with no error, as now. This
  includes type names from other modules. _(My call.)_
- **What fits:** a `Shape` fits only `Shape`, `Shape?` and `any`. Two sum types never fit
  each other. A sum type and a record type don't fit each other, even though sum values
  are tables at runtime. `any` fits `Shape`, as it fits everything.
- **Combining branches:** two `Shape`s give `Shape`; `Shape` and `nil` give `Shape?`;
  `Shape` and anything else gives `any`, by the existing rule.
- **Field access and update:** `s.radius` on a `Shape` stays `any` with no error, since
  the checker can't tell which constructor `s` holds outside a `match`. `{ s with
  radius = 2 }` on a `Shape` stays `any`. Indexing a `Shape` stays `any`. _(My call.)_
- **Nil checks:** `Shape?` narrows on `== nil`, `~= nil` and a `nil` arm like any `T?`.
- Errors and hover print a sum type by its name: `Shape`, `Shape?`, `[Shape]`.

## Building a value

- `Circle { radius = 1 }`, `Some(3)` and a nullary `Origin` have the type that declares
  the constructor. A constructor that isn't declared in the file stays `any`, as now.
- Each field's value is checked against the field's type. A named field is checked by
  name, a positional one by position.
- A value is checked the way a call argument is: an `if` or `match` in a field value
  has each branch checked, and a lambda in a function-typed field has its body checked
  against the return type.
- The existing checks stay: unknown and missing named fields, positional-versus-named
  shape, and the number of positional arguments. When the number of positional
  arguments is wrong, their types aren't checked. _(My call.)_

## Patterns

- A constructor pattern binds each field with the field's type: `| Circle { radius } ->`
  binds `radius` as declared, and `| Node(l, r) ->` binds `l` and `r` by position.
  A nested pattern inside a field matches against that field's type, so
  `| Node(Leaf(n), r) ->` binds `n` as `Leaf`'s field type.
- This applies wherever patterns go: `match` arms, destructuring `let`, and nested
  patterns.
- A constructor pattern on a value whose type is known and isn't that constructor's sum
  type is an error: `constructor pattern 'Circle' expects Shape, got Option`. On `any`
  it isn't checked. _(My call.)_
- After that error the pattern's fields bind `any`. The error is reported alongside the
  existing ones, such as `match mixes constructors of different types` or a wrong
  argument count, not in place of them. _(My call.)_
- In a `match` on a `Shape?`, a constructor pattern after an unguarded `nil` arm matches
  a `Shape`. Before that arm, it binds `any` with no error, the same rule collection
  types use for record and array patterns. _(My call.)_
- A record pattern `{ radius }` on a `Shape` binds `any`, as it does on any type that
  isn't a record type.
- Exhaustiveness checking is unchanged.

## Errors

New messages:

- `field 'radius' of 'Circle' expects number, got string` for a named field.
- `argument 1 of 'Node' expects Tree, got number` for a positional field.
- `constructor pattern 'Circle' expects Shape, got Option` for a pattern on the wrong type.

A branch inside a field value that doesn't fit is reported with the existing branch
message, such as `then branch is string, declared number`. _(My call.)_

Existing messages carry the new types, such as `'s' is declared Shape but assigned
number` and `argument 1 expects Shape, got Option`.

## Editor data

- Hover shows a sum type by name: `s : Shape`, `t : Tree?`.
- A sum-type name inside a field type, such as `Tree` in `Node(l: Tree, r: Tree)`, has
  go to definition and the `type` semantic token, as it does in an annotation.
- Named field names in a declaration get the `property` token, as in a record type.
  Positional field names do too. _(My call.)_
- Hover on a constructor is unchanged.

## Non-goals

- Constructors as types, or a function declared to take only a `Circle`.
- Typing `s.radius` on a `Shape` outside a `match`, even when every constructor has a
  `radius`.
- Generic sum types such as `type Option(a) = …`; that is the next roadmap item.
- Sum types from other modules; their names stay `any`.
- An error for an unknown type name in an annotation.
- Changing exhaustiveness, guards, or redundant-arm checks.
- Normalizing `Z()` to a nullary `Z` (a separate cleanup on the roadmap).
- Highlighting the new syntax in omelette.nvim or the site's Prism grammar.

## Docs and roadmap

- **Guide:** in "Sum types", give the `Shape` example typed fields, and add a short
  example of a field type error. In "Optional typing and exhaustiveness", mention that a
  sum type's name can be used in annotations.
- **Changelog:** in `[Unreleased]`, add sum-type field types and sum-type names in
  annotations. Say that a value annotated with a sum type's name used to accept anything
  and is now checked, and that a constructor's value now has its sum type, so passing one
  where another type is declared is an error.
- **Roadmap:** move field type annotations to Shipped and remove the cycle 2 section,
  since this is its last item.

## Tests

- **Syntax:** typed named fields, typed positional fields, mixed typed and untyped
  fields, `?`, list, record and function types as field types, and a self-referencing
  type all parse. Untyped declarations still parse and behave as before.
- **The sum type:** `Circle { radius = 1 }` and `Origin` have type `Shape`; `let s:
  Shape = 3` is an error; an `Option` doesn't fit `Shape`; a record doesn't fit `Shape`;
  `Shape` fits `Shape?` and `any`; branches combine to `Shape` and `Shape?`; `s.radius`
  is `any`; an undeclared type name is still `any`.
- **Building:** a wrong named field type and a wrong positional field type are errors;
  an untyped field accepts anything; a field type that names a sum type accepts that
  type and rejects another; a branch in a field value is checked; a wrong argument count
  reports only the count.
- **Patterns:** named and positional constructor patterns bind field types in `match`
  and destructuring `let`; nested constructor patterns bind the inner field types; a
  constructor pattern on the wrong sum type is an error; on `any` it isn't; on a
  `Shape?` it binds field types only after a `nil` arm.
- **Editor:** hover shows `Shape`; go to definition and the `type` token work on a sum
  type named in a field type; field names in a declaration get the `property` token.
- **Unchanged:** the standard library, the guide's examples and the existing sum-type
  specs still pass.
