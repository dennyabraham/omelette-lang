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
