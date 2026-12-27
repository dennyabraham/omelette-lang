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

-- The { line, col } of the first `needle` in src.
local function pos_of(src, needle)
  local i = assert(src:find(needle, 1, true))
  local line, col = 1, i
  for nl in src:sub(1, i - 1):gmatch("()\n") do line, col = line + 1, i - nl end
  return { line, col }
end
-- Each diagnostic as { message, { line, col } }.
local function located(src)
  local out = {}
  for i, d in ipairs(diags(src)) do out[i] = { d.message, { d.line, d.col } } end
  return out
end

h.describe("pattern errors at the pattern (#67)", function()
  h.it("reports a missing record field at the field name", function()
    local src = "let f (r: { x: number }) =\n  match r with\n  | { q } -> 1\n  | { w } -> 2"
    h.eq(located(src), {
      { "{ x: number } has no field 'q'", pos_of(src, "q }") },
      { "{ x: number } has no field 'w'", pos_of(src, "w }") },
    })
  end)
  h.it("reports a missing field in a destructuring let at the field name", function()
    local src = "let r: { x: number } = { x = 1 }\nlet { x, q } = r"
    h.eq(located(src), { { "{ x: number } has no field 'q'", pos_of(src, "q }") } })
  end)
  h.it("reports a constructor pattern of another type at the constructor pattern", function()
    local src = "type A = A(n: number)\ntype B = B(n: number)\nlet b: B = B(1)\nlet r = match b with\n  | A(n) -> n\n  | _ -> 0"
    h.eq(located(src), { { "constructor pattern 'A' expects A, got B", pos_of(src, "A(n) ->") } })
  end)
  h.it("reports a constructor pattern's arity at the constructor pattern", function()
    local src = "type T = A(x)\nlet f v = match v with\n  | A(a, b) -> 1\n  | _ -> 0"
    h.eq(located(src), { { "constructor 'A' expects 1 argument, got 2", pos_of(src, "A(a, b)") } })
  end)
end)

h.describe("expected type arguments in a constructor-pattern error (#76)", function()
  h.it("prints a generic expected type with its variables", function()
    one("type Option('a) = Some(value: 'a) | None\ntype Rec('a) = Rec(v: 'a)\n"
      .. "let o: Option(number) = Some(1)\nlet r = match o with | Rec(v) -> 1 | _ -> 0",
      "constructor pattern 'Rec' expects Rec('a), got Option(number)")
  end)
end)

h.describe("unset type variables in argument errors (#73)", function()
  local MP = "let mp (xs: ['a]) (f: ('a) -> 'b): ['b] = []"
  h.it("prints a variable no argument set by its name", function()
    one(MP .. "\nlet r = mp([1], fn a b -> a)", "argument 2 expects (number) -> 'b, got (any, any) -> any")
    one(MP .. "\nlet r = mp(3, fn x -> x)", "argument 1 expects ['a], got number")
  end)
end)
