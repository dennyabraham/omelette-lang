local h = require("spec.support.harness")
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

local SHAPE = "type Shape = Circle { radius: number } | Rect { width: number, height } | Origin"
local TREE = "type Tree = Leaf(n: number) | Node(l: Tree, r: Tree)"
local OPTION = "type Option = Some(value) | None"

h.describe("field types: syntax", function()
  h.it("parses typed, untyped and mixed fields", function()
    clean(SHAPE)
    clean(TREE)
    clean("type P = Pair { key: string, value }")
    clean("type F = F { a: number?, b: [number], c: { x: number }, d: (number) -> number }")
    clean("type G = G(a: number?, b: [number], c)")
  end)
end)

h.describe("field types: the sum type", function()
  h.it("checks a value annotated with a sum type's name", function()
    one(SHAPE .. "\nlet s: Shape = 3", "'s' is declared Shape but assigned number")
    clean(SHAPE .. "\nlet f (s: Shape): Shape? = s")
    clean(SHAPE .. "\nlet f (s: Shape): any = s")
    one(SHAPE .. "\nlet f (s: Shape?): Shape = s", "function 'f' returns Shape?, declared Shape")
  end)
  h.it("keeps sum types apart from each other and from records", function()
    one(SHAPE .. "\n" .. OPTION .. "\nlet f (o: Option): Shape = o",
      "function 'f' returns Option, declared Shape")
    one(SHAPE .. "\nlet f (p: { radius: number }): Shape = p",
      "function 'f' returns { radius: number }, declared Shape")
  end)
  h.it("resolves a type used before its declaration", function()
    h.eq(type_of("let f (t: Tree) = t\n" .. TREE .. "\nlet g (u: Tree): Tree = u", "g"), "(Tree) -> Tree")
    one("let f (t: Tree): number = t\n" .. TREE, "function 'f' returns Tree, declared number")
  end)
  h.it("leaves an unknown type name any", function()
    clean("let f (s: Foo): number = s")
  end)
  h.it("leaves a field read on a sum value any", function()
    clean(SHAPE .. '\nlet f (s: Shape) = s.radius .. "x"')
  end)
end)

h.describe("field types: building a value", function()
  h.it("gives a constructor its sum type", function()
    h.eq(type_of(SHAPE, "Circle { radius = 1 }"), "Shape")
    h.eq(type_of(SHAPE, "Origin"), "Shape")
    h.eq(type_of(TREE, "Node(Leaf(1), Leaf(2))"), "Tree")
    h.eq(type_of("", "Undeclared { a = 1 }"), nil)
  end)
  h.it("checks field values against field types", function()
    one(SHAPE .. '\nlet c = Circle { radius = "big" }', "field 'radius' of 'Circle' expects number, got string")
    one(TREE .. "\nlet t = Node(1, Leaf(2))", "argument 1 of 'Node' expects Tree, got number")
    clean(SHAPE .. '\nlet r = Rect { width = 1, height = "x" }')
  end)
  h.it("reports only the count when the argument count is wrong", function()
    one(TREE .. "\nlet t = Node(Leaf(1))", "constructor 'Node' expects 2 arguments, got 1")
  end)
  h.it("passes a nullary constructor where its sum type is expected", function()
    clean(SHAPE .. "\nlet f (s: Shape) = 0\nlet a = f(Origin)")
    one(SHAPE .. "\nlet f (s: Shape) = 0\nlet a = f(3)", "argument 1 expects Shape, got number")
  end)
  h.it("checks each branch of a field value", function()
    one(SHAPE .. '\nlet c = true\nlet v = Circle { radius = (if c then 1 else "x") }',
      "else branch is string, declared number")
  end)
  h.it("leaves field reads and updates on a constructed value any", function()
    clean(SHAPE .. "\nlet r = (Circle { radius = 1 }).radius + 1")
    h.eq(type_of(SHAPE, "{ (Circle { radius = 1 }) with radius = 2 }"), nil)
  end)
end)

h.describe("field types: patterns", function()
  h.it("binds named fields with their types", function()
    one(SHAPE .. '\nlet f (s: Shape) = match s with | Circle { radius } -> radius .. "x" | _ -> ""',
      "'..' expects string, got number")
  end)
  h.it("binds positional fields by position, and nested patterns", function()
    one(TREE .. "\nlet f (t: Tree) = match t with | Node(l, r) -> l + 1 | _ -> 0",
      "arithmetic '+' expects number, got Tree")
    one(TREE .. '\nlet f (t: Tree) = match t with | Node(Leaf(n), r) -> n .. "x" | _ -> ""',
      "'..' expects string, got number")
  end)
  h.it("rejects a constructor pattern on another type", function()
    one(SHAPE .. "\n" .. OPTION .. "\nlet f (o: Option) = match o with | Circle { radius } -> 0 | _ -> 0",
      "constructor pattern 'Circle' expects Shape, got Option")
  end)
  h.it("binds field types on an unannotated subject, with no type error", function()
    one(SHAPE .. '\nlet area s = match s with | Circle { radius } -> radius .. "x" | _ -> ""',
      "'..' expects string, got number")
  end)
  h.it("binds field types on a nullable subject only after a nil arm", function()
    clean(SHAPE .. "\nlet f (s: Shape?) = match s with | nil -> 0 | Circle { radius } -> radius + 1 | _ -> 0")
    one(SHAPE .. '\nlet f (s: Shape?) = match s with | nil -> "" | Circle { radius } -> radius .. "x" | _ -> ""',
      "'..' expects string, got number")
    clean(SHAPE .. '\nlet f (s: Shape?) = match s with | Circle { radius } -> radius .. "x" | _ -> ""')
  end)
end)
