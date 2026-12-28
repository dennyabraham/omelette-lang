local h = require("spec.support.harness")
local parser = require("omelette.parser")
local tc = require("omelette.typecheck")

local function messages(src)
  local out = {}
  for i, d in ipairs((tc.check(assert(parser.parse(src))))) do out[i] = d.message end
  return out
end

local function read(path)
  local fh = assert(io.open(path, "r"))
  local s = fh:read("*a"); fh:close()
  return s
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

local L = 'let list = require("std.list")\n'

local function field(mt, name) return mt.fields[name] and tc.format_type(mt.fields[name]) end

h.describe("typed stdlib: signatures", function()
  for _, leaf in ipairs({ "list", "string", "table" }) do
    h.it("std/" .. leaf .. ".egg checks clean", function()
      h.eq(messages(read("std/" .. leaf .. ".egg")), {})
    end)
  end
end)

h.describe("typed stdlib: module types", function()
  h.it("gives std.list's pub functions their signatures", function()
    local mt = tc.module_type(read("std/list.egg"), "std.list")
    h.eq(tc.format_type(mt), "std.list")
    h.eq(field(mt, "map"), "(['a], ('a) -> 'b) -> ['b]")
    h.eq(field(mt, "min"), "(['a]) -> 'a?")
    h.eq(field(mt, "index_of"), "(['a], 'a?) -> number?")
    h.eq(field(mt, "sum"), "([number]) -> number")
  end)
  h.it("leaves out a module's non-pub helpers", function()
    local mt = tc.module_type(read("std/list.egg"), "std.list")
    h.eq(mt.fields.reduce_go, nil)
  end)
  h.it("gives std.string and std.table their signatures", function()
    h.eq(field(tc.module_type(read("std/string.egg"), "std.string"), "split"), "(string, string) -> [string]")
    local t = tc.module_type(read("std/table.egg"), "std.table")
    h.eq(field(t, "size"), "(any) -> number")
    h.eq(field(t, "keys"), "(any) -> [any]")
  end)
  h.it("is nil for a source that doesn't parse", function()
    h.eq(tc.module_type("let x =", "std.list"), nil)
  end)
end)

h.describe("typed stdlib: requires", function()
  h.it("gives a stdlib require the module's type", function()
    h.eq(type_of(L, "list"), "std.list")
  end)
  h.it("reports a name the module doesn't have", function()
    one(L .. "let n = list.nope", "std.list has no field 'nope'")
  end)
  h.it("checks a call's arguments", function()
    one(L .. 'let n = list.sum(["a"])', "element 1 of argument 1 is string, expected number")
  end)
  h.it("gives a lambda its parameter types", function()
    one(L .. 'let r = list.map([1, 2], fn x -> x .. "!")', "'..' expects string, got number")
  end)
  h.it("returns a nullable from min", function()
    one(L .. "let n = list.min([3, 1]) + 1", "arithmetic '+' expects number, got number?")
    clean(L .. "let n = (list.min([3, 1]) or 0) + 1")
  end)
  h.it("works out a call's type variables", function()
    h.eq(type_of(L, "list.map([1], fn x -> x + 1)"), "[number]")
    h.eq(type_of("", 'require("std.string").split("a b", " ")'), "[string]")
  end)
  h.it("checks a value against the list's element type", function()
    one(L .. 'let b = list.contains([1, 2], "x")', "argument 2 expects number?, got string")
    one(L .. 'let i = list.index_of([1, 2], "x")', "argument 2 expects number?, got string")
  end)
  h.it("makes a stdlib function's variables any when it's used as a value", function()
    h.eq(type_of(L, "list.map"), "([any], (any) -> any) -> [any]")
    one(L .. "let s: string = list.map",
      "'s' is declared string but assigned ([any], (any) -> any) -> [any]")
    h.eq(type_of(L, "[1, 2] |> list.sum"), "number")
  end)
  h.it("leaves a require the program binds itself alone", function()
    h.eq(type_of("let require (m: string): number = 1",'require("std.list")'), "number")
  end)
  h.it("leaves other requires as any", function()
    h.eq(type_of("", 'require("std.nope")'), nil)
    clean('let name = "std.list"\nlet l = require(name)\nlet n = l.nope')
  end)
  h.it("is any when the module's source doesn't parse", function()
    local saved = package.loaded["omelette.stdsrc"]
    package.loaded["omelette.stdsrc"] = { ["std.list"] = "let x =" }
    local ok, err = pcall(function()
      h.eq(type_of(L, "list"), nil)
      clean(L .. "let n = list.nope")
    end)
    package.loaded["omelette.stdsrc"] = saved
    assert(ok, err)
  end)
  h.it("reads std/*.egg again on each check, for an editor that keeps running", function()
    local real_open, text = io.open, "pub let first (n: number): number = n"
    io.open = function(path, mode)
      if path:match("std/list%.egg$") then
        return { read = function() return text end, close = function() end }
      end
      return real_open(path, mode)
    end
    local ok, err = pcall(function()
      h.eq(type_of(L, "list.first"), "(number) -> number")
      text = "pub let second (s: string): string = s"
      h.eq(type_of(L, "list.second"), "(string) -> string")
    end)
    io.open = real_open
    assert(ok, err)
  end)
end)
