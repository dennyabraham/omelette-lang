local h = require("spec.support.harness")
local parser = require("omelette.parser")
local tc = require("omelette.typecheck")

local function diags(src) return (tc.check(assert(parser.parse(src)))) end
local function messages(src)
  local out = {}
  for i, d in ipairs(diags(src)) do out[i] = d.message end
  return out
end
local function one(src, message) h.eq(messages(src), { message }) end
local function clean(src) h.eq(messages(src), {}) end

local O = "type O = S(v) | N\n"
local function on_o(arms) return O .. "let f (o: O) = match o with\n" .. arms end

h.describe("match checking: guarded arms", function()
  h.it("counts a constructor matched only by guarded arms as missing", function()
    one(on_o("  | S(v) when v > 0 -> 1\n  | N -> 0"),
      "non-exhaustive match on 'O': missing S (only guarded arms)")
    one(on_o("  | N when true -> 0\n  | S(_) -> 1"),
      "non-exhaustive match on 'O': missing N (only guarded arms)")
  end)
  h.it("lists guarded-only and absent constructors in declaration order", function()
    one(on_o("  | S(v) when v > 0 -> 1"),
      "non-exhaustive match on 'O': missing S (only guarded arms), N")
  end)
  h.it("is covered by an unguarded arm beside the guarded one", function()
    clean(on_o("  | S(v) when v > 0 -> 1\n  | S(_) -> 2\n  | N -> 0"))
    clean(on_o("  | S(v) when v > 0 -> 1\n  | _ -> 0"))
  end)
end)
