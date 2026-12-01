# Omelette — Collection Types Design

**Date:** 2026-11-30
**Status:** Approved design, pre-implementation
**Part of:** optional typing cycle 2, sub-project 3 (after nullable types; before field
type annotations in sum types).

## Abstract

`[T]` is the type of a list whose elements are `T`s, such as `[number]`. `{ x: number,
name: string }` is the type of a record with those fields. Today every list, record,
`xs[i]`, `r.x`, comprehension and range has type `any`, so the checker sees nothing
inside them. With this change, list and record literals get types, `xs[i]` and `r.x`
have the element and field types, comprehensions and patterns bind typed names, and
reading a field a record type doesn't have is an error.

Some unannotated code that passes `omelette check` today will start failing, such as
`let p = { x = 1 }` followed by `p.y`. Nothing changes at runtime; annotations are
erased, as now.

Typing the standard library is not part of this. It needs generics and the checker
reading the types of required modules, and moves after generics in the roadmap.

## Contents

- [Syntax](#syntax)
- [Types of expressions](#types-of-expressions)
- [What fits where](#what-fits-where)
- [Combining branch types](#combining-branch-types)
- [Patterns](#patterns)
- [Errors](#errors)
- [Editor data](#editor-data)
- [Non-goals](#non-goals)
- [Docs and roadmap](#docs-and-roadmap)
- [Tests](#tests)

## Syntax

- `[T]` in an annotation is a list of `T`: `let xs: [number] = [1, 2]`,
  `let f (xs: [string]): [number] = …`, `([number]) -> number`.
- `{ x: T, y: U }` in an annotation is a record type. Field names are identifiers, each
  followed by `:` and a type, separated by commas, with no trailing comma, as in a
  record literal. A field named twice is a syntax error. `{}` is not a type,
  and is a syntax error in an annotation. _(My call.)_
- Both nest: `[[number]]`, `{ pts: [number] }`, `[{ x: number }]`.
- `?` applies to both: `[number]?`, `{ x: number }?`, `[number?]`. Function types still
  can't be made nullable.

## Types of expressions

- **List literal:** `[a, b, …]` is `[T]`, where `T` combines the items' types by the
  rule in [Combining branch types](#combining-branch-types). `[1, 2]` is `[number]`,
  `[1, nil]` is `[number?]`, `[1, "a"]` is `[any]`. `[]` is `[any]`. _(My call.)_
- **Tuple:** `(a, b)` builds a list at runtime, and has type `[T]` combined the same
  way. `(1, "a")` is `[any]`.
- **Record literal:** `{ x = 1, name = "a" }` is `{ x: number, name: string }`. The empty
  table `{}` is `any`, since it is used as both an empty record and an empty dict. _(My
  call.)_
- **Range:** `[a to b]` is `[number]`. Both ends must fit `number`. _(My call.)_
- **List comprehension:** `[ e | x <- xs, … ]` is `[T]`, where `T` is the type of `e`.
  In a generator `x <- xs`, `x` has the element type of `xs` when `xs` is a `[T]`, and
  `any` otherwise. Key/value generators `k, v <- d` stay `any`.
- **Dict comprehension:** `{ k => v | … }` stays `any`, but its generators bind as above.
- **Index:** `xs[i]` on a `[T]` is `T`, not `T?` (the user's choice: Lua returns `nil`
  past the end, but most indexing is already guarded by `#xs`). The index `i` must fit
  `number`. Indexing a record type or `any` is `any`, and the key isn't checked.
- **Field:** `r.x` on a record type that has `x` is that field's type. On a record type
  without `x`, it's an error, and the result is `any`. On `any`, it's `any`.
- **Record update:** `{ r with x = v }` on a record type is that type with `x` set to
  `v`'s type; a field not in `r`'s type is added. On `any`, it's `any`.
- **`#`:** stays `number`; its operand isn't checked.

Field access and indexing on a type that isn't a list, record or `any` (`number`, a
function type, a sum type) stay `any` with no error, as now. _(My call: sum-type values
are records at runtime, and their fields are typed in the next sub-project.)_

Field access or indexing on a `[T]?` or a record `?` type is an error until the value is
checked for `nil`, the same as using a `T?` as a `T` anywhere else.

## What fits where

The directed rule from nullable types gains two cases:

- `[A]` fits `[E]` when `A` fits `E`. Values can't be changed after they're made, so
  this is safe: `[number]` fits `[number?]` and `[any]`, and `[any]` fits `[number]`.
- A record type `A` fits a record type `E` when `A` has every field of `E` and each of
  those fields' types fits. Extra fields are allowed: `{ x: number, y: number }` fits
  `{ x: number }`. A missing field doesn't fit, even if `E`'s field is `T?`. _(My
  call.)_
- A list doesn't fit a record type, or the other way round.
- Field order doesn't matter anywhere: `{ x: number, y: string }` and
  `{ y: string, x: number }` are the same type. _(My call.)_
- Inside a function type, parameter and return types still compare exactly, apart from
  `any`; `[number]` and `[any]` match there because their elements do.

## Combining branch types

The rule for `if` branches and `match` arms gains:

- `[A]` and `[B]` give `[C]`, where `C` combines `A` and `B`.
- Two record types with the same field names give a record of those fields, each
  combined. Different field names give `any`. _(My call.)_

Combining with `nil` works as for any other type: `[number]` and `nil` give `[number]?`.

## Patterns

Patterns bind typed names when the value they match has a known type. This applies to
`match` arms, destructuring `let`, and nested patterns. Today only a top-level variable
pattern does.

- An array pattern `[a, b]` or tuple pattern `(a, b)` on a `[T]` binds each element as
  `T`, and each nested pattern matches a `T`.
- A record pattern `{ x, y }` on a record type binds each field with that field's type.
  A field the type doesn't have is an error, with the same message as `r.x`.
- On `any`, a pattern binds `any`, as now. On any other type, a pattern binds `any` with
  no error, as now.
- In a `match` on a `T?`, an array or record pattern after an unguarded `nil` arm
  matches `T`. Before that arm, it binds `any`, since the pattern can't match `nil`.
  _(My call.)_

## Errors

Types appear in messages the way they're written: `[number]`, `{ x: number, y: string }`.
Record fields print in the order they were declared or written.

New messages:

- `{ x: number } has no field 'z'` for `r.z` and for `{ z }` in a pattern.
- `index expects number, got string` for `xs["a"]` on a `[T]`.
- `range expects number, got string` for `["a" to 3]`.
- `field access expects { x: number }, got { x: number }?` and
  `index expects [number], got [number]?` on a nullable.

Existing messages carry the new types, such as `'x' is declared [number] but assigned
[string]` and `arithmetic '+' expects number, got [number]`.

## Editor data

Hover shows the new types as written, such as `xs : [number]` and
`p : { x: number, y: number }`. A long record type is cut by the existing hover limit.
A sum-type name inside a list or record type, such as `Shape` in `[Shape]` or
`{ s: Shape }`, still has go to definition and its semantic token, as a bare `Shape`
annotation does. _(My call.)_

## Non-goals

- Types for the standard library. This needs generics and reading the types of required
  modules; it moves after generics in the roadmap.
- Tuple types such as `(number, string)`, which would read like a function type's
  parameters.
- Dict types such as `{ [string]: number }`. Dict comprehensions and key/value generators
  stay `any`.
- Checking the key of `r[k]` on a record.
- Typed sum-type fields; that is the next sub-project.
- Type aliases, so a record type is written out in full each time.
- Highlighting the new syntax in omelette.nvim or the site's Prism grammar.

## Docs and roadmap

- **Guide:** in "Optional typing and exhaustiveness", add an example of a `[number]` and
  a record annotation, and an example of the `has no field` error.
- **Changelog:** in `[Unreleased]`, add list and record types. Say that unannotated code
  such as `let p = { x = 1 }` followed by `p.y` used to pass and is now an error.
- **Roadmap:** move collection types to Shipped. Move "typing the stdlib" to the generics
  entry, with reading the types of required modules.

## Tests

- **Syntax:** `[number]`, `{ x: number, y: string }`, nesting, and `?` on each parse in a
  value annotation, a parameter, a return and a function type. A field named twice,
  `{}` as a type and `{ x }` without a type are syntax errors.
- **Literals:** `[1, 2]` is `[number]`, `[1, nil]` is `[number?]`, `[1, "a"]` and `[]`
  are `[any]`; a record literal has its field types; `{}` is `any`; a range is
  `[number]`, and `["a" to 3]` is an error; a tuple is a list.
- **Fits:** `[number]` fits `[number?]` and `[any]`, and `[any]` fits `[number]`;
  `[string]` doesn't fit `[number]`; a record with an extra field fits; a record missing
  a field doesn't; a list doesn't fit a record type.
- **Uses:** `xs[i]` on `[number]` is `number`; `xs["a"]` is an error; `r.x` has the
  field's type; `r.z` is an error; `r.x` on a nullable record is an error until checked
  for `nil`; record update sets and adds fields.
- **Comprehensions:** a generator over `[T]` binds `T`; the result is `[T]` of the yield;
  a generator over `any` binds `any`.
- **Combining:** `if` and `match` combine lists and same-shaped records; different
  record shapes give `any`.
- **Patterns:** array, tuple and record patterns bind element and field types in `match`
  and in destructuring `let`, including nested; a record pattern naming a missing field
  is an error.
- **Editor:** hover shows `[number]` and a record type; go to definition works on
  `Shape` in `[Shape]`.
- **Unchanged:** the standard library and the guide's examples still check clean.
