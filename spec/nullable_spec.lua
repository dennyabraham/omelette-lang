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

h.describe("nullable types: syntax", function()
  h.it("parses T? in annotations", function()
    clean("let x: number? = nil")
    clean("let f (x: number?): string? = nil")
    clean("let g (h: (number?) -> string?) = h")
  end)
  h.it("rejects a double ? and a ? in an expression", function()
    parse_fails("let x: number?? = nil")
    parse_fails("let y = 1 ? 2")
  end)
  h.it("treats any? as any and nil? as nil", function()
    clean('let x: any? = "s"')
    clean("let y: nil? = nil")
    one("let z: nil? = 1", "'z' is declared nil but assigned number")
  end)
end)

h.describe("nullable types: what fits where", function()
  h.it("accepts a T or nil where T? is expected", function()
    clean("let x: number? = 1")
    clean("let x: number? = nil")
  end)
  h.it("rejects a T? where T is expected", function()
    one("let a: number? = nil\nlet b: number = a", "'b' is declared number but assigned number?")
    one("let f (x: number?): number = x", "function 'f' returns number?, declared number")
    one("let g (n: number): number = n\nlet r (x: number?) = g(x)", "argument 1 expects number, got number?")
  end)
  h.it("rejects a T? as an operand", function()
    one("let f (x: number?) = x + 1", "arithmetic '+' expects number, got number?")
    one("let f (x: number?) = -x", "unary '-' expects number, got number?")
    one('let f (x: string?) = x .. "s"', "'..' expects string, got string?")
  end)
  h.it("lets any fit T? and T? fit any", function()
    clean("let u v = v\nlet x: number? = u(1)")
    clean("let f (x: number?) = print(x)")
  end)
  h.it("compares nullability exactly inside a function type", function()
    one("let k (f: (number?) -> number) = f\nlet j (g: (number) -> number) = k(g)",
      "argument 1 expects (number?) -> number, got (number) -> number")
  end)
end)

h.describe("nullable types: inferred from branches", function()
  local C = "let c = true\n"
  h.it("infers T? from an if with a nil branch", function()
    one(C .. "let x = if c then 1 else nil\nlet y = x + 1", "arithmetic '+' expects number, got number?")
  end)
  h.it("infers T? from match arms", function()
    one("let y = (match 1 with | 1 -> 1 | _ -> nil) + 1", "arithmetic '+' expects number, got number?")
  end)
  h.it("gives any for nil with any, with a function, or for unrelated types", function()
    clean(C .. "let u v = v\nlet x = if c then nil else u(1)\nlet y = x + 1")
    clean(C .. "let x = if c then fn a -> a else nil\nlet y = x + 1")
    clean(C .. 'let x = if c then 1 else "a"\nlet y = x + 1')
  end)
  h.it("accepts a recursive function with a nullable return", function()
    clean("let go (i: number): number? = if i > 3 then nil else go(i + 1)")
  end)
end)

h.describe("nullable types: or", function()
  h.it("gives T for a T? or a T", function()
    clean("let f (x: number?): number = x or 0")
  end)
  h.it("gives T? for a T? or nil", function()
    one("let f (x: number?): number = x or nil", "function 'f' returns number?, declared number")
  end)
  h.it("stays any when the left side isn't nullable", function()
    clean('let f x = (x or 0) .. "s"')
  end)
end)
