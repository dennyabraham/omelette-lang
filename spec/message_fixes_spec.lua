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
-- The { line, col, end_line, end_col } of the first `len` characters (all, by default) of
-- the first `text` in src; the end is one past the last character.
local function span(src, text, len)
  local p = pos_of(src, text)
  return { p[1], p[2], p[1], p[2] + (len or #text) }
end
-- Each diagnostic as { message, { line, col, end_line, end_col } }.
local function located(src)
  local out = {}
  for i, d in ipairs(diags(src)) do out[i] = { d.message, { d.line, d.col, d.end_line, d.end_col } } end
  return out
end

h.describe("pattern errors at the pattern (#67)", function()
  h.it("reports a missing record field at the field name", function()
    local src = "let f (r: { x: number }) =\n  match r with\n  | { q } -> 1\n  | { w } -> 2"
    h.eq(located(src), {
      { "{ x: number } has no field 'q'", span(src, "q }", 1) },
      { "{ x: number } has no field 'w'", span(src, "w }", 1) },
    })
  end)
  h.it("reports a missing field in a destructuring let at the field name", function()
    local src = "let r: { x: number } = { x = 1 }\nlet { x, q } = r"
    h.eq(located(src), { { "{ x: number } has no field 'q'", span(src, "q }", 1) } })
  end)
  h.it("reports a constructor pattern of another type at the constructor pattern", function()
    local src = "type A = A(n: number)\ntype B = B(n: number)\nlet b: B = B(1)\nlet r = match b with\n  | A(n) -> n\n  | _ -> 0"
    h.eq(located(src), { { "constructor pattern 'A' expects A, got B", span(src, "A(n)") } })
  end)
  h.it("reports a constructor pattern's arity at the constructor pattern", function()
    local src = "type T = A(x)\nlet f v = match v with\n  | A(a, b) -> 1\n  | _ -> 0"
    h.eq(located(src), { { "constructor 'A' expects 1 argument, got 2", span(src, "A(a, b)") } })
  end)
  h.it("reports at the innermost pattern of a nested one", function()
    local src = "type P = Pt(r: { x: number })\nlet ps: [P] = []\nlet f = match ps with\n  | [Pt({ x, z })] -> 1\n  | [Pt(a, b)] -> 2\n  | _ -> 0"
    h.eq(located(src), {
      { "{ x: number } has no field 'z'", span(src, "z") },
      { "constructor 'Pt' expects 1 argument, got 2", span(src, "Pt(a, b)") },
    })
  end)
  h.it("reports an unknown named field at its name", function()
    local src = "type N = Named { n }\nlet f v = match v with\n  | Named { n, bad } -> 1\n  | _ -> 0"
    h.eq(located(src), {
      { "unknown field 'bad' in pattern for constructor 'Named' (fields: n)", span(src, "bad") },
    })
  end)
  h.it("reports a constructor of another type once, as the type mismatch", function()
    local src = "type A = A(n: number)\ntype B = B(n: number)\nlet b: B = B(1)\nlet r = match b with\n  | A { n } -> n\n  | _ -> 0"
    h.eq(located(src), { { "constructor pattern 'A' expects A, got B", span(src, "A { n }") } })
  end)
end)

h.describe("expected type arguments in a constructor-pattern error (#76)", function()
  h.it("prints a generic expected type with its variables", function()
    one("type Option('a) = Some(value: 'a) | None\ntype Rec('a) = Rec(v: 'a)\n"
      .. "let o: Option(number) = Some(1)\nlet r = match o with | Rec(v) -> 1 | _ -> 0",
      "constructor pattern 'Rec' expects Rec('a), got Option(number)")
    one("type Two('a, 'b) = Two(x: 'a, y: 'b)\ntype P = P(n: number)\n"
      .. "let p: P = P(1)\nlet r = match p with | Two(x, y) -> 1 | _ -> 0",
      "constructor pattern 'Two' expects Two('a, 'b), got P")
  end)
end)

h.describe("unset type variables in argument errors (#73)", function()
  local MP = "let mp (xs: ['a]) (f: ('a) -> 'b): ['b] = []"
  h.it("prints a variable no argument set by its name", function()
    one(MP .. "\nlet r = mp([1], fn a b -> a)", "argument 2 expects (number) -> 'b, got (any, any) -> any")
    one(MP .. "\nlet r = mp(3, fn x -> x)", "argument 1 expects ['a], got number")
  end)
  h.it("prints a set variable as its type beside an unset one", function()
    one("let two (x: 'a) (y: ['a]) (f: ('a, 'b) -> 'b) = 0\nlet r = two(1, [1], 5)",
      "argument 3 expects (number, 'b) -> 'b, got number")
  end)
end)
