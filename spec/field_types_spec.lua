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
