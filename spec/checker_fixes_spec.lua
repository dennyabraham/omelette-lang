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

h.describe("nullable collections and list fields (#66, #69)", function()
  local N = "let p: { x: number }? = nil\nlet xs: [number]? = nil\n"
  h.it("reports a nullable record in a record update", function()
    one(N .. "let q = { p with x = 2 }", "record update expects { x: number }, got { x: number }?")
  end)
  h.it("reports a nullable value in a destructuring let", function()
    one(N .. "let { x } = p", "pattern expects { x: number }, got { x: number }?")
    one(N .. "let [a] = xs", "pattern expects [number], got [number]?")
  end)
  h.it("reports a nullable list in a generator", function()
    one(N .. "let ys = [ y | y <- xs ]", "generator expects [number], got [number]?")
  end)
  h.it("accepts them after a nil check", function()
    clean(N .. "let q = if p == nil then {} else { p with x = 2 }")
    clean(N .. "let ys = if xs == nil then [] else [ y | y <- xs ]")
  end)
  h.it("narrows through and, or and not", function()
    clean(N .. "let c = p ~= nil and { p with x = 2 }")
    clean(N .. "let e = if xs ~= nil and #xs > 0 then [ y | y <- xs ] else []")
    clean(N .. "let v = p ~= nil and p.x")
    clean(N .. "let w = p == nil or p.x > 0")
    clean(N .. "let u = if not (p == nil) then p.x else 0")
    clean(N .. "let t = if p == nil or p.x > 0 then 0 else p.x")
  end)
  h.it("reports a field read on nil, including after narrowing to nil", function()
    one("let n = nil\nlet z = n.x", "nil has no field 'x'")
    one(N .. "let w = p ~= nil or p.x", "nil has no field 'x'")
    clean(N .. "let w = p == nil or p.x > 0")
  end)
  h.it("doesn't narrow where the test may not have held", function()
    local B = N .. "let c: boolean = true\n"
    one(B .. "let v = c and p.x", "field access expects { x: number }, got { x: number }?")
    one(B .. "let w = c or p.x", "field access expects { x: number }, got { x: number }?")
    one(B .. "let u = if p ~= nil or c then p.x else 0", "field access expects { x: number }, got { x: number }?")
  end)
  h.it("reports a field read on a list", function()
    local L = "let ys: [number] = [1]"
    one(L .. "\nlet a = ys.y", "[number] has no field 'y'")
    h.eq(#messages(L .. "\nlet a = ys.y\nlet b: string = a"), 1)
  end)
  h.it("still accepts a field read on an any value", function()
    clean("let f u = u.y")
  end)
end)

h.describe("type declarations (#70, #71)", function()
  h.it("rejects a type named like a built-in type, at the name", function()
    local d = diags("let a = 1\ntype number = N { v: number }")
    h.eq(#d, 1)
    h.eq(d[1].message, "'number' is a built-in type")
    h.eq({ d[1].line, d[1].col }, { 2, 6 })
    for _, name in ipairs({ "string", "boolean", "any" }) do
      one("type " .. name .. " = N { v: number }", "'" .. name .. "' is a built-in type")
    end
  end)
  h.it("accepts a lowercase type name that isn't built-in", function()
    clean("type shape = S { r: number }\nlet s: shape = S { r = 1 }")
  end)
  h.it("reports a type declared twice, at the second name", function()
    local d = diags("type A = X { n: number }\ntype A = Y { m: string }")
    h.eq(#d, 1)
    h.eq(d[1].message, "type 'A' declared twice")
    h.eq({ d[1].line, d[1].col }, { 2, 6 })
    one("type A = X { n: number }\ntype A = X { n: number }", "type 'A' declared twice")
  end)
end)

h.describe("list literals against an expected type (#77)", function()
  h.it("checks each element against an annotation's element type", function()
    -- a construction checked against an expected type reports at its field, as
    -- `let s: Option(number) = Some("x")` does
    one("type Option('a) = Some(value: 'a) | None\nlet n: [Option(number)] = [Some(1), Some(\"x\")]",
      "argument 1 of 'Some' expects number, got string")
    one('let n: [string] = ["a", 2]', "element 2 is number, declared string")
  end)
  h.it("reports a nested literal at the innermost element", function()
    one('let n: [[number]] = [[1], ["x"]]', "element 1 is string, declared number")
  end)
  h.it("checks a literal passed as an argument, naming the argument", function()
    one('let f (xs: [number]) = 0\nlet a = f([1, "x"])', "element 2 of argument 1 is string, expected number")
    one('let f (xs: [[number]]) = 0\nlet a = f([[1], ["x"]])',
      "element 1 of element 2 of argument 1 is string, expected number")
  end)
  h.it("checks a literal against a nullable list type", function()
    one('let n: [number]? = [1, "a"]', "element 2 is string, declared number")
  end)
  h.it("checks a literal in a record literal's field", function()
    one('let r: { items: [number] } = { items = [1, "x"] }', "element 2 is string, declared number")
    clean("let r: { items: [number] } = { items = [], extra = 1 }")
  end)
  h.it("checks a literal returned by a lambda", function()
    one('let f: (number) -> [number] = fn x -> [x, "a"]', "element 2 is string, declared number")
    one('let g (h: (number) -> [number]) = 0\nlet a = g(fn x -> [x, "a"])',
      "element 2 is string, expected number")
  end)
  h.it("checks a branch in a lambda passed as an argument", function()
    one('let g (h: (number) -> number) = 0\nlet c: boolean = true\nlet a = g(fn x -> if c then 1 else "a")',
      "else branch is string, expected number")
  end)
  h.it("checks a record literal's fields, naming the argument", function()
    one('let r: { x: number } = { x = "a" }', "field 'x' is string, declared number")
    one('let f (r: { x: number }) = 0\nlet a = f({ x = "a" })', "field 'x' of argument 1 is string, expected number")
    one("let r: { x: number } = { y = 1 }", "'r' is declared { x: number } but assigned { y: number }")
  end)
  h.it("accepts an empty literal and an any element type", function()
    clean("let n: [number] = []")
    clean('let n: [any] = [1, "x"]')
  end)
end)

h.describe("nil as the value in list.contains and list.index_of (#81)", function()
  local L = 'let list = require("std.list")\n'
  h.it("accepts nil", function()
    clean(L .. "let a = list.contains([1], nil)")
    clean(L .. "let b = list.index_of([1], nil)")
  end)
  h.it("still checks the value against the list's element type", function()
    one(L .. 'let a = list.contains([1, 2], "x")', "argument 2 expects number?, got string")
  end)
end)
