local h = require("spec.support.harness")
local parser = require("omelette.parser")
local codegen = require("omelette.codegen")
local compiler = require("omelette.compiler")
local function eval(src) return assert(compiler.eval(src)) end
local function prog(s) return codegen.program(assert(parser.parse(s))) end
local function expr_of(s) return assert(parser.parse(s)).stmts[1].value end

local TREE = 'let list = require("std.list")\ntype Tree = Leaf(n) | Node(l, r)\n'

h.describe("constructor values: parsing", function()
  h.it("marks a constructor written bare", function()
    h.eq(expr_of("let a = Some").bare, true)
    h.eq(expr_of("let a = Some {}").bare, nil)
    h.eq(expr_of("let a = Some(1)").bare, nil)
  end)
  h.it("accepts a hole in a positional constructor's arguments", function()
    local e = expr_of("let a = P(1, _)")
    h.eq(e.kind, "construct")
    h.eq(e.args[2].kind, "hole")
  end)
end)

h.describe("constructor values: runtime", function()
  h.it("passes a constructor to list.map", function()
    local r = eval(TREE .. "pub let r = list.map([1, 2, 3], Leaf)").r
    h.eq(#r, 3)
    for i = 1, 3 do
      h.eq(r[i].__tag, "Leaf")
      h.eq(r[i][1], i)
    end
  end)
  h.it("passes a two-field constructor to list.reduce", function()
    local r = eval(TREE .. "pub let r = list.reduce([Leaf(2)], Node, Leaf(1))").r
    h.eq(r.__tag, "Node")
    h.eq(r[1][1], 1)
    h.eq(r[2][1], 2)
  end)
  h.it("applies a constructor with a hole", function()
    local r = eval(TREE .. "let f = Node(Leaf(1), _)\npub let r = f(Leaf(2))").r
    h.eq(r.__tag, "Node")
    h.eq(r[1][1], 1)
    h.eq(r[2][1], 2)
  end)
  h.it("pipes into a constructor", function()
    local m = eval(TREE .. [[
pub let a = 5 |> Leaf
pub let b = Leaf(1) |> Node(Leaf(2))
let f = Leaf(1) |> Node(_, Leaf(2))
pub let c = f(Leaf(3))
]])
    h.eq(m.a.__tag, "Leaf")
    h.eq(m.a[1], 5)
    h.eq(m.b.__tag, "Node")
    h.eq(m.b[1][1], 1)
    h.eq(m.b[2][1], 2)
    -- Node(Leaf(1), _, Leaf(2)): the hole is the second field
    h.eq(m.c[1][1], 1)
    h.eq(m.c[2][1], 3)
    h.eq(m.c[3][1], 2)
  end)
  h.it("is a function before its declaration and in nested positions", function()
    local m = eval([[
let early = Leaf
type Tree = Leaf(n) | Node(l, r)
let inner u = Leaf
let lam = fn u -> Leaf
let arm = match 1 with | _ -> Leaf
let comp = [ Leaf | x <- [1] ]
let first = comp[1]
pub let a = early(1)
pub let b = inner(0)(1)
pub let c = lam(0)(1)
pub let d = arm(1)
pub let e = first(1)
]])
    for _, k in ipairs({ "a", "b", "c", "d", "e" }) do
      h.eq(m[k].__tag, "Leaf")
      h.eq(m[k][1], 1)
    end
  end)
  h.it("pipes into an undeclared constructor", function()
    local r = eval("pub let r = 1 |> Foo").r
    h.eq(r.__tag, "Foo")
    h.eq(r[1], 1)
  end)
end)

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

local OPTION = 'let list = require("std.list")\ntype Option(\'a) = Some(value: \'a) | None'
local PAIR = 'let list = require("std.list")\ntype Pair(\'a) = Pair(x: \'a, y: \'a)'

h.describe("constructor values: types", function()
  h.it("gives a bare constructor its declaration's function type", function()
    h.eq(type_of(TREE, "Leaf"), "(any) -> Tree")
    h.eq(type_of(TREE, "Node"), "(any, any) -> Tree")
    h.eq(type_of(TREE, "list.map([1, 2], Leaf)"), "[Tree]")
    clean(TREE .. "let ts = list.map([1, 2], Leaf)")
  end)
  h.it("fills a generic constructor's variables with any", function()
    h.eq(type_of(OPTION, "Some"), "(any) -> Option(any)")
    h.eq(type_of(OPTION, "list.map([1, 2], Some)"), "[Option(any)]")
    h.eq(type_of(OPTION, "Some(1)"), "Option(number)")
  end)
  h.it("gives a constructor with a hole a function type", function()
    h.eq(type_of(PAIR, "Pair(1, _)"), "(number) -> Pair(number)")
    h.eq(#messages(PAIR .. "\nlet ps = list.map([1], Pair(\"a\", _))"), 1)
    one(PAIR .. "\nlet p = Pair(_)", "constructor 'Pair' expects 2 arguments, got 1")
  end)
  h.it("leaves named-field and nullary constructors as they were", function()
    local shape = "type Shape = Circle { radius: number } | Origin"
    one(shape .. "\nlet c = Circle", "missing field 'radius' for constructor 'Circle'")
    h.eq(type_of(shape, "Origin"), "Shape")
  end)
  h.it("checks a pipe into a constructor as the construction", function()
    h.eq(type_of(OPTION, "5 |> Some"), "Option(number)")
    one(PAIR .. '\nlet p = "x" |> Pair(1)', "argument 2 of 'Pair' expects string, got number")
  end)
  h.it("fills an undecided variable of a constructor with a hole with any", function()
    h.eq(type_of("type P('a, 'b) = P(x: 'a, y: 'b)", "P(1, _)"), "(any) -> P(number, any)")
  end)
end)

local ADD = 'let list = require("std.list")\nlet add (x: number) (y: number): number = x + y'

h.describe("partial application: types", function()
  h.it("gives a call with a hole a function type", function()
    h.eq(type_of(ADD, "add(1, _)"), "(number) -> number")
    h.eq(type_of(ADD, "list.map([1, 2], add(1, _))"), "[number]")
    clean(ADD .. "\nlet ns = list.map([1, 2], add(1, _))")
  end)
  h.it("checks the given arguments", function()
    one(ADD .. '\nlet f = add("x", _)', "argument 1 expects number, got string")
  end)
  h.it("counts holes toward the argument count", function()
    one(ADD .. "\nlet f = add(1, 2, _)", "call expects 2 argument(s), got 3")
    one(ADD .. "\nlet f = 3 |> add(_, 1)", "call expects 2 argument(s), got 3 (the piped value is argument 1)")
  end)
  h.it("fills a generic function's undecided variables with any", function()
    h.eq(type_of(ADD, "list.map(_, fn x -> x)"), "([any]) -> [any]")
  end)
  h.it("leaves a call with holes on an unknown function as any", function()
    clean("let g = print(_)\nlet z: number = g")
    clean("let f a b = a\nlet g = f(1, _)")
  end)
end)

local function parse_error(src)
  local _, err = parser.parse(src)
  return err and err.message
end
local RESERVED = "names starting with '__' are reserved"

h.describe("reserved names", function()
  h.it("rejects a name starting with __ wherever a name is bound or used", function()
    for _, src in ipairs({
      "let __p1 = 5",
      "let f __x = 1",
      "let f (__x: number) = 1",
      "let g = fn __x -> 1",
      "let a = __p1",
      "let xs = [ 1 | __x <- [1] ]",
      "let xs = [ 1 | k, __v <- {} ]",
      "let [__a] = [1]",
      "let { __a } = { __a = 1 }",
      "let r = match 1 with | __a -> 1",
    }) do
      h.eq(parse_error(src), RESERVED)
    end
  end)
  h.it("allows __ in field names and inside a name", function()
    h.eq(parse_error("let r = { __a = 1 }.__a"), nil)
    h.eq(parse_error("let { __a: a } = { __a = 1 }"), nil)
    h.eq(parse_error("let a__b = 1"), nil)
  end)
  h.it("keeps the REPL's result line working", function()
    local repl = require("omelette.repl")
    local s = repl.new_session()
    local _, err
    _, err, s = repl.eval_line("let x = 2", s)
    h.eq(err, nil)
    h.eq((repl.eval_line("x + 1", s)), 3)
  end)
end)

h.describe("pipes into constructors that aren't positional", function()
  h.it("rejects a pipe into a constructor with braces", function()
    h.eq(parse_error("let c = 1 |> Circle { radius = 1 }"),
      "cannot pipe into 'Circle { … }': a pipe passes its value as the first positional argument")
  end)
  h.it("says a nullary constructor takes no arguments", function()
    local shape = "type Shape = Circle { radius: number } | Origin"
    one(shape .. "\nlet o = 1 |> Origin", "constructor 'Origin' takes no arguments")
    one(shape .. "\nlet o = Origin(1)", "constructor 'Origin' takes no arguments")
    one(shape .. "\nlet c = 1 |> Circle", "constructor 'Circle' takes named fields, not positional arguments")
  end)
end)

h.describe("constructor values: unchanged output", function()
  h.it("compiles constructors that aren't functions as before", function()
    h.eq(prog([[
type Option = Some(a) | None
type Shape = Circle { r } | Z()
let x = Some(1)
let y = None
let s = Circle { r = 2 }
let z = Z()
let u = Foo
let c = Circle
let f = add(1, _)
let g = 1 |> f]]), [[
local M = {}
local x, y, s, z, u, c, f, g
x = { __tag = "Some", 1 }
y = { __tag = "None" }
s = { __tag = "Circle", r = 2 }
z = { __tag = "Z" }
u = { __tag = "Foo" }
c = { __tag = "Circle" }
f = (function(__p1) return add(1, __p1) end)
g = f(1)
return M]])
  end)
end)
