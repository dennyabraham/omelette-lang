local h = require("spec.support.harness")
local cli = require("omelette.cli")

-- capture stdout by swapping io.write
local function capture(fn)
  local buf = {}
  local real = io.write
  io.write = function(...) for _, v in ipairs({...}) do buf[#buf + 1] = tostring(v) end end
  local code = fn()
  io.write = real
  return code, table.concat(buf)
end

h.describe("cli", function()
  h.it("build prints compiled lua to stdout when no --out", function()
    local code, out = capture(function() return cli.main({ "build", "spec/fixtures/hello.egg" }) end)
    h.eq(code, 0)
    h.truthy(out:find("function greet"))
  end)
  h.it("build --tokens dumps token types", function()
    local code, out = capture(function()
      return cli.main({ "build", "spec/fixtures/hello.egg", "--tokens" })
    end)
    h.eq(code, 0)
    h.truthy(out:find("keyword"))
  end)
  h.it("returns non-zero and prints a diagnostic on a bad file", function()
    local code, out = capture(function() return cli.main({ "build", "does/not/exist.egg" }) end)
    h.truthy(code ~= 0)
    h.truthy(out:find("error"))
  end)
  h.it("--version prints the version and exits 0", function()
    local version = require("omelette").version
    for _, flag in ipairs({ "--version", "-v" }) do
      local code, out = capture(function() return cli.main({ flag }) end)
      h.eq(code, 0)
      h.eq(out, "omelette " .. version .. "\n")
    end
    local _, usage = capture(function() return cli.main({}) end)
    h.truthy(usage:find("--version", 1, true))
  end)
  h.it("prints usage for unknown command", function()
    local code, out = capture(function() return cli.main({ "frobnicate" }) end)
    h.truthy(code ~= 0)
    h.truthy(out:find("usage"))
  end)
  h.it("run installs the searcher so a program can require the stdlib", function()
    -- resolves require("std.list") -> ./std/list.egg (CWD-relative), the same path
    -- the guide's stdlib examples rely on
    local buf, oldprint = {}, print
    _G.print = function(...)
      local p, n = {}, select("#", ...)
      for i = 1, n do p[i] = tostring((select(i, ...))) end
      buf[#buf + 1] = table.concat(p, "\t")
    end
    local code = cli.main({ "run", "spec/fixtures/uses_stdlib.egg" })
    _G.print = oldprint
    h.eq(code, 0)
    h.truthy(table.concat(buf, "\n"):find("10"))
  end)
  h.it("check prints every syntax error and exits 1", function()
    local code, out = capture(function()
      return cli.main({ "check", "spec/fixtures/two_syntax_errors.egg" })
    end)
    h.eq(code, 1)
    local _, n = out:gsub("error:", "")
    h.eq(n, 2)
  end)
end)

-- stdout (io.write), stderr (io.stderr:write) and print, captured separately
local function capture_all(fn)
  local out, err, printed = {}, {}, {}
  local real_write, real_stderr, real_print = io.write, io.stderr, _G.print
  io.write = function(...) for _, v in ipairs({...}) do out[#out + 1] = tostring(v) end end
  io.stderr = { write = function(_, ...) for _, v in ipairs({...}) do err[#err + 1] = tostring(v) end end }
  _G.print = function(...) printed[#printed + 1] = table.concat({...}, "\t") end
  local ok, code = pcall(fn)
  io.write, io.stderr, _G.print = real_write, real_stderr, real_print
  assert(ok, code)
  return code, table.concat(out), table.concat(err), table.concat(printed, "\n")
end

local W1 = "spec/fixtures/one_warning.egg"
local WARNING = "warning: unreachable arm: earlier arms already match _ (line 5, col 5)\n"

h.describe("cli: warnings", function()
  h.it("check prints a warning and a summary, and exits 0", function()
    local code, out = capture_all(function() return cli.main({ "check", W1 }) end)
    h.eq(out, WARNING .. "no type errors, 1 warning\n")
    h.eq(code, 0)
  end)
  h.it("check counts warnings in the summary", function()
    local code, out = capture_all(function() return cli.main({ "check", "spec/fixtures/two_warnings.egg" }) end)
    h.truthy(out:find("no type errors, 2 warnings\n", 1, true))
    h.eq(code, 0)
  end)
  h.it("check --fail-on-warnings exits 1 on a warning, and 0 on a clean file", function()
    local code, out = capture_all(function() return cli.main({ "check", W1, "--fail-on-warnings" }) end)
    h.eq(out, WARNING .. "no type errors, 1 warning\n")
    h.eq(code, 1)
    code, out = capture_all(function() return cli.main({ "check", "--fail-on-warnings", "spec/fixtures/hello.egg" }) end)
    h.eq(out, "no type errors\n")
    h.eq(code, 0)
  end)
  h.it("check prints an error and a warning in source order, with no summary", function()
    local code, out = capture_all(function() return cli.main({ "check", "spec/fixtures/warning_and_error.egg" }) end)
    h.truthy(out:find("^warning: unreachable arm"))
    h.truthy(out:find("\nerror: 'n' is declared number but assigned string", 1, true))
    h.eq(out:find("no type errors", 1, true), nil)
    h.eq(code, 1)
  end)
  h.it("build writes only Lua to stdout, and the warning to stderr", function()
    local code, out, err = capture_all(function() return cli.main({ "build", W1 }) end)
    h.eq(code, 0)
    h.eq(err, WARNING)
    h.eq(out:find("warning", 1, true), nil)
    h.truthy((loadstring or load)(out))
  end)
  h.it("run prints the program's output and the warning to stderr", function()
    local code, out, err, printed = capture_all(function() return cli.main({ "run", W1 }) end)
    h.eq(code, 0)
    h.eq(printed, "0")
    h.eq(out, "")
    h.eq(err, WARNING)
  end)
  h.it("lists --fail-on-warnings in the usage", function()
    local _, usage = capture_all(function() return cli.main({}) end)
    h.truthy(usage:find("--fail-on-warnings", 1, true))
  end)
end)
