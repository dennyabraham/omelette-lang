# Match checking: guarded arms, unreachable arms, warnings

## Abstract

This branch makes `omelette check` stricter and more informative about `match`. A sum-type constructor matched only by guarded arms counts as missing, which is an error. An arm that the arms above it already cover gets a warning. Warnings are a new diagnostic severity: they never stop a build, `check` exits 0 when it finds only warnings, and `check --fail-on-warnings` exits 1 on any warning.

## Contents

- [Intent](#intent)
- [Guarded arms](#guarded-arms)
- [Unreachable arms](#unreachable-arms)
- [Warning severity](#warning-severity)
- [Non-goals](#non-goals)
- [Constraints](#constraints)
- [Docs](#docs)
- [Left to the builder](#left-to-the-builder)

## Intent

This is the roadmap's first Soon item, "Sum-type checker depth". Today a guarded arm counts as covering its constructor, so this program passes `check` and fails at run time with `match: no matching case`:

```
type O = S(v) | N
let f (o: O) = match o with
  | S(v) when v > 0 -> 1
  | N -> 0
f(S(-1))
```

The checker also says nothing about an arm that can never run. The user's rule for the two severities: an error means the match can fail at run time; a warning means part of it is dead code.

## Guarded arms

In the exhaustiveness check (`Checker:check_exhaustive`), only an unguarded arm covers its constructor. A constructor that appears only in guarded arms is missing. The message adds the reason to the existing one:

- `non-exhaustive match on 'O': missing S (only guarded arms)`.
- With one constructor guarded only and one absent: `non-exhaustive match on 'O': missing S (only guarded arms), N`. The constructors are listed in the type's declaration order, and the suffix follows each one that has only guarded arms.

An unguarded `_` or variable arm still covers everything. Exhaustiveness stays one level deep: `| S(1) -> …` covers `S`, as today.

This is a breaking change. A program that passes `check` today can fail it, and `build` and `run` check by default. It gets a CHANGELOG entry that says so and gives the fix (an unguarded arm such as `| S(_) -> …` or `| _ -> …`).

## Unreachable arms

A warning is given for an arm whose pattern is already matched by the unguarded arms above it, taken together. The check is the standard usefulness check over nested patterns, as in Rust and OCaml (Maranget, "Warnings for pattern matching"). It applies to every `match`, not only matches on sum types.

- A guarded arm above never counts as covering anything.
- A guarded arm can itself be flagged, when the unguarded arms above already cover its pattern.
- Patterns:
  - `_` and a variable match everything.
  - A constructor pattern matches its constructor, with its argument patterns checked position by position. A named-field pattern (`Named { n }`) is read as positional in the constructor's field order, with a field it leaves out read as `_`.
  - The constructors of a declared sum type form a complete set, but only where the matched value is known to be of that type: the subject's type at the top level, and a constructor field's declared type inside a constructor pattern. Once unguarded arms cover every constructor, a later `_` is unreachable. The same holds for `true` and `false` on a `boolean`. For a nullable type, such as `O?`, the set also includes `nil`. An untyped value, or a field with no declared type, has no complete set, because it can hold `nil` or any other value.
  - A constructor whose type isn't declared is its own case with no complete set, matching the checker's leniency for undeclared constructors.
  - Number, string and `nil` literals are distinct values with no complete set: a repeated literal is unreachable, and nothing else follows from literals.
  - List, tuple and record patterns are treated conservatively. They're unreachable only after an unguarded catch-all at that position, or when they repeat an earlier unguarded pattern exactly. Records are open and list lengths vary, so a full treatment is left out.
- The warning is reported at the arm's pattern: `unreachable arm: earlier arms already match S(_)`. The pattern is printed in source form.
- An arm that is unreachable gets one warning, whatever the reason. A `match` can have an exhaustiveness error and unreachable-arm warnings at once.

Examples, each giving one warning on the last arm, with `o: O` and `type O = S(v: O) | N`:

```
| _ -> 0
| N -> 1                    -- after a catch-all

| S(N) -> 1
| S(S(_)) -> 2
| S(_) -> 3                 -- covered by the two arms above together

| P(1, _) -> a
| P(1, 2) -> c              -- covered by P(1, _)

| S(_) -> 1
| N -> 0
| _ -> 2                    -- S and N cover O
```

And none here:

```
| S(1) -> 1
| S(_) -> 2                 -- S(2) still reaches it

| S(v) when v > 0 -> 1
| S(_) -> 2                 -- the arm above is guarded
```

## Warning severity

- Each diagnostic gets a `severity` field, `"error"` or `"warning"`. A diagnostic without one is an error, so syntax errors and existing type errors need no change.
- `errors.render` prints `warning: …` in place of `error: …` for a warning.
- `compiler.compile` stops only on an error. Warnings don't block code generation.
- `omelette check`:
  - prints errors and warnings in source order;
  - with no diagnostics, prints `no type errors`, as today;
  - with only warnings, prints them followed by `no type errors, 1 warning` (or `2 warnings`) and exits 0;
  - with any error, exits 1, as today;
  - with `--fail-on-warnings`, also exits 1 when there are warnings. The flag is on `check` only.
- `omelette build` and `omelette run` print warnings to stderr and continue. `build` writes Lua to stdout when there's no `--out`, so warnings mustn't go to stdout.
- The LSP sends a warning with severity 2. Errors stay severity 1.
- The site playground's Check button prefixes a warning's message with `warning: `. Its Run and Lua buttons don't check, so they're unchanged.

## Non-goals

- Exhaustiveness over nested patterns, such as reporting `missing S(S(_))`. It goes to the roadmap's Later section as its own item; it would be a second breaking change.
- Full usefulness over list and record patterns.
- Warnings of any other kind, such as unused variables.
- `--fail-on-warnings` on `build` or `run`.
- Or-patterns and as-patterns.

## Constraints

- The suite passes on LuaJIT and Lua 5.4 (`luajit spec/run.lua`, `lua spec/run.lua`).
- `luajit bin/omelette check std/*.egg` reports no type errors and no warnings. The guide's examples and the site build still pass.
- No change to generated Lua.
- Each behavior gets a test that fails before the change.

## Docs

- `CHANGELOG.md`: Unreleased entries for the guarded-arm rule (marked as breaking, with the fix), unreachable-arm warnings, the warning severity, and `--fail-on-warnings`.
- `docs/guide.md`: in the section on matching sum types, after the exhaustiveness example, one example of the guarded-arm error and one of an unreachable-arm warning, each with its message.
- `README.md` and the CLI usage string: `--fail-on-warnings`.
- `docs/ROADMAP.md`: remove "Sum-type checker depth" from Soon; add "Nested exhaustiveness" to Later; update the Last updated line.

## Left to the builder

- Where the usefulness check sits, and whether it shares code with `check_exhaustive`. A `match` can be checked twice (from `synth` and from `check_against`); each warning is reported once.
- How `compiler.compile` hands warnings to `build` and `run`; its `(lua, err)` result stays compatible for existing callers.
- How a pattern is printed in the warning, within "source form".
- How the guide's example checker (`spec/doc_guide_spec.lua`) tells a warning example from an error example.
