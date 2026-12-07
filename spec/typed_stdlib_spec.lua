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
    h.eq(field(mt, "index_of"), "(['a], 'a) -> number?")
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
