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
