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
