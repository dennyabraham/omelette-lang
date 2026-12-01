local h = require("spec.support.harness")
local parser = require("omelette.parser")
local tc = require("omelette.typecheck")

local function diags(src) return (tc.check(assert(parser.parse(src)))) end

local function messages(src)
  local out = {}
  for i, d in ipairs(diags(src)) do out[i] = d.message end
  return out
end

local function one(src, message) h.eq(messages(src), { message }) end
local function clean(src) h.eq(messages(src), {}) end
local function parse_fails(src) h.eq(parser.parse(src) == nil, true) end

-- The type of `expr` (after the lines in `pre`), read from the error for assigning it to
-- a boolean.
local function type_of(pre, expr)
  local ms = messages(pre .. "\nlet t = " .. expr .. "\nlet z: boolean = t")
  local last = ms[#ms] or ""
  return (last:match("^'z' is declared boolean but assigned (.*)$"))
end

h.describe("collection types: syntax", function()
  h.it("parses list and record types in annotations", function()
    clean("let f (xs: [number]) = xs")
    clean("let f (p: { x: number, y: string }) = p")
    clean("let f (xs: [[number]]) (p: { pts: [number] }) = xs")
    clean("let f (xs: [number]?) (p: { x: number }?) (ys: [number?]) = xs")
    clean("let f (xs: [number]): [number] = xs")
    clean("let f (g: ([number]) -> { x: number }) = g")
    clean('let xs: [any] = lua "{}"')
  end)
  h.it("rejects a field named twice, {} and a field without a type", function()
    parse_fails("let f (p: { x: number, x: string }) = p")
    parse_fails("let f (p: {}) = p")
    parse_fails("let f (p: { x }) = p")
  end)
end)

h.describe("collection types: what fits where", function()
  h.it("checks list element types", function()
    one("let g (ys: [string]): [number] = ys", "function 'g' returns [string], declared [number]")
    clean("let g (ys: [number]): [number?] = ys")
    clean("let g (ys: [number]): [any] = ys")
    clean("let g (ys: [any]): [number] = ys")
  end)
  h.it("allows extra record fields but not missing ones", function()
    clean("let g (p: { x: number, y: number }): { x: number } = p")
    one("let g (p: { y: number }): { x: number? } = p",
      "function 'g' returns { y: number }, declared { x: number? }")
  end)
  h.it("ignores field order", function()
    clean("let g (p: { x: number, y: string }): { y: string, x: number } = p")
  end)
  h.it("keeps lists, records and nullables apart", function()
    one("let g (xs: [number]): { x: number } = xs", "function 'g' returns [number], declared { x: number }")
    one("let g (xs: [number]?): [number] = xs", "function 'g' returns [number]?, declared [number]")
  end)
  h.it("combines list branches and same-shaped records", function()
    h.eq(type_of('let xs: [number] = lua "{}"\nlet ys: [number?] = lua "{}"\nlet c = true',
      "if c then xs else ys"), "[number?]")
    h.eq(type_of('let p: { x: number } = lua "{}"\nlet q: { x: number? } = lua "{}"\nlet c = true',
      "if c then p else q"), "{ x: number? }")
    h.eq(type_of('let p: { x: number } = lua "{}"\nlet q: { y: number } = lua "{}"\nlet c = true',
      "if c then p else q"), nil)
    h.eq(type_of('let xs: [number] = lua "{}"\nlet c = true', "if c then xs else nil"), "[number]?")
  end)
end)

local XS = 'let xs: [number] = lua "{}"'

h.describe("collection types: literals", function()
  h.it("types list literals and tuples by their items", function()
    h.eq(type_of("", "[1, 2]"), "[number]")
    h.eq(type_of("", "[1, nil]"), "[number?]")
    h.eq(type_of("", '[1, "a"]'), "[any]")
    h.eq(type_of("", "[]"), "[any]")
    h.eq(type_of("", '(1, "a")'), "[any]")
    h.eq(type_of("", "(1, 2)"), "[number]")
  end)
  h.it("types record literals by their fields; {} is any", function()
    h.eq(type_of("", '{ x = 1, name = "a" }'), "{ x: number, name: string }")
    h.eq(type_of("", "{}"), nil)
  end)
  h.it("types a range and checks its ends", function()
    h.eq(type_of("", "[1 to 3]"), "[number]")
    one('let r = ["a" to 3]', "range expects number, got string")
  end)
end)

h.describe("collection types: comprehensions", function()
  h.it("binds a generator variable to the element type", function()
    one('let r = [ x .. "!" | x <- [1, 2] ]', "'..' expects string, got number")
    h.eq(type_of(XS, "[ x * 2 | x <- xs ]"), "[number]")
  end)
  h.it("binds any over any, and keeps dict comprehensions any", function()
    clean('let f xs = [ x .. "!" | x <- xs ]')
    h.eq(type_of('let d = lua "{}"', "{ k => v | k, v <- d }"), nil)
  end)
end)

h.describe("collection types: indexing and fields", function()
  h.it("gives xs[i] the element type and checks the index", function()
    h.eq(type_of(XS, "xs[1]"), "number")
    one(XS .. '\nlet y = xs["a"]', "index expects number, got string")
  end)
  h.it("gives r.x the field's type and rejects a missing field", function()
    one("let p = { x = 1 }\nlet y = p.y", "{ x: number } has no field 'y'")
    clean("let p = { x = 1 }\nlet y = p.x + 1")
    one('let p = { x = 1 }\nlet y = p.x .. "s"', "'..' expects string, got number")
  end)
  h.it("rejects a field or index on a nullable until it's checked", function()
    one("let f (p: { x: number }?) = p.x", "field access expects { x: number }, got { x: number }?")
    one("let f (xs: [number]?) = xs[1]", "index expects [number], got [number]?")
    clean("let f (p: { x: number }?) = if p == nil then 0 else p.x")
  end)
  h.it("types a record update", function()
    h.eq(type_of("let p = { x = 1 }", '{ p with x = "s" }'), "{ x: string }")
    h.eq(type_of("let p = { x = 1 }", "{ p with y = 2 }"), "{ x: number, y: number }")
    h.eq(type_of('let p = lua "{}"', "{ p with y = 2 }"), nil)
  end)
  h.it("calls a function held in a field", function()
    clean("let r = { f = (fn x -> x + 1) }\nlet y = r.f(1)")
    h.eq(type_of("", "{ f = (fn x -> x + 1) }"), "{ f: (any) -> number }")
  end)
  h.it("leaves sum-type values, Lua globals and dict-style use alone", function()
    clean('type Shape = Circle { radius }\nlet r = (Circle { radius = 1 }).radius + 1\nlet u = string.upper("a")')
    clean('let tbl = require("std.table")\nlet d = { a = 1 }\nlet y = d["a"]\nlet n = tbl.size(d)')
  end)
end)

local P = 'let p: { x: number } = lua "{}"'

h.describe("collection types: patterns", function()
  h.it("binds array and tuple pattern elements to the element type", function()
    one(XS .. '\nlet r = match xs with | [a, b] -> a .. "s" | _ -> ""', "'..' expects string, got number")
    one(XS .. '\nlet [a, b] = xs\nlet r = a .. "s"', "'..' expects string, got number")
    one('let (a, b) = (1, 2)\nlet r = a .. "s"', "'..' expects string, got number")
  end)
  h.it("binds record pattern fields to their types", function()
    one(P .. '\nlet r = match p with | { x } -> x .. "s"', "'..' expects string, got number")
    one(P .. '\nlet { x } = p\nlet r = x .. "s"', "'..' expects string, got number")
    one(P .. "\nlet r = match p with | { z } -> z", "{ x: number } has no field 'z'")
  end)
  h.it("types nested patterns", function()
    one('let ps: [{ x: number }] = lua "{}"\nlet r = match ps with | [{ x }] -> x .. "s" | _ -> ""',
      "'..' expects string, got number")
  end)
  h.it("types a record pattern on a nullable only after a nil arm", function()
    clean("let f (p: { x: number }?) = match p with | nil -> 0 | { x } -> x + 1")
    one('let f (p: { x: number }?) = match p with | nil -> "" | { x } -> x .. "s"',
      "'..' expects string, got number")
    clean('let f (p: { x: number }?) = match p with | { x } -> x .. "s" | nil -> ""')
  end)
  h.it("binds any on an unannotated subject", function()
    clean('let f p = match p with | { x } -> x .. "s" | [a] -> a .. "s"')
  end)
end)
