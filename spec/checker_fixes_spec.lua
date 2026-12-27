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
-- The type of `expr` (after the lines in `pre`), read from the error for assigning it to
-- a boolean.
local function type_of(pre, expr)
  local ms = messages(pre .. "\nlet t = " .. expr .. "\nlet z: boolean = t")
  local last = ms[#ms] or ""
  return (last:match("^'z' is declared boolean but assigned (.*)$"))
end

local C = "let c: boolean = true"

h.describe("join (#64, #68)", function()
  local FNS = C .. "\nlet inc (x: number): number = x\nlet up (s: string): string = s"
  local R = FNS .. "\nlet r = match c with | true -> inc | false -> up"
  h.it("joins function types of the same parameter count by position", function()
    h.eq(type_of(FNS, "match c with | true -> inc | false -> up"), "(any) -> any")
    clean(R .. '\nlet a = r("s")')
    one(R .. "\nlet a = r(1, 2)", "call expects 1 argument(s), got 2")
  end)
  h.it("joins each parameter of a function with several", function()
    local F = C .. "\nlet f (a: number) (b: string): number = 1\nlet g (a: string) (b: string): number = 1"
    h.eq(type_of(F, "if c then f else g"), "(any, string) -> number")
  end)
  h.it("joins an empty list with a typed one in either order", function()
    h.eq(type_of(C, "if c then [] else [1]"), "[number]")
    h.eq(type_of(C, "if c then [1] else []"), "[number]")
    h.eq(type_of(C, "if c then [[]] else [[1]]"), "[[number]]")
    h.eq(type_of(C, "if c then { a = [] } else { a = [1] }"), "{ a: [number] }")
  end)
end)
