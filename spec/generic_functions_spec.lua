local h = require("spec.support.harness")
local lexer = require("omelette.lexer")
local parser = require("omelette.parser")
local tc = require("omelette.typecheck")

local function messages(src)
  local out = {}
  for i, d in ipairs((tc.check(assert(parser.parse(src))))) do out[i] = d.message end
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

h.describe("generic functions: syntax", function()
  h.it("lexes a type variable as one token", function()
    local toks = assert(lexer.tokenize("x: 'a"))
    h.eq(h.without_ends(toks[3]), { type = "tyvar", value = "a", line = 1, col = 4 })
    h.eq(assert(lexer.tokenize("'_x1"))[1].value, "_x1")
  end)
  h.it("rejects a quote with no name after it", function()
    local _, err = lexer.tokenize("'")
    h.eq(err.message, "unexpected character '''")
    _, err = lexer.tokenize("' a")
    h.eq(err.message, "unexpected character '''")
  end)
  h.it("parses type variables in every type position", function()
    local d = assert(parser.parse("let f (x: 'a) (xs: ['b?]) (g: ('a) -> { k: 'c }): 'a? = x")).stmts[1]
    h.eq(d.param_types[1].kind, "type_var"); h.eq(d.param_types[1].name, "a")
    h.eq(d.param_types[1].nullable, nil)
    local b = d.param_types[2].elem
    h.eq(b.kind, "type_var"); h.eq(b.name, "b"); h.eq(b.nullable, true)
    h.eq(d.param_types[3].params[1].kind, "type_var")
    h.eq(d.param_types[3].ret.fields[1].type.name, "c")
    h.eq(d.ret_type.kind, "type_var"); h.eq(d.ret_type.nullable, true)
  end)
end)

local NOT_DECLARED = "type variable 'a is not declared by an enclosing function's signature"

h.describe("lambda parameter types", function()
  local F = "let f (g: (number) -> string) = 0\n"
  local CONCAT = "'..' expects string, got number"
  h.it("takes parameter types from a call's parameter type", function()
    one(F .. 'let a = f(fn x -> x .. "!")', CONCAT)
  end)
  h.it("takes parameter types from an annotated let", function()
    one('let h: (number) -> string = fn x -> x .. "!"', CONCAT)
  end)
  h.it("takes parameter types from a declared return type, through branches", function()
    one("let k (c: boolean): (string) -> number = if c then fn s -> s + 1 else fn s -> 0",
      "arithmetic '+' expects number, got string")
  end)
  h.it("takes parameter types from a constructor field", function()
    one('type B = B(run: (number) -> string)\nlet b = B((fn x -> x .. ""))', CONCAT)
  end)
  h.it("checks a lambda with a different parameter count as before", function()
    one(F .. "let a = f(fn x y -> x)", "argument 1 expects (number) -> string, got (any, any) -> any")
  end)
end)

h.describe("generic functions: inside the body", function()
  h.it("treats a type variable as an unknown type", function()
    one("let f (x: 'a) = x + 1", "arithmetic '+' expects number, got 'a")
    one("let f (x: 'a): 'a = 1", "function 'f' returns number, declared 'a")
    one("let f (x: 'a) (y: 'b): 'b = x", "function 'f' returns 'a, declared 'b")
  end)
  h.it("accepts a variable where it is declared, and narrows its nullable", function()
    clean("let f (x: 'a): 'a = x")
    clean("let f (x: 'a?) (d: 'a): 'a = if x == nil then d else x")
  end)
  h.it("joins a variable with nil as nullable and with another type as any", function()
    local function body(other)
      return "let f (c: boolean) (x: 'a) =\n  let y = if c then x else " .. other .. "\n  let z: number = y\n  0"
    end
    one(body("nil"), "'z' is declared number but assigned 'a?")
    clean(body("1"))
  end)
  h.it("lets a local annotation use the enclosing function's variable", function()
    clean("let f (x: 'a) =\n  let y: 'a = x\n  y")
    one("let f (x: 'a) =\n  let y: 'b = x\n  y",
      "type variable 'b is not declared by an enclosing function's signature")
  end)
  h.it("shares the enclosing variable with a local function", function()
    clean("let f (x: 'a) =\n  let go (z: 'a): 'a = z\n  go(x)")
    one("let f (x: 'a) =\n  let go (z: 'a): 'a = z\n  go(1)", "argument 1 expects 'a, got number")
  end)
  h.it("reports a variable outside a function signature", function()
    one("let v: 'a = 1", NOT_DECLARED)
    one("type S = S(v: 'a)", NOT_DECLARED)
  end)
  h.it("prints a generic function's type with its variables", function()
    h.eq(type_of("let f (x: 'a) (g: ('a) -> 'b): 'b = g(x)", "f"), "('a, ('a) -> 'b) -> 'b")
  end)
end)
