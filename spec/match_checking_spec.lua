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

local O = "type O = S(v) | N\n"
local function on_o(arms) return O .. "let f (o: O) = match o with\n" .. arms end

h.describe("match checking: guarded arms", function()
  h.it("counts a constructor matched only by guarded arms as missing", function()
    one(on_o("  | S(v) when v > 0 -> 1\n  | N -> 0"),
      "non-exhaustive match on 'O': missing S (only guarded arms)")
    one(on_o("  | N when true -> 0\n  | S(_) -> 1"),
      "non-exhaustive match on 'O': missing N (only guarded arms)")
  end)
  h.it("lists guarded-only and absent constructors in declaration order", function()
    one(on_o("  | S(v) when v > 0 -> 1"),
      "non-exhaustive match on 'O': missing S (only guarded arms), N")
  end)
  h.it("is covered by an unguarded arm beside the guarded one", function()
    clean(on_o("  | S(v) when v > 0 -> 1\n  | S(_) -> 2\n  | N -> 0"))
    clean(on_o("  | S(v) when v > 0 -> 1\n  | _ -> 0"))
  end)
end)

-- The messages of the warnings alone.
local function warnings(src)
  local out = {}
  for _, d in ipairs(diags(src)) do
    if d.severity == "warning" then out[#out + 1] = d.message end
  end
  return out
end
local function warns(src, text) h.eq(warnings(src), { "unreachable arm: earlier arms already match " .. text }) end
local function quiet(src) h.eq(warnings(src), {}) end
-- The { line, col, end_line, end_col } of the last `text` in src.
local function last_span(src, text)
  local i, at = 0, nil
  while true do
    local j = src:find(text, i + 1, true)
    if not j then break end
    at, i = j, j
  end
  local line, col = 1, at
  for nl in src:sub(1, at - 1):gmatch("()\n") do line, col = line + 1, at - nl end
  return { line, col, line, col + #text }
end

h.describe("match checking: unreachable arms", function()
  h.it("warns about an arm after a catch-all", function()
    warns(on_o("  | _ -> 0\n  | N -> 1"), "N")
  end)
  h.it("warns about an arm the arms above cover together", function()
    warns("type O = S(v: O) | N\nlet f (o: O) = match o with\n  | S(N) -> 1\n  | S(S(_)) -> 2\n  | S(_) -> 3\n  | N -> 0", "S(_)")
    warns("type P = P(a, b)\nlet f (p: P) = match p with\n  | P(1, _) -> 1\n  | P(1, 2) -> 2\n  | _ -> 3",
      "P(1, 2)")
  end)
  h.it("treats a sum type's constructors as a complete set", function()
    warns(on_o("  | S(_) -> 1\n  | N -> 0\n  | _ -> 2"), "_")
  end)
  h.it("treats true and false as a complete set, and other literals as distinct", function()
    warns("let f n = match n with\n  | 1 -> \"a\"\n  | 1 -> \"b\"\n  | _ -> \"c\"", "1")
    warns("let f (b: boolean) = match b with\n  | true -> 1\n  | false -> 2\n  | _ -> 3", "_")
    warns("type B = S(v: boolean) | N\nlet f (o: B) = match o with\n  | S(true) -> 1\n  | S(false) -> 2\n  | S(_) -> 3\n  | N -> 0",
      "S(_)")
    quiet("let f n = match n with\n  | 1 -> \"a\"\n  | 2 -> \"b\"\n  | _ -> \"c\"")
  end)
  h.it("uses a complete set only for a value known to be of that type", function()
    quiet(O .. "let f (o: O?) = match o with\n  | S(_) -> 1\n  | N -> 2\n  | _ -> 3")
    quiet(O .. "let f x = match x with\n  | S(_) -> 1\n  | N -> 2\n  | _ -> 3")
    quiet("let g (b: boolean?) = match b with\n  | true -> 1\n  | false -> 2\n  | _ -> 3")
    quiet(on_o("  | S(S(_)) -> 1\n  | S(N) -> 2\n  | S(3) -> 3\n  | N -> 4\n  | S(_) -> 5"))
  end)
  h.it("counts nil with the constructors of a nullable sum type", function()
    warns(O .. "let f (o: O?) = match o with\n  | nil -> 0\n  | S(_) -> 1\n  | N -> 2\n  | _ -> 3", "_")
    warns("let g (b: boolean?) = match b with\n  | nil -> 0\n  | true -> 1\n  | false -> 2\n  | _ -> 3", "_")
  end)
  h.it("uses a constructor field's declared type for a complete set inside it", function()
    warns("type T = W(o: O) | Z\n" .. O .. "let f (t: T) = match t with\n  | W(S(_)) -> 1\n  | W(N) -> 2\n  | W(_) -> 3\n  | Z -> 0",
      "W(_)")
  end)
  h.it("gives a constructor pattern of the wrong arity its error and no warning", function()
    h.eq(messages("type Q = Q(x, y)\nlet f (q: Q) = match q with\n  | Q(_, _) -> 1\n  | Q(1) -> 2"),
      { "constructor 'Q' expects 2 arguments, got 1" })
  end)
  h.it("doesn't warn when a value still reaches the arm", function()
    quiet(on_o("  | S(1) -> 1\n  | S(_) -> 2\n  | N -> 0"))
    quiet(on_o("  | S(v) when v > 0 -> 1\n  | S(_) -> 2\n  | N -> 0"))
  end)
  h.it("warns about a guarded arm the arms above already cover", function()
    warns(on_o("  | _ -> 0\n  | S(v) when v > 0 -> 1"), "S(v)")
  end)
  h.it("reads a named-field pattern in field order", function()
    warns("type R = R { a, b }\nlet f (r: R) = match r with\n  | R { a } -> 1\n  | R { a, b } -> 2", "R { a, b }")
    warns("type R = R { a, b }\nlet f (r: R) = match r with\n  | R { b: 1 } -> 1\n  | R { a: _, b: 1 } -> 2\n  | _ -> 0",
      "R { a: _, b: 1 }")
  end)
  h.it("reports at the arm's pattern", function()
    local src = on_o("  | _ -> 0\n  | S(x) -> 1")
    local ws = {}
    for _, d in ipairs(diags(src)) do
      if d.severity == "warning" then ws[#ws + 1] = { d.line, d.col, d.end_line, d.end_col } end
    end
    h.eq(ws, { last_span(src, "S(x)") })
  end)
  h.it("warns once, and reports exhaustiveness once, for a match checked against a declared type", function()
    local src = O .. "let f (o: O): number = match o with\n  | S(_) -> 1\n  | S(x) -> 2"
    h.eq(messages(src), { "non-exhaustive match on 'O': missing N",
      "unreachable arm: earlier arms already match S(x)" })
  end)
  h.it("gives an exhaustiveness error and a warning in one match", function()
    h.eq(messages(on_o("  | S(_) -> 1\n  | S(x) -> 2")), { "non-exhaustive match on 'O': missing N",
      "unreachable arm: earlier arms already match S(x)" })
  end)
  h.it("treats list and record patterns conservatively", function()
    quiet("let f r = match r with\n  | { x } -> 1\n  | { x, y } -> 2\n  | _ -> 0")
    quiet("let f xs = match xs with\n  | [a] -> 1\n  | [a, b] -> 2\n  | _ -> 0")
    warns("let f xs = match xs with\n  | [a] -> 1\n  | [b] -> 2\n  | _ -> 0", "[b]")
    warns("let f xs = match xs with\n  | _ -> 0\n  | [a, b] -> 1", "[a, b]")
    warns("let f r = match r with\n  | { x, y: 1 } -> 1\n  | { x: z, y: 1 } -> 2\n  | _ -> 0", "{ x: z, y: 1 }")
  end)
  h.it("treats an undeclared constructor as its own case", function()
    quiet("let f v = match v with\n  | Foo -> 1\n  | _ -> 2")
    warns("let f v = match v with\n  | Foo -> 1\n  | Foo -> 2\n  | _ -> 3", "Foo")
  end)
  h.it("is quiet for a nil arm before a sum type's constructors", function()
    clean(O .. "let f (o: O?) = match o with\n  | nil -> 0\n  | S(_) -> 1\n  | N -> 2")
  end)
  h.it("prints patterns in source form", function()
    warns("let f v = match v with\n  | _ -> 0\n  | -1 -> 1", "-1")
    warns("let f v = match v with\n  | _ -> 0\n  | \"s\" -> 1", "\"s\"")
    warns("let f v = match v with\n  | _ -> 0\n  | nil -> 1", "nil")
    warns("let f v = match v with\n  | _ -> 0\n  | (a, b) -> 1", "[a, b]")
  end)
  h.it("leaves error diagnostics without a severity", function()
    local d = diags(on_o("  | S(_) -> 1"))
    h.eq(#d, 1); h.eq(d[1].severity, nil)
  end)
end)
