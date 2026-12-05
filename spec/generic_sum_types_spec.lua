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

local function parse_error(src)
  local prog, err = parser.parse(src)
  h.eq(prog, nil)
  return err.message
end

h.describe("generic sum types: syntax", function()
  h.it("parses a type's variables", function()
    local d = assert(parser.parse("type Pair('a, 'b) = Pair(x: 'a, y: 'b)")).stmts[1]
    h.eq(d.params, { "a", "b" })
    h.eq(d.param_toks[2].value, "b")
  end)
  h.it("rejects an empty or repeated variable list", function()
    h.eq(parse_error("type Option() = None"), "a type's variable list needs at least one variable")
    h.eq(parse_error("type P('a, 'a) = P(x: 'a)"), "type variable 'a listed twice")
  end)
  h.it("parses type arguments in annotations", function()
    local d = assert(parser.parse(
      "let f (o: Option(number)?) (p: Pair([string], 'a)): Option('a) = o")).stmts[1]
    local o, p = d.param_types[1], d.param_types[2]
    h.eq(o.kind, "type_name"); h.eq(o.name, "Option"); h.eq(#o.args, 1)
    h.eq(o.args[1].name, "number"); h.eq(o.nullable, true)
    h.eq(#p.args, 2); h.eq(p.args[1].kind, "list_type"); h.eq(p.args[2].kind, "type_var")
    h.eq(d.ret_type.args[1].kind, "type_var")
  end)
  h.it("leaves a type without variables as it was", function()
    local d = assert(parser.parse("type T = A | B\nlet x: T = A")).stmts
    h.eq(d[1].params, nil)
    h.eq(d[2].value_type.args, nil)
  end)
end)

local OPT = "type Option('a) = Some(value: 'a) | None\n"
local NOT_DECLARED = " is not declared by an enclosing function's signature"

h.describe("generic sum types: annotations", function()
  h.it("prints a sum type with its arguments", function()
    one(OPT .. "let o: Option(number) = nil", "'o' is declared Option(number) but assigned nil")
  end)
  h.it("reports a wrong number of type arguments", function()
    one(OPT .. "let o: Option = None", "'Option' takes 1 type argument, got 0")
    one("type Shape = Dot\nlet s: Shape(number) = Dot", "'Shape' takes 0 type arguments, got 1")
    one("type Pair('a, 'b) = Pair(x: 'a, y: 'b)\nlet f (p: Pair(number)) = p",
      "'Pair' takes 2 type arguments, got 1")
    one(OPT .. "let f (o: Option) = o", "'Option' takes 1 type argument, got 0")
  end)
  h.it("reads an unknown name with arguments as any", function()
    clean("let f (x: Foo(number)) = x + 1")
    one("let v: Foo('z) = 1", "type variable 'z" .. NOT_DECLARED)
  end)
  h.it("lets a type's fields use only its own variables", function()
    local d = tc.check(assert(parser.parse("type T('a) = A(x: 'b)")))
    h.eq(#d, 1)
    h.eq(d[1].message, "type variable 'b" .. NOT_DECLARED)
    h.eq({ d[1].line, d[1].col }, { 1, 19 })
    clean("type T('a) = A(x: 'a) | B")
    clean("type U('a) = U")
  end)
  h.it("fits by argument", function()
    local f = OPT .. "let f (o: Option(number?)) = o\n"
    clean(f .. "let g (o: Option(number)) = f(o)")
    one(f .. "let g (o: Option(string)) = f(o)",
      "argument 1 expects Option(number?), got Option(string)")
    one(OPT .. "type Box('a) = Box(v: 'a)\nlet f (o: Option(number)) = o\nlet g (b: Box(number)) = f(b)",
      "argument 1 expects Option(number), got Box(number)")
  end)
  h.it("joins an any argument with the other side's", function()
    local pre = OPT .. "let c = true\nlet a: Option(number) = None\nlet b: Option(any) = None"
    h.eq(type_of(pre, "if c then a else b"), "Option(number)")
    h.eq(type_of(pre, "if c then b else a"), "Option(number)")
  end)
end)

local TREE = "type Tree('a) = Leaf(v: 'a) | Node(l: Tree('a), r: Tree('a))\n"
local UNWRAP = OPT .. "let unwrap (o: Option('a)) (d: 'a): 'a = d\n"

h.describe("generic sum types: building values", function()
  h.it("works out the variables from the field values", function()
    h.eq(type_of(OPT, "Some(1)"), "Option(number)")
    h.eq(type_of(OPT, "None"), "Option(any)")
    h.eq(type_of(OPT, "Some([1])"), "Option([number])")
    h.eq(type_of("type Option('a) = Some { value: 'a } | None", 'Some { value = "x" }'), "Option(string)")
  end)
  h.it("checks later fields against the first", function()
    one("type Pair('a) = Pair(x: 'a, y: 'a)\nlet p = Pair(1, \"x\")",
      "argument 2 of 'Pair' expects number, got string")
  end)
  h.it("fills the variables from an expected type first", function()
    one(OPT .. 'let o: Option(number) = Some("x")', "argument 1 of 'Some' expects number, got string")
    one(OPT .. 'let o: Option((number) -> string) = Some((fn x -> x .. "!"))',
      "'..' expects string, got number")
  end)
  h.it("builds a recursive type from the leaves up", function()
    h.eq(type_of(TREE, "Node(Leaf(1), Leaf(2))"), "Tree(number)")
    one(TREE .. 'let t = Node(Leaf(1), Leaf("x"))', "argument 1 of 'Leaf' expects number, got string")
  end)
  h.it("gives an if with None in either branch the other's type", function()
    h.eq(type_of(OPT .. "let c = true", "if c then None else Some(1)"), "Option(number)")
    h.eq(type_of(OPT .. "let c = true", "if c then Some(1) else None"), "Option(number)")
  end)
  h.it("works out a generic function's variables from a generic type", function()
    h.eq(type_of(UNWRAP, "unwrap(Some(1), 0)"), "number")
    one(UNWRAP .. 'let u = unwrap(Some(1), "x")', "argument 2 expects number, got string")
  end)
  h.it("builds a value inside a generic function", function()
    local wrap = OPT .. "let wrap (x: 'a): Option('a) = Some(x)"
    clean(wrap)
    h.eq(type_of(wrap, "wrap(1)"), "Option(number)")
  end)
  h.it("leaves a constructor without variables as it was", function()
    one('type Shape = Circle(r: number)\nlet c = Circle("x")', "argument 1 of 'Circle' expects number, got string")
  end)
end)

local PLUS = "arithmetic '+' expects number, got string"

h.describe("generic sum types: patterns", function()
  h.it("binds a field with the subject's argument", function()
    local f = "let f (o: Option(%s)) = match o with | Some(value) -> value + 1 | None -> 0"
    one(OPT .. f:format("string"), PLUS)
    clean(OPT .. f:format("number"))
  end)
  h.it("binds a record-style field with the subject's argument", function()
    one("type Option('a) = Some { value: 'a } | None\n"
      .. "let f (o: Option(string)) = match o with | Some { value } -> value + 1 | None -> 0", PLUS)
  end)
  h.it("binds any on a subject of unknown type", function()
    clean(OPT .. "let f o = match o with | Some(value) -> value + 1 | None -> 0")
  end)
  h.it("binds through a nullable subject", function()
    one(OPT .. "let f (o: Option(string)?) = match o with | nil -> 0 | Some(value) -> value + 1 | None -> 0",
      PLUS)
  end)
  h.it("checks a generic function that matches on a generic type", function()
    local u = OPT .. "let unwrap (o: Option('a)) (d: 'a): 'a = match o with | Some(value) -> value | None -> d"
    clean(u)
    h.eq(type_of(u, "unwrap(Some(1), 0)"), "number")
  end)
end)
