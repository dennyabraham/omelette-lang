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
