# Generic sum types

The second of five Generics sub-projects on the roadmap. The first, generic functions, shipped in PR #75. The rest, in order: type aliases, typing the stdlib, and constructors as first-class values.

## Intent

A sum type can't say what its fields hold except with fixed types, so an `Option` or a `Tree` that holds any element type has `any` fields, and the checker loses the element type at every construction and every match. This sub-project lets a sum type's declaration name type variables, written as in generic functions, and lets annotations give them: `Option(number)`. Construction works the variables out from the field values, a match binds fields with the filled-in types, and generic functions can take and return these types.

## Goals

- `type Option('a) = Some(value: 'a) | None` declares a generic sum type. `type Tree('a) = Leaf(v: 'a) | Node(l: Tree('a), r: Tree('a))` refers to itself.
- An annotation gives the variables: `Option(number)`, `Option([string])`, `Option(number)?`, and `Option('a)` inside a generic function's signature.
- `Some(1)` is an `Option(number)`. `None` is an `Option(any)`.
- `match o with | Some(value) -> …` on an `Option(number)` binds `value: number`.
- `let unwrap (o: Option('a)) (d: 'a): 'a` works out `'a` from `o` at each call.
- Hover and messages print the type with its arguments: `o : Option(number)`.

## Non-goals

- Type aliases, typing the stdlib, and constructors as first-class values: sub-projects 3 to 5.
- Writing a positional field as a bare type, `Some('a)`. The user chose to keep field names: `Some(value: 'a)`.
- Giving a constructor's type arguments explicitly at construction.
- Type parameters that take arguments themselves (`'f('a)`), and variance annotations.

## Anti-goals

- Any change to the generated Lua. Types stay erased.
- Any change for sum types without type variables: `type Shape = …` and the annotation `Shape` behave as today.

## Design

### Syntax

- A `type` declaration may list type variables after its name: `type Option('a) = …`, `type Pair('a, 'b) = …`. An empty list `()` is a parse error, and so is a variable listed twice. _(My call.)_
- `parse_type` accepts type arguments after a type name: `Name(T, U)`, followed by an optional `?`. The node is a `type_name` with an `args` list. _(My call: no ambiguity, since nothing in an annotation can follow a type name with `(` today.)_
- Positional fields keep their names: `Some(value: 'a)`. Record-style fields are as today: `Some { value: 'a }`.

### Declaring

- The header's variables belong to the type. Its field annotations may use them; any other variable gets the existing `type variable 'b is not declared by an enclosing function's signature` error at the variable. _(My call: the existing message, though here the variable is missing from the type's header. A builder may reword it to cover both, such as `type variable 'b is not declared`, if the existing tests are updated.)_
- A field may name the type itself or another generic type with arguments: `Tree('a)`, `Option([number])`.
- A header variable no field uses is allowed.

### Writing the type

- A generic type's name must be given its arguments. `Option` alone is reported as `'Option' takes 1 type argument, got 0`. A non-generic type given arguments, `Shape(number)`, is reported as `'Shape' takes 0 type arguments, got 1`. The error is at the annotation, and the type is read with every argument `any`. _(User's choice for the bare name; the message wording is my call.)_
- An unknown name with arguments, `Foo(number)`, is `any`, as an unknown type name is today. Its arguments' type variables are still checked for being declared. _(My call.)_

### The type rep

- A sum type carries its arguments: `{ kind = "sum", name = …, args = { … } }`. A non-generic sum has no arguments. It prints as `Option(number)`. _(My call.)_
- The registry keeps each generic type's own variables, and each constructor's field types use them.
- `same`: the same name and each argument `same`.
- `fits`: the same name and each argument fits. Values can't be changed after they're made, so this works like lists: `Option(number)` fits `Option(number?)`. A sum type never fits a different sum type of the same shape.
- `join` of two values of the same generic type joins argument by argument, and an argument that is `any` takes the other side's. So `if c then Some(1) else None` and `if c then None else Some(1)` are both `Option(number)`. _(My call: without it the result depends on branch order, since `None` is `Option(any)`.)_

### Building a value

- Building a constructor works out the type's variables from its field values, as a call does from its arguments: in order, the first value to set a variable decides it, and later fields are checked against it. `Pair(1, "x")` with `type Pair('a) = Pair(x: 'a, y: 'a)` reports `argument 2 of 'Pair' expects number, got string`. _(My call: the same rules as calls.)_
- The value's type is the sum type with its variables filled in; a variable nothing set is `any`. `None` is `Option(any)`.
- When the value is checked against an expected type of the same sum type (an annotated `let`, a call argument, a declared return, a field), the expected arguments fill the variables first, and each field is checked against the filled-in type. `let o: Option(number) = Some("x")` reports `argument 1 of 'Some' expects number, got string`. A lambda field gets its parameter types from the filled-in field type.
- Arity, unknown-field and missing-field errors are unchanged.

### Matching

- A constructor pattern on a value of type `Option(number)` binds each field with the field type, filled in with the value's arguments. On a value whose type is `any`, or a sum without arguments, the fields' type variables are `any`.
- Exhaustiveness and the existing pattern errors are unchanged.

### Generic functions over generic types

- Working out a call's variables matches a sum parameter against a sum argument of the same name argument by argument: `Option('a)` against `Option(number)` sets `'a = number`. `Option('a)` against `Option(any)` sets nothing.
- Inside a generic function, `Option('a)` uses the function's `'a`. `Some(x)` with `x: 'a` is an `Option('a)`.

### Editor support

- Hover on a name of a generic sum type shows its filled-in type, `o : Option(number)`. Hover on the type's name or a constructor shows the `type` declaration, as today.
- Semantic tokens already color `'a` in the header as a type, and `Option` in an annotation as a type.

### Docs and site

- Guide: a short section after the generic-function section, with an `Option('a)` example that runs, and an error example.
- Changelog: one or two entries under Unreleased.
- Roadmap: the Generics entry says generic sum types are done; the Shipped Types entry gains a sentence.
- Site: the Prism grammar needs no change (`'a` and capitalized names are already colored); the site's guide is copied from `docs/guide.md`.

## Left to the builder

- How the registry stores the type's variables and how construction reuses the call-matching code.
- Whether the "takes N type arguments" error comes from `to_type` or from `annot`, as long as it's reported once per annotation.
