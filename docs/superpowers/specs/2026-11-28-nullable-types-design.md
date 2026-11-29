# Omelette — Nullable Types Design

**Date:** 2026-11-28
**Status:** Approved design, pre-implementation
**Part of:** optional typing cycle 2, sub-project 2 (after branch checking; before
collection types and field type annotations).

## Abstract

`T?` is a type for a value that is a `T` or `nil`: `number?`, `string?`, `boolean?`.
A `T?` can't be used where a plain `T` is expected, such as in arithmetic or as a
`number` argument, until it is checked for `nil`. Inside `if x == nil`, `if x ~= nil` or
a `match` with a `nil` arm, the name `x` has type `T` where it can't be `nil`. `x or d`,
with `d` a `T`, has type `T`.

The checker also infers `T?` for unannotated code, such as `if c then 1 else nil`. Some
unannotated code that passes `omelette check` today will start failing. Nothing changes
at runtime; the annotations are erased, as now.

## Contents

- [Syntax](#syntax)
- [What fits where](#what-fits-where)
- [Inferred types](#inferred-types)
- [Narrowing](#narrowing)
- [`or`](#or)
- [Errors](#errors)
- [Editor data](#editor-data)
- [Non-goals](#non-goals)
- [Docs and roadmap](#docs-and-roadmap)
- [Tests](#tests)

## Syntax

- `?` after a type name in an annotation: `let x: number? = nil`,
  `let f (x: number?): string? = …`, and in a function type, `(number?) -> string?`.
- In `(number) -> number?`, the `?` belongs to the return type.
- `any?` is `any`, and `nil?` is `nil`. `number??` is a syntax error. _(My call.)_
- A function type can't be made nullable: there is no `((number) -> number)?`, because
  types have no grouping parentheses. _(My call.)_
- The lexer gains a `?` token. Outside a type, a `?` is a syntax error, as an unknown
  character is today.

## What fits where

This replaces "consistent" with a rule that has a direction: a value of type `A` fits
where `E` is expected.

- `any` fits everywhere, and everything fits `any`, as now.
- Where `T?` is expected, `T`, `nil` and `T?` fit.
- Where a plain `T` is expected, `T?` and `nil` don't fit.
- Inside a function type, parameter and return types must match exactly, apart from
  `any`: `(number?) -> number` and `(number) -> number` don't fit each other. _(My
  call.)_
- Other types compare by kind, as now.

Every place that checks one type against another uses this rule: annotations, returns,
arguments, branch checking, and the operand checks for arithmetic, unary `-` and `..`.
Comparison operators, `#`, `==`, `~=`, `and` and `not` don't check their operands, as now.

## Inferred types

When `if` branches or `match` arms differ, today the result is `any`. The new rule for
combining two types:

- the same type gives that type;
- `T` and `nil` give `T?`;
- `T?` and `T`, or `T?` and `nil`, give `T?`;
- anything else gives `any`, as now. That includes `nil` with `any`, and `number?` with
  `string`.
- A function type and `nil` give `any`, since there are no nullable function types.
  _(My call.)_

A `match` combines all its arms this way. A `let` of `nil` alone has type `nil`.

The standard library stays clean: `min`, `max`, `find` and `index_of` combine `nil` with
`any`, which gives `any`.

## Narrowing

Only a plain name narrows, whether it's a parameter, a `let` or a pattern variable. In
each case below, `x` has type `T?`.

- **`if x == nil then A else B`:** `x` is `nil` in `A` and `T` in `B`. `nil == x` works
  the same.
- **`if x ~= nil then A else B`:** `x` is `T` in `A` and `nil` in `B`. `nil ~= x` works
  the same.
- **`match x with`:** once an arm with the pattern `nil` and no `when` guard has
  appeared, later arms see `x` as `T`, and a variable pattern in those arms, such as
  `| n ->`, binds `T`. Before that arm, or without one, a variable pattern binds `T?`.
  A guarded `nil` arm doesn't narrow, because `x` can still be `nil` after it. _(My
  call.)_
- Narrowing applies to the branch and everything inside it, including lambdas.
- Narrowing works the same whether or not the `if` or `match` is checked against a
  declared type.

These don't narrow: a field such as `r.x`, `and` and `or` in a condition,
`if x then`, `not (x == nil)`, and a `when` guard.

## `or`

`x or d` has a type when `x` is `T?`:

- if `d` fits `T`, the result is `T`;
- if `d` is `T?` or `nil`, the result is `T?`;
- otherwise, and whenever `x` isn't `T?`, the result is `any`, as now.

`and` stays `any`.

## Errors

The existing messages show `T?` the way the type is written:

- `arithmetic '+' expects number, got number?`
- `argument 1 expects number, got number?`
- `function 'f' returns number?, declared number`
- `'y' is declared number but assigned number?`
- `else branch is number?, declared number`

There are no new messages.

## Editor data

Hover shows `number?` the way the type is written. A name inside a narrowed branch is
recorded with its narrowed type, so hover on `x` in the `else` of `if x == nil` shows
`x : number`.

## Non-goals

- An operator for a default value, such as `??`, a force unwrap such as `x!`, and
  `x?.field`. None of these will be added later either.
- Narrowing on fields, truthiness, `and`/`or`, `not` or guards.
- Nullable function types.
- Types for the standard library. `min`, `max`, `find` and `index_of` take lists, so they
  wait for collection types.
- Union types beyond `T` or `nil`.
- Exhaustiveness checks for `match` on a `T?`.
- Highlighting `?` in omelette.nvim's syntax file or the site's Prism grammar.

## Docs and roadmap

- **Guide:** in "Optional typing and exhaustiveness", add an example of `T?` with a nil
  check, and an example of the error for using a `T?` as a `T`.
- **Changelog:** in `[Unreleased]`, add nullable types. Say that unannotated code such as
  `let x = if c then 1 else nil` followed by `x + 1` used to pass and is now an error.
- **Roadmap:** rename "Optional types" to "Nullable types" and move it to Shipped. Update
  the collection-types entry to say that typing `std.list` uses `T?` for `min`, `max`,
  `find` and `index_of`.

## Tests

- **Syntax:** `number?` parses in a value annotation, a parameter, a return type, and a
  function type's parameter and return. `number??` and a stray `?` in an expression are
  syntax errors.
- **Fits:**
  - `nil` and `number` fit `number?`;
  - `number?` doesn't fit `number` as a value annotation, return, argument, or
    arithmetic operand;
  - `any` fits `number?`, and `number?` fits `any`;
  - `(number?) -> number` doesn't fit `(number) -> number`.
- **Inference:**
  - unannotated `if c then 1 else nil` has type `number?`, so a following `x + 1` is an
    error;
  - `match` arms of `number` and `nil` give `number?`;
  - `nil` with `any` gives `any`, and so does `nil` with a function type.
- **Narrowing:**
  - each `==` / `~=` form and its reversed form narrows the right branch;
  - a `match` with a `nil` arm narrows later arms' variables and the subject name;
  - a `match` without one, or with only a guarded `nil` arm, doesn't;
  - narrowing works inside a branch checked against a declared type;
  - a field, `if x then`, and `not (x == nil)` don't narrow.
- **`or`:** `number? or 0` is `number`; `number? or nil` is `number?`; `any or 0` is
  `any`.
- **Editor:** hover shows `number?`, and shows the narrowed type inside a narrowed
  branch.
- **Unchanged:** the standard library and the guide's examples still check clean.
