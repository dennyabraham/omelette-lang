-- Bundle omelette/*.lua into one self-contained `omelette` script via package.preload.
local M = {}

local build_std = require("build.build-std")

-- A dotted name is a file in a subdirectory: "lsp.rpc" is omelette/lsp/rpc.lua.
local MODULES = {
  "lexer", "errors", "resolver", "parser", "codegen", "typecheck",
  "compiler", "searcher", "repl", "json", "lsp.rpc", "lsp.position", "lsp.tokens",
  "lsp.names", "lsp.symbols", "lsp.server", "cli", "init",
}

local function read(path)
  local fh = assert(io.open(path, "r"), "cannot read " .. path)
  local s = fh:read("*a"); fh:close()
  return s
end

function M.build()
  local parts = { "#!/usr/bin/env lua" }
  for _, name in ipairs(MODULES) do
    local mod = (name == "init") and "omelette" or ("omelette." .. name)
    parts[#parts + 1] = 'package.preload["' .. mod .. '"] = function(...)'
    parts[#parts + 1] = read("omelette/" .. name:gsub("%.", "/") .. ".lua")
    parts[#parts + 1] = "end"
  end
  -- embed the stdlib as package.preload["std.*"] so `require("std.list")` resolves from any
  -- cwd (Lua's preload searcher precedes the .egg searcher); std/*.egg compiled at build time
  parts[#parts + 1] = build_std.preload_block()
  -- and the stdlib's .egg source, from which the checker reads the stdlib's types
  parts[#parts + 1] = build_std.source_block()
  -- os.exit with the CLI's status (a top-level `return` is ignored, so the
  -- single-file binary would otherwise always exit 0 — breaking `check` in scripts)
  parts[#parts + 1] = 'os.exit(require("omelette.cli").main(arg))'
  return table.concat(parts, "\n")
end

-- run directly: `luajit build/amalgamate.lua > dist/omelette`
if arg and arg[0] and arg[0]:find("amalgamate") then
  io.write(M.build())
  os.exit(0)
end

return M
