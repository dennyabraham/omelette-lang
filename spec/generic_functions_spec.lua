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

h.describe("generic functions: calls", function()
  local MAP = "let map (xs: ['a]) (f: ('a) -> 'b): ['b] = []"
  local ID = "let id (x: 'a): 'a = x"
  local PAIR = "let pair (x: 'a) (y: 'a) = 0"
  h.it("works out the variables from the arguments", function()
    h.eq(type_of(MAP, "map([1, 2], fn x -> x + 1)"), "[number]")
    h.eq(type_of(MAP, "[1, 2] |> map(fn x -> x + 1)"), "[number]")
  end)
  h.it("gives a lambda argument the worked-out parameter types", function()
    one(MAP .. '\nlet r = map([1], fn x -> x .. "!")', "'..' expects string, got number")
  end)
  h.it("checks later arguments against what earlier ones set", function()
    one(PAIR .. '\nlet r = pair(1, "x")', "argument 2 expects number, got string")
    one(MAP .. "\nlet r = map(3, fn x -> x)", "argument 1 expects [any], got number")
    one("let fold (xs: ['a]) (init: 'b) (f: ('b, 'a) -> 'b): 'b = init\n" ..
      'let r = fold([1], 0, fn acc x -> "s")',
      "argument 3 expects (number, number) -> number, got (number, number) -> string")
  end)
  h.it("sets a variable to nil or a nullable type", function()
    h.eq(type_of(ID, "id(nil)"), "nil")
    h.eq(type_of(ID .. "\nlet n: number? = 1", "id(n)"), "number?")
    local O = "let o (x: 'a?): 'a? = x\nlet n: number? = 1"
    h.eq(type_of(O, "o(n)"), "number?")
    h.eq(type_of(O, "o(1)"), "number?")
  end)
  h.it("lets an any argument set nothing", function()
    clean(PAIR .. '\nlet f u = pair(u, "x")')
    clean(PAIR .. "\nlet f u = pair(u, 1)")
  end)
  h.it("makes a variable nothing sets any", function()
    h.eq(type_of("let mk (n: number): ['a] = []", "mk(1)"), "[any]")
  end)
  h.it("makes the variables any for a function value and a call with holes", function()
    h.eq(type_of(ID, "id"), "(any) -> any")
    h.eq(type_of(MAP .. "\nlet xs: [number] = [1]", "map(xs, _)"), "((number) -> any) -> [any]")
  end)
  h.it("works out the variables afresh in a recursive call", function()
    clean("let len (xs: ['a]): number = if #xs == 0 then 0 else 1 + len(xs)")
  end)
  h.it("keeps the same name in two functions apart", function()
    one("let f (x: 'a): 'a = x\nlet g (y: 'a): number = f(y)", "function 'g' returns 'a, declared number")
  end)
  h.it("gives only the count error, and type any, for a wrong argument count", function()
    one(MAP .. "\nlet r = map([1])", "call expects 2 argument(s), got 1")
    h.eq(type_of(MAP, "map([1])"), "[any]")
  end)
  h.it("carries types through a nested generic call", function()
    one(MAP .. '\nlet r = map(map([1], fn x -> x + 1), fn y -> y .. "")', "'..' expects string, got number")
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
  h.it("reports an undeclared variable at the variable", function()
    local d = tc.check(assert(parser.parse("let a = 1\n\nlet top: 'a = 1")))[1]
    h.eq({ d.line, d.col, d.end_line, d.end_col }, { 3, 10, 3, 12 })
  end)
  h.it("prints a generic function's type with its variables", function()
    -- the declared type, read from the declaration (a use as a value makes the variables any)
    local _, binding_of = tc.check(assert(parser.parse("let f (x: 'a) (g: ('a) -> 'b): 'b = g(x)")))
    local printed
    for _, d in pairs(binding_of) do if d.name == "f" then printed = tc.format_type(d.type) end end
    h.eq(printed, "('a, ('a) -> 'b) -> 'b")
  end)
end)
