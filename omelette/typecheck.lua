-- optional, erased static type checking (cycle 1): primitives + function types + any.
local errors = require("omelette.errors")
local M = {}

-- type reps
local ANY = { kind = "any" }
local NUMBER = { kind = "number" }
local STRING = { kind = "string" }
local BOOLEAN = { kind = "boolean" }
local NILT = { kind = "nil" }

-- `T?`, a T or nil. `any?` is any and `nil?` is nil; a function type can't be nullable,
-- so it gives any.
local function nullable(t)
  if t.kind == "any" or t.kind == "nil" or t.kind == "nullable" then return t end
  if t.kind == "fun" then return ANY end
  return { kind = "nullable", base = t }
end

-- A sum type, by the name of its `type` declaration; args lists a generic type's
-- arguments, and is nil for a type without variables.
local function sum_of(name, args) return { kind = "sum", name = name, args = args } end

-- the type names a `type` declaration can't take
local BUILTIN = { number = true, string = true, boolean = true, ["nil"] = true, any = true }

-- sums holds the sum types declared in the file, by name
local function name_type(n, sums)
  if n == "number" then return NUMBER end
  if n == "string" then return STRING end
  if n == "boolean" then return BOOLEAN end
  if n == "nil" then return NILT end
  if sums and sums[n] then return sum_of(n) end
  return ANY  -- "any" and any unknown type name
end

-- `[T]`, a list of T
local function list_of(t) return { kind = "list", elem = t } end

-- The element type of a list type; any for anything else.
local function elem_type(t) return t.kind == "list" and t.elem or ANY end

-- `{ x: T, … }`: fields maps each name to its type; order lists the names as written.
local function record_of(order, fields) return { kind = "record", fields = fields, order = order } end

-- A type variable `'a`, compared by identity: each function signature makes its own.
local function var_of(name) return { kind = "var", name = name } end

-- convert a parse_type AST node (or false/nil for untyped) to a type rep; sums holds the
-- declared sum-type names, and tvars (optional) maps a type variable's name to the
-- variable in force. A type variable it can't resolve is any.
local function to_type(node, sums, tvars)
  if not node then return ANY end
  local k = node.kind
  if k == "type_name" or k == "type_var" or k == "list_type" or k == "record_type" then
    local t
    if k == "type_name" then
      t = name_type(node.name, sums)
      local params = t.kind == "sum" and sums[node.name].params
      if params then
        -- a generic type's arguments; with the wrong number, every one is any
        local args, given = {}, node.args or {}
        for i = 1, #params do
          args[i] = #given == #params and to_type(given[i], sums, tvars) or ANY
        end
        t = sum_of(node.name, args)
      end
    elseif k == "type_var" then t = tvars and tvars(node.name) or ANY
    elseif k == "list_type" then t = list_of(to_type(node.elem, sums, tvars))
    else
      local order, fields = {}, {}
      for i, f in ipairs(node.fields) do order[i] = f.key; fields[f.key] = to_type(f.type, sums, tvars) end
      t = record_of(order, fields)
    end
    return node.nullable and nullable(t) or t
  end
  if k == "fun_type" then
    local params = {}
    for _, p in ipairs(node.params) do params[#params + 1] = to_type(p, sums, tvars) end
    return { kind = "fun", params = params, ret = to_type(node.ret, sums, tvars) }
  end
  return ANY
end

-- Calls f on each type_var node in a parse_type AST node.
local function each_type_var(node, f)
  if not node then return end
  local k = node.kind
  if k == "type_var" then f(node)
  elseif k == "type_name" then for _, a in ipairs(node.args or {}) do each_type_var(a, f) end
  elseif k == "list_type" then each_type_var(node.elem, f)
  elseif k == "record_type" then for _, fl in ipairs(node.fields) do each_type_var(fl.type, f) end
  elseif k == "fun_type" then
    for _, p in ipairs(node.params) do each_type_var(p, f) end
    each_type_var(node.ret, f)
  end
end

-- Whether test holds for each pair of arguments of two sum types of the same name. A sum
-- without an args list (from code that doesn't know them) matches any arguments.
local function each_arg(a, b, test)
  if not a.args or not b.args then return true end
  for i = 1, #a.args do
    if not test(a.args[i], b.args[i]) then return false end
  end
  return true
end

-- Whether two types match exactly, apart from `any`, which matches anything. Used for
-- the parts of a function type.
local function same(a, b)
  if a.kind == "any" or b.kind == "any" then return true end
  if a.kind ~= b.kind then return false end
  if a.kind == "nullable" then return same(a.base, b.base) end
  if a.kind == "sum" then return a.name == b.name and each_arg(a, b, same) end
  if a.kind == "var" then return a == b end
  if a.kind == "list" then return same(a.elem, b.elem) end
  if a.kind == "record" then
    if #a.order ~= #b.order then return false end
    for name, t in pairs(a.fields) do
      if not b.fields[name] or not same(t, b.fields[name]) then return false end
    end
    return true
  end
  if a.kind == "fun" then
    if #a.params ~= #b.params then return false end
    for i = 1, #a.params do
      if not same(a.params[i], b.params[i]) then return false end
    end
    return same(a.ret, b.ret)
  end
  return true
end

-- Whether a value of type `actual` fits where `expected` is expected. A T or nil fits
-- where T? is expected; a T? or nil doesn't fit where a plain T is.
local function fits(actual, expected)
  if actual.kind == "any" or expected.kind == "any" then return true end
  if expected.kind == "nullable" then
    if actual.kind == "nil" then return true end
    if actual.kind == "nullable" then return fits(actual.base, expected.base) end
    return fits(actual, expected.base)
  end
  -- values can't be changed after they're made, so lists and record fields fit by element
  if actual.kind == "list" and expected.kind == "list" then return fits(actual.elem, expected.elem) end
  if actual.kind == "record" and expected.kind == "record" then
    for name, t in pairs(expected.fields) do
      if not actual.fields[name] or not fits(actual.fields[name], t) then return false end
    end
    return true
  end
  if actual.kind == "sum" and expected.kind == "sum" then
    return actual.name == expected.name and each_arg(actual, expected, fits)
  end
  return same(actual, expected)
end

-- Matches a callee's parameter type against an argument's type, setting subst[v] for each
-- unset variable v in owned (a set) from the matching part of actual. An `any` part sets
-- nothing; `'a?` takes T from T? or T, and nothing from nil; a plain `'a` takes T? whole.
local function match_type(pattern, actual, subst, owned)
  if actual.kind == "any" then return end
  local k = pattern.kind
  if k == "var" then
    if owned[pattern] and not subst[pattern] then subst[pattern] = actual end
  elseif k == "nullable" then
    if actual.kind == "nil" then return end
    match_type(pattern.base, actual.kind == "nullable" and actual.base or actual, subst, owned)
  elseif k == "list" and actual.kind == "list" then
    match_type(pattern.elem, actual.elem, subst, owned)
  elseif k == "record" and actual.kind == "record" then
    for name, t in pairs(pattern.fields) do
      if actual.fields[name] then match_type(t, actual.fields[name], subst, owned) end
    end
  elseif k == "sum" and actual.kind == "sum" and pattern.name == actual.name and pattern.args and actual.args then
    for i = 1, #pattern.args do match_type(pattern.args[i], actual.args[i], subst, owned) end
  elseif k == "fun" and actual.kind == "fun" and #pattern.params == #actual.params then
    for i = 1, #pattern.params do match_type(pattern.params[i], actual.params[i], subst, owned) end
    match_type(pattern.ret, actual.ret, subst, owned)
  end
end

-- t with each variable in owned replaced by its subst entry, or any when it is unset.
local function fill(t, subst, owned)
  local k = t.kind
  if k == "var" then
    if not owned[t] then return t end
    return subst[t] or ANY
  end
  if k == "nullable" then return nullable(fill(t.base, subst, owned)) end
  if k == "list" then return list_of(fill(t.elem, subst, owned)) end
  if k == "sum" and t.args then
    local args = {}
    for i, a in ipairs(t.args) do args[i] = fill(a, subst, owned) end
    return sum_of(t.name, args)
  end
  if k == "record" then
    local fields = {}
    for name, ft in pairs(t.fields) do fields[name] = fill(ft, subst, owned) end
    return record_of(t.order, fields)
  end
  if k == "fun" then
    local params = {}
    for i, p in ipairs(t.params) do params[i] = fill(p, subst, owned) end
    return { kind = "fun", params = params, ret = fill(t.ret, subst, owned) }
  end
  return t
end

-- The set of a generic function type's own variables.
local function owned_vars(ft)
  local owned = {}
  for _, v in ipairs(ft.vars or {}) do owned[v] = true end
  return owned
end

-- The type of a value that is either an `a` or a `b`, such as two `if` branches: the same
-- type gives that type, and a T with nil (or with T?) gives T?. Anything else gives any.
local function join(a, b)
  if a.kind == "any" or b.kind == "any" then return ANY end
  -- two values of one generic type: an any argument (such as None's) takes the other's
  if a.kind == "sum" and b.kind == "sum" and a.name == b.name and a.args and b.args then
    local args = {}
    for i = 1, #a.args do
      local x, y = a.args[i], b.args[i]
      args[i] = x.kind == "any" and y or y.kind == "any" and x or join(x, y)
    end
    return sum_of(a.name, args)
  end
  -- two lists: an any element (such as []'s) takes the other's, so order doesn't matter
  if a.kind == "list" and b.kind == "list" then
    local x, y = a.elem, b.elem
    return list_of(x.kind == "any" and y or y.kind == "any" and x or join(x, y))
  end
  if a.kind == "record" and b.kind == "record" and #a.order == #b.order then
    local fields = {}
    for _, name in ipairs(a.order) do
      if not b.fields[name] then return ANY end
      fields[name] = join(a.fields[name], b.fields[name])
    end
    return record_of(a.order, fields)
  end
  if same(a, b) then return a end
  if a.kind == "nil" then return nullable(b) end
  if b.kind == "nil" then return nullable(a) end
  -- two functions of the same parameter count join one position at a time
  if a.kind == "fun" and b.kind == "fun" and #a.params == #b.params then
    local params = {}
    for i = 1, #a.params do params[i] = join(a.params[i], b.params[i]) end
    return { kind = "fun", params = params, ret = join(a.ret, b.ret) }
  end
  if a.kind == "nullable" and same(a.base, b) then return a end
  if b.kind == "nullable" and same(b.base, a) then return b end
  return ANY
end

-- A type as source text: `number`, `number?`, `(number, string) -> boolean`, `[number]`,
-- `{ x: number, y: string }`.
function M.format_type(t)
  if t.kind == "nullable" then return M.format_type(t.base) .. "?" end
  if t.kind == "list" then return "[" .. M.format_type(t.elem) .. "]" end
  if t.kind == "record" then
    if t.module then return t.module end
    local fields = {}
    for i, name in ipairs(t.order) do fields[i] = name .. ": " .. M.format_type(t.fields[name]) end
    return "{ " .. table.concat(fields, ", ") .. " }"
  end
  if t.kind == "sum" then
    if not t.args then return t.name end
    local args = {}
    for i, a in ipairs(t.args) do args[i] = M.format_type(a) end
    return t.name .. "(" .. table.concat(args, ", ") .. ")"
  end
  if t.kind == "var" then return "'" .. t.name end
  if t.kind ~= "fun" then return t.kind end
  local params = {}
  for i, p in ipairs(t.params) do params[i] = M.format_type(p) end
  return "(" .. table.concat(params, ", ") .. ") -> " .. M.format_type(t.ret)
end
local tyname = M.format_type

-- scoped environment
-- Each scope maps a name to its type (vars), to the declaration that binds it (decls), and
-- a type variable's name to the variable in force (tvars).
local function scope(parent) return { vars = {}, decls = {}, tvars = {}, parent = parent } end
local function lookup_in(env, map, name)
  local e = env
  while e do
    if e[map][name] ~= nil then return e[map][name] end
    e = e.parent
  end
  return nil
end
local function lookup(env, name) return lookup_in(env, "vars", name) end
local function lookup_decl(env, name) return lookup_in(env, "decls", name) end
-- The type variables in force in env, as a lookup function for to_type.
local function tvars_in(env) return function(name) return env and lookup_in(env, "tvars", name) end end

-- collects the pattern's `var` nodes
local function collect_pattern_vars(pat, out)
  local k = pat.kind
  if k == "var" then out[#out + 1] = pat
  elseif k == "array_pat" then for _, p in ipairs(pat.elems) do collect_pattern_vars(p, out) end
  elseif k == "record_pat" then for _, f in ipairs(pat.fields) do collect_pattern_vars(f.pat, out) end
  elseif k == "ctor_pat" then
    if pat.positional then for _, p in ipairs(pat.args) do collect_pattern_vars(p, out) end
    else for _, f in ipairs(pat.fields) do collect_pattern_vars(f.pat, out) end end
  end
end

local Checker = {}
Checker.__index = Checker
local function new_checker()
  return setmetatable({ diags = {}, binding_of = {}, type_of = {}, decl_at = {}, sig_memo = {},
    wrong_type = {}, arms_checked = {} }, Checker)
end
function Checker:err(msg, node)
  -- type nodes carry only start_line/start_col
  self.diags[#self.diags + 1] = errors.new(msg, node.line or node.start_line or 1,
    node.col or node.start_col or 1, nil, node.end_line, node.end_col)
end

function Checker:warn(msg, node)
  self:err(msg, node)
  self.diags[#self.diags].severity = "warning"
end

-- The declaration record for a name declared by `at` (a token, or a pattern `var` node),
-- made once per `at` so that every pass that declares the name shares it.
function Checker:decl(name, kind, at, node)
  local d = self.decl_at[at]
  if not d then
    d = { name = name, kind = kind, line = at.start_line or at.line, col = at.start_col or at.col,
          end_line = at.end_line, end_col = at.end_col, node = node, type = ANY }
    self.decl_at[at] = d
    self.binding_of[at] = d   -- a declared name binds to its own declaration
  end
  return d
end

function Checker:declare(env, name, ty, decl)
  env.vars[name] = ty
  if decl then env.decls[name] = decl; decl.type = ty end
end

function Checker:let_decl(node)
  return node.name_tok and self:decl(node.name, node.params and "function" or "variable", node.name_tok, node)
end

-- Declares the pattern's variables, matching the pattern against `ty`, the matched
-- value's type (any by default). A variable binds `ty`; an array pattern's elements match
-- a list's element type; a record pattern's fields match a record type's fields, and a
-- field the type doesn't have is reported at the field's name; a constructor pattern's
-- fields match their declared types, and a pattern on another type is reported at the
-- pattern. Anything else binds any below it.
function Checker:declare_pattern(pat, env, ty)
  ty = ty or ANY
  local k = pat.kind
  if k == "var" then
    self:declare(env, pat.name, ty, self:decl(pat.name, "variable", pat, pat))
  elseif k == "array_pat" then
    for _, p in ipairs(pat.elems) do self:declare_pattern(p, env, elem_type(ty)) end
  elseif k == "record_pat" then
    for _, f in ipairs(pat.fields) do
      local ft = ANY
      if ty.kind == "record" then
        ft = ty.fields[f.key]
        if not ft then self:err(tyname(ty) .. " has no field '" .. f.key .. "'", f.key_tok); ft = ANY end
      end
      self:declare_pattern(f.pat, env, ft)
    end
  elseif k == "ctor_pat" then
    -- an arm that matches holds this constructor, so its fields have their declared types,
    -- on a subject of its sum type or of type any. A generic type's variables are filled
    -- from the subject's arguments, and are any when it has none.
    local owner = self.ctor_owner[pat.tag]
    local typed = owner and (ty.kind == "any" or (ty.kind == "sum" and ty.name == owner.type))
    if owner and not typed and ty.kind ~= "nullable" then
      -- a generic type prints with its declared variables, as in `Rec('a)`
      local want = sum_of(owner.type, self.types[owner.type].params)
      self:err("constructor pattern '" .. pat.tag .. "' expects " .. tyname(want) .. ", got " .. tyname(ty), pat)
      self.wrong_type[pat] = true
    end
    local owned, subst = {}, {}
    if typed then
      for i, v in ipairs(self.types[owner.type].params or {}) do
        owned[v] = true
        subst[v] = ty.args and ty.args[i] or nil
      end
    end
    local function field_type(ft) return ft and fill(ft, subst, owned) or ANY end
    if pat.positional then
      local by_position = typed and owner.positional and #pat.args == owner.arity
      for i, p in ipairs(pat.args) do
        self:declare_pattern(p, env, by_position and field_type(owner.arg_types[i]) or ANY)
      end
    else
      local by_name = typed and owner.field_types or {}
      for _, f in ipairs(pat.fields) do self:declare_pattern(f.pat, env, field_type(by_name[f.key])) end
    end
  else
    local vars = {}; collect_pattern_vars(pat, vars)
    for _, v in ipairs(vars) do self:declare(env, v.name, ANY, self:decl(v.name, "variable", v, v)) end
  end
end

-- A child scope where `name` has type `t`. It has no declaration of its own, so a use of
-- the name still refers to the original one.
local function narrowed(env, name, t)
  local s = scope(env)
  s.vars[name] = t
  return s
end

-- For a condition `x == nil`, `nil == x`, `x ~= nil` or `nil ~= x` where x is a name of
-- a nullable type: the name, its type and whether the test is `==`.
function Checker:nil_test(cond, env)
  if cond.kind ~= "binop" or (cond.op ~= "==" and cond.op ~= "~=") then return nil end
  local id
  if cond.lhs.kind == "ident" and cond.rhs.kind == "nil" then id = cond.lhs
  elseif cond.rhs.kind == "ident" and cond.lhs.kind == "nil" then id = cond.rhs
  else return nil end
  local t = lookup(env, id.name)
  if not t or t.kind ~= "nullable" then return nil end
  return id.name, t, cond.op == "=="
end

-- The scopes where cond is true and where it is false, narrowed by its nil tests. A
-- test on the left of `and` holds on its right and where the `and` is true; on the left
-- of `or`, its opposite holds on the right and where the `or` is false.
function Checker:cond_scopes(cond, env)
  if cond.kind == "unop" and cond.op == "not" then
    local t, f = self:cond_scopes(cond.operand, env)
    return f, t
  end
  if cond.kind == "binop" and cond.op == "and" then
    local lt = self:cond_scopes(cond.lhs, env)
    local t = self:cond_scopes(cond.rhs, lt)
    return t, env
  end
  if cond.kind == "binop" and cond.op == "or" then
    local _, lf = self:cond_scopes(cond.lhs, env)
    local _, f = self:cond_scopes(cond.rhs, lf)
    return env, f
  end
  local name, t, is_eq = self:nil_test(cond, env)
  if not name then return env, env end
  local nonnil, isnil = narrowed(env, name, t.base), narrowed(env, name, NILT)
  if is_eq then return isnil, nonnil end
  return nonnil, isnil
end

-- The scopes for an `if`'s then and else branches.
function Checker:if_scopes(node, env) return self:cond_scopes(node.cond, env) end

-- An unguarded `nil` pattern, after which a match subject can't be nil.
local function is_nil_arm(c)
  return not c.guard and c.pattern.kind == "lit" and c.pattern.lit_kind == "nil"
end

-- binds the user-declared type names in an annotation
function Checker:bind_annotation(t)
  if not t then return end
  if t.kind == "type_name" then
    local entry = self.types[t.name]
    if entry then
      self.binding_of[t] = self.type_decls[t.name]
      local want, got = entry.params and #entry.params or 0, t.args and #t.args or 0
      if want ~= got then
        self:err("'" .. t.name .. "' takes " .. want .. " type argument" .. (want == 1 and "" or "s")
          .. ", got " .. got, t)
      end
    end
    for _, a in ipairs(t.args or {}) do self:bind_annotation(a) end
  elseif t.kind == "fun_type" then
    for _, p in ipairs(t.params) do self:bind_annotation(p) end
    self:bind_annotation(t.ret)
  elseif t.kind == "list_type" then
    self:bind_annotation(t.elem)
  elseif t.kind == "record_type" then
    for _, f in ipairs(t.fields) do self:bind_annotation(f.type) end
  end
end

-- The type variables a function `let`'s signature names, as name -> variable: a name in
-- force in env means that variable, and a new name gets a variable of its own. Also
-- returns the list of its own variables. Kept per node, so every pass shares them.
function Checker:sig_vars(node, env)
  local memo = self.sig_memo[node]
  if memo then return memo.map, memo.own end
  local map, own = {}, {}
  local function add(tv)
    if map[tv.name] then return end
    local outer = env and lookup_in(env, "tvars", tv.name)
    if outer then map[tv.name] = outer
    else
      map[tv.name] = var_of(tv.name)
      own[#own + 1] = map[tv.name]
    end
  end
  for i = 1, #node.params do each_type_var(node.param_types and node.param_types[i], add) end
  each_type_var(node.ret_type, add)
  self.sig_memo[node] = { map = map, own = own }
  return map, own
end

-- to_type for a user annotation, reporting each type variable that isn't in force: those
-- of env's scopes, or those tvars gives when it is passed
function Checker:annot(node, env, tvars)
  tvars = tvars or tvars_in(env)
  each_type_var(node, function(tv)
    if not tvars(tv.name) then
      self:err("type variable '" .. tv.name .. " is not declared by an enclosing function's signature", tv)
    end
  end)
  return to_type(node, self.types, tvars)
end

-- the declared type of a top-level/local binding (for the environment); a generic
-- function's type lists its own variables in vars
function Checker:decl_type(node, env)
  if node.params then
    local map, own = self:sig_vars(node, env)
    local function tvars(name) return map[name] end
    local params = {}
    for i = 1, #node.params do
      params[i] = to_type(node.param_types and node.param_types[i], self.types, tvars)
    end
    local ret = node.ret_type and to_type(node.ret_type, self.types, tvars) or ANY
    return { kind = "fun", params = params, ret = ret, vars = #own > 0 and own or nil }
  end
  return node.value_type and to_type(node.value_type, self.types, tvars_in(env)) or ANY
end

local ARITH = { ["+"]=true, ["-"]=true, ["*"]=true, ["/"]=true, ["%"]=true }
local CMP = { ["=="]=true, ["~="]=true, ["<"]=true, ["<="]=true, [">"]=true, [">="]=true }

-- build the variant registry from all top-level type declarations. Every type name is
-- registered first, so a field type can name a type declared later, or its own type.
function Checker:build_registry(program)
  self.types = {}
  self.ctor_owner = {}
  self.type_decls = {}
  -- the first declaration of a name wins; a built-in name or a repeat is reported and
  -- skipped, constructors and all
  local skip = {}
  for _, node in ipairs(program.stmts) do
    if node.kind == "type_decl" then
      if BUILTIN[node.name] then
        self:err("'" .. node.name .. "' is a built-in type", node.name_tok)
        skip[node] = true
      elseif self.types[node.name] then
        self:err("type '" .. node.name .. "' declared twice", node.name_tok)
        skip[node] = true
      end
    end
    if node.kind == "type_decl" and not skip[node] then
      -- a generic type's own variables, one per name in its header
      local params, by_name
      if node.params then
        params, by_name = {}, {}
        for i, n in ipairs(node.params) do params[i] = var_of(n); by_name[n] = params[i] end
      end
      self.types[node.name] = { ctors = {}, fields = {}, params = params, param_of = by_name }
      self.type_decls[node.name] = self:decl(node.name, "type", node.name_tok, node)
    end
  end
  for _, node in ipairs(program.stmts) do
    if node.kind == "type_decl" and not skip[node] then
      local entry = self.types[node.name]
      local param_of = entry.param_of or {}
      local function tvars(n) return param_of[n] end
      for _, v in ipairs(node.variants) do
        if self.ctor_owner[v.name] then
          local prev = self.ctor_owner[v.name].type
          if prev == node.name then
            self:err("constructor '" .. v.name .. "' declared twice in '" .. node.name .. "'", node)
          else
            self:err("constructor '" .. v.name .. "' declared in both '"
              .. prev .. "' and '" .. node.name .. "'", node)
          end
        end
        entry.ctors[#entry.ctors + 1] = v.name
        if v.positional then
          local arg_types = {}
          for i = 1, v.arity do
            local tn = v.arg_types and v.arg_types[i]
            self:bind_annotation(tn)
            arg_types[i] = self:annot(tn, nil, tvars)
          end
          self.ctor_owner[v.name] = { type = node.name, positional = true, arity = v.arity,
                                      arg_types = arg_types }
        else
          entry.fields[v.name] = v.fields
          local fieldset, field_types = {}, {}
          for i, f in ipairs(v.fields) do
            local tn = v.field_types and v.field_types[i]
            self:bind_annotation(tn)
            fieldset[f] = true
            field_types[f] = self:annot(tn, nil, tvars)
          end
          self.ctor_owner[v.name] = { type = node.name, fields = v.fields, fieldset = fieldset,
                                      field_types = field_types }
        end
        self.ctor_owner[v.name].decl = self:decl(v.name, "enumMember", v.name_tok, node)
      end
    end
  end
end

-- validate constructor patterns anywhere in a pattern tree (declared tag → fields must be a
-- subset of the declared fields). Errors are reported at the pattern they're about.
function Checker:validate_pattern(pat)
  local k = pat.kind
  if k == "ctor_pat" then
    local owner = self.ctor_owner[pat.tag]
    if owner then self.binding_of[pat] = owner.decl end
    -- a constructor of another type was reported as that; its shape isn't checked
    if self.wrong_type[pat] then owner = nil end
    if pat.positional then
      if owner then
        if not owner.positional then
          self:err("constructor '" .. pat.tag .. "' takes named fields, not positional arguments", pat)
        elseif #pat.args ~= owner.arity then
          self:err("constructor '" .. pat.tag .. "' expects " .. owner.arity
            .. " argument" .. (owner.arity == 1 and "" or "s") .. ", got " .. #pat.args, pat)
        end
      end
      for _, p in ipairs(pat.args) do self:validate_pattern(p) end
    else
      if owner then
        if owner.positional then
          self:err("constructor '" .. pat.tag .. "' takes positional arguments, not named fields", pat)
        else
          for _, f in ipairs(pat.fields) do
            if not owner.fieldset[f.key] then
              self:err("unknown field '" .. f.key .. "' in pattern for constructor '" .. pat.tag
                .. "' (fields: " .. table.concat(owner.fields, ", ") .. ")", f.key_tok)
            end
          end
        end
      end
      for _, f in ipairs(pat.fields) do self:validate_pattern(f.pat) end
    end
  elseif k == "array_pat" then
    for _, p in ipairs(pat.elems) do self:validate_pattern(p) end
  elseif k == "record_pat" then
    for _, f in ipairs(pat.fields) do self:validate_pattern(f.pat) end
  end
end

-- match exhaustiveness: only over declared variants; only an unguarded arm covers its
-- constructor; an unguarded top-level var/wildcard arm is a catch-all.
function Checker:check_exhaustive(node)
  local tags, named, seen, guarded, has_catchall = {}, {}, {}, {}, false
  for _, c in ipairs(node.cases) do
    local pk = c.pattern.kind
    if (pk == "var" or pk == "wildcard") and not c.guard then
      has_catchall = true
    elseif pk == "ctor_pat" then
      local tag = c.pattern.tag
      if not named[tag] then named[tag] = true; tags[#tags + 1] = tag end
      if c.guard then guarded[tag] = true else seen[tag] = true end
    end
  end
  if #tags == 0 or has_catchall then return end   -- non-variant match, or covered
  local owner_type
  for _, tag in ipairs(tags) do
    local owner = self.ctor_owner[tag]
    if not owner then return end                  -- undeclared → lenient
    if owner_type == nil then
      owner_type = owner.type
    elseif owner_type ~= owner.type then
      self:err("match mixes constructors of different types ('" .. owner_type
        .. "' and '" .. owner.type .. "')", node)
      return
    end
  end
  local missing = {}
  for _, ctor in ipairs(self.types[owner_type].ctors) do
    if not seen[ctor] then
      missing[#missing + 1] = guarded[ctor] and ctor .. " (only guarded arms)" or ctor
    end
  end
  if #missing > 0 then
    self:err("non-exhaustive match on '" .. owner_type .. "': missing "
      .. table.concat(missing, ", "), node)
  end
end

-- A pattern in source form, as in `S(_)`, `R { a, b: 1 }` or `[a, b]`; a field bound to a
-- variable of its own name prints as the bare name.
local function pattern_text(p)
  local k = p.kind
  if k == "wildcard" then return "_" end
  if k == "var" then return p.name end
  if k == "lit" then
    if p.lit_kind == "string" then return '"' .. p.value:gsub('[\\"]', "\\%0") .. '"' end
    if p.lit_kind == "nil" then return "nil" end
    return tostring(p.value)
  end
  local function fields(fs)
    local out = {}
    for i, f in ipairs(fs) do
      out[i] = (f.pat.kind == "var" and f.pat.name == f.key) and f.key
        or f.key .. ": " .. pattern_text(f.pat)
    end
    return "{ " .. table.concat(out, ", ") .. " }"
  end
  if k == "array_pat" then
    local out = {}
    for i, e in ipairs(p.elems) do out[i] = pattern_text(e) end
    return "[" .. table.concat(out, ", ") .. "]"
  end
  if k == "record_pat" then return fields(p.fields) end
  if p.positional then
    local out = {}
    for i, a in ipairs(p.args) do out[i] = pattern_text(a) end
    return p.tag .. "(" .. table.concat(out, ", ") .. ")"
  end
  if #p.fields == 0 then return p.tag end
  return p.tag .. " " .. fields(p.fields)
end

-- Unreachable arms, by the usefulness check of Maranget's "Warnings for pattern matching":
-- an arm is unreachable when the unguarded arms before it already match every value its
-- pattern matches. A row is a list of patterns; a head is a pattern's constructor.

local WILD = { kind = "wildcard" }
local function is_wild(p) return p.kind == "wildcard" or p.kind == "var" end

-- A pattern up to its variables' names, for comparing opaque patterns.
local function shape_key(p)
  if is_wild(p) then return "_" end
  local k = p.kind
  if k == "lit" then return "lit:" .. p.lit_kind .. ":" .. tostring(p.value) end
  local parts = {}
  if k == "array_pat" then
    for i, e in ipairs(p.elems) do parts[i] = shape_key(e) end
    return "[" .. table.concat(parts, ",") .. "]"
  end
  if k == "record_pat" or not p.positional then
    for i, f in ipairs(p.fields) do parts[i] = f.key .. "=" .. shape_key(f.pat) end
    return (p.tag or "") .. "{" .. table.concat(parts, ",") .. "}"
  end
  for i, a in ipairs(p.args) do parts[i] = shape_key(a) end
  return p.tag .. "(" .. table.concat(parts, ",") .. ")"
end

-- A pattern's head, { tag, args }: a declared constructor with its arguments in declared
-- order (a named field left out is `_`), `true` or `false`, a literal value, or an opaque
-- pattern (a list, tuple or record pattern, or an undeclared constructor) as its shape.
function Checker:head(p)
  local k = p.kind
  if k == "lit" then
    if p.lit_kind == "bool" then return { tag = tostring(p.value), args = {} } end
    return { tag = shape_key(p), args = {} }
  end
  local owner = k == "ctor_pat" and self.ctor_owner[p.tag]
  -- a pattern already reported (wrong type, wrong arity or shape, unknown field) is opaque
  local bad = not owner or self.wrong_type[p]
  if not bad and p.positional then
    bad = #p.args ~= (owner.positional and (owner.arity or 0) or #owner.fields)
  elseif not bad then
    bad = owner.positional and #p.fields > 0
    for _, f in ipairs(p.fields) do
      if not owner.positional and not owner.fieldset[f.key] then bad = true end
    end
  end
  if bad then return { tag = "opaque:" .. shape_key(p), args = {} } end
  local args = {}
  if owner.positional then
    for i = 1, owner.arity or 0 do args[i] = p.positional and p.args[i] or WILD end
  else
    local by_key = {}
    for _, f in ipairs(p.fields or {}) do by_key[f.key] = f.pat end
    for i, name in ipairs(owner.fields) do
      args[i] = (p.positional and p.args[i]) or by_key[name] or WILD
    end
  end
  return { tag = p.tag, args = args }
end

local NIL_TAG = shape_key({ kind = "lit", lit_kind = "nil" })

-- The declared types of a head's arguments, in order: one per argument of a declared
-- constructor (any where a field has no type), none for any other head.
function Checker:arg_types(tag)
  local owner = self.ctor_owner[tag]
  if not owner then return {} end
  local out = {}
  if owner.positional then
    for i = 1, owner.arity or 0 do out[i] = owner.arg_types[i] or ANY end
  else
    for i, name in ipairs(owner.fields) do out[i] = owner.field_types[name] or ANY end
  end
  return out
end

-- The rows that match a value with head `tag`, with that head's arguments in front.
function Checker:specialize(rows, tag, arity)
  local out = {}
  for _, row in ipairs(rows) do
    local first, rest = row[1], {}
    for i = 2, #row do rest[#rest + 1] = row[i] end
    local front
    if is_wild(first) then
      front = {}
      for i = 1, arity do front[i] = WILD end
    else
      local h = self:head(first)
      if h.tag == tag then front = h.args end
    end
    if front then
      local r = {}
      for _, x in ipairs(front) do r[#r + 1] = x end
      for _, x in ipairs(rest) do r[#r + 1] = x end
      out[#out + 1] = r
    end
  end
  return out
end

-- The tags of the complete set for a column of type `ty`, when the first column's heads
-- cover all of it; else nil. Only a value known to be a declared sum type or a boolean
-- has one: that type's constructors, or `true` and `false`, with `nil` when it's nullable.
function Checker:complete_set(rows, ty)
  local base = ty.kind == "nullable" and ty.base or ty
  local tags
  if base.kind == "boolean" then
    tags = { "true", "false" }
  elseif base.kind == "sum" and self.types[base.name] then
    tags = {}
    for i, ctor in ipairs(self.types[base.name].ctors) do tags[i] = ctor end
  else
    return nil
  end
  if ty.kind == "nullable" then tags[#tags + 1] = NIL_TAG end
  local seen = {}
  for _, row in ipairs(rows) do
    if not is_wild(row[1]) then seen[self:head(row[1]).tag] = true end
  end
  for _, tag in ipairs(tags) do
    if not seen[tag] then return nil end
  end
  return tags
end

-- Whether a value matching row q could fail to match every row in `rows`. tys holds the
-- type of each column of q.
function Checker:useful(rows, q, tys)
  if #q == 0 then return #rows == 0 end
  local rest, rest_tys = {}, {}
  for i = 2, #q do rest[#rest + 1] = q[i]; rest_tys[#rest_tys + 1] = tys[i] or ANY end
  local function with_front(front, front_tys)
    local r, rt = {}, {}
    for i, x in ipairs(front) do r[#r + 1] = x; rt[#rt + 1] = front_tys[i] or ANY end
    for i, x in ipairs(rest) do r[#r + 1] = x; rt[#rt + 1] = rest_tys[i] end
    return r, rt
  end
  if not is_wild(q[1]) then
    local h = self:head(q[1])
    return self:useful(self:specialize(rows, h.tag, #h.args), with_front(h.args, self:arg_types(h.tag)))
  end
  local tags = self:complete_set(rows, tys[1] or ANY)
  if tags then
    for _, tag in ipairs(tags) do
      local arg_tys = self:arg_types(tag)
      local front = {}
      for i = 1, #arg_tys do front[i] = WILD end
      if self:useful(self:specialize(rows, tag, #arg_tys), with_front(front, arg_tys)) then return true end
    end
    return false
  end
  local default = {}
  for _, row in ipairs(rows) do
    if is_wild(row[1]) then
      local r = {}
      for i = 2, #row do r[#r + 1] = row[i] end
      default[#default + 1] = r
    end
  end
  return self:useful(default, rest, rest_tys)
end

-- Warns about each arm the unguarded arms above it already cover. A match can be checked
-- twice (from synth and from check_against); it's warned about once.
function Checker:check_arms(node)
  if self.arms_checked[node] then return end
  self.arms_checked[node] = true
  local rows, subject_t = {}, self.type_of[node.subject] or ANY
  for _, c in ipairs(node.cases) do
    if not self:useful(rows, { c.pattern }, { subject_t }) then
      self:warn("unreachable arm: earlier arms already match " .. pattern_text(c.pattern), c.pattern)
    end
    if not c.guard then rows[#rows + 1] = { c.pattern } end
  end
end

function Checker:synth(node, env)
  local t = self:synth_node(node, env)
  self.type_of[node] = t
  return t
end

function Checker:synth_node(node, env)
  local k = node.kind
  if k == "number" then return NUMBER end
  if k == "string" then return STRING end
  if k == "bool" then return BOOLEAN end
  if k == "nil" then return NILT end
  if k == "ident" then
    local d = lookup_decl(env, node.name)
    if d then self.binding_of[node] = d end
    local t = lookup(env, node.name) or ANY
    -- a generic function used as a value: its variables become any
    if t.vars then return fill(t, {}, owned_vars(t)) end
    return t
  end
  if k == "lua_raw" or k == "hole" then return ANY end
  if k == "field" or k == "index" then
    local ot = self:synth(node.obj, env)
    local kt = k == "index" and self:synth(node.key, env)
    local what = k == "field" and "field access" or "index"
    if ot.kind == "nullable" and (ot.base.kind == "list" or ot.base.kind == "record") then
      self:err(what .. " expects " .. tyname(ot.base) .. ", got " .. tyname(ot), node)
      return ANY
    end
    if k == "field" and ot.kind == "record" then
      local ft = ot.fields[node.name]
      -- a generic function read without a call: its variables become any
      if ft and ft.vars and self.callee ~= node then return fill(ft, {}, owned_vars(ft)) end
      if ft then return ft end
      self:err(tyname(ot) .. " has no field '" .. node.name .. "'", node)
    elseif k == "field" and (ot.kind == "list" or ot.kind == "nil") then
      self:err(tyname(ot) .. " has no field '" .. node.name .. "'", node)
    elseif k == "index" and ot.kind == "list" then
      if not fits(kt, NUMBER) then self:err("index expects number, got " .. tyname(kt), node.key) end
      return ot.elem
    end
    return ANY
  end
  if k == "binop" then
    local op = node.op
    -- the right side of `and` runs where the left is true, of `or` where it is false
    local renv = env
    if op == "and" then renv = self:cond_scopes(node.lhs, env)
    elseif op == "or" then renv = select(2, self:cond_scopes(node.lhs, env)) end
    local lt, rt = self:synth(node.lhs, env), self:synth(node.rhs, renv)
    if ARITH[op] then
      if not fits(lt, NUMBER) then self:err("arithmetic '" .. op .. "' expects number, got " .. tyname(lt), node.lhs) end
      if not fits(rt, NUMBER) then self:err("arithmetic '" .. op .. "' expects number, got " .. tyname(rt), node.rhs) end
      return NUMBER
    elseif op == ".." then
      if not fits(lt, STRING) then self:err("'..' expects string, got " .. tyname(lt), node.lhs) end
      if not fits(rt, STRING) then self:err("'..' expects string, got " .. tyname(rt), node.rhs) end
      return STRING
    elseif CMP[op] then
      return BOOLEAN
    elseif op == "or" and lt.kind == "nullable" then
      -- `x or d` with x a T?: d fills in for nil
      if rt.kind == "nil" or (rt.kind == "nullable" and same(rt.base, lt.base)) then return lt end
      if fits(rt, lt.base) then return lt.base end
    end
    return ANY  -- and / or
  end
  if k == "unop" then
    local t = self:synth(node.operand, env)
    if node.op == "-" then
      if not fits(t, NUMBER) then self:err("unary '-' expects number, got " .. tyname(t), node.operand) end
      return NUMBER
    elseif node.op == "not" then return BOOLEAN end
    return NUMBER  -- '#'
  end
  if k == "call" then return self:synth_call(node.fn, node.args, node, env) end
  if k == "pipe" then
    local rhs = node.rhs
    if rhs.kind == "call" then
      local args = { node.lhs }
      for _, a in ipairs(rhs.args) do args[#args + 1] = a end
      return self:synth_call(rhs.fn, args, node, env)
    end
    if rhs.kind == "construct" and (rhs.positional or rhs.bare) then
      -- piping into a constructor builds it, with lhs as the first field
      local built = {}
      for key, v in pairs(rhs) do built[key] = v end
      built.positional, built.bare, built.args = true, nil, { node.lhs }
      for _, a in ipairs(rhs.args or {}) do built.args[#built.args + 1] = a end
      local t = self:construct(built, env)
      self.binding_of[rhs] = self.binding_of[built]
      return t
    end
    return self:synth_call(rhs, { node.lhs }, node, env)
  end
  if k == "lambda" then
    local s, params = self:lambda_scope(node, env)
    return { kind = "fun", params = params, ret = self:synth(node.body, s) }
  end
  if k == "if" then
    self:synth(node.cond, env)
    local then_env, else_env = self:if_scopes(node, env)
    return join(self:synth(node.then_branch, then_env), self:synth(node.else_branch, else_env))
  end
  if k == "match" then
    local ty
    self:each_arm(node, env, function(c, s)
      local bt = self:synth(c.body, s)
      ty = ty and join(ty, bt) or bt
    end)
    self:check_exhaustive(node)
    self:check_arms(node)
    return ty or ANY
  end
  if k == "block" then
    local s = scope(env)
    for _, st in ipairs(node.stmts) do self:check_binding(st, s) end
    return self:synth(node.result, s)
  end
  if k == "array" then
    local et
    for _, it in ipairs(node.items) do
      local t = self:synth(it, env)
      et = et and join(et, t) or t
    end
    return list_of(et or ANY)
  end
  if k == "table" then
    -- `{}` is used as an empty dict as well as an empty record
    if #node.fields == 0 then return ANY end
    local order, fields = {}, {}
    for _, f in ipairs(node.fields) do
      if not fields[f.key] then order[#order + 1] = f.key end
      fields[f.key] = self:synth(f.value, env)
    end
    return record_of(order, fields)
  end
  if k == "record_update" then
    local bt = self:not_nil_collection(self:synth(node.base, env), "record update", node.base)
    local order, fields = {}, {}
    if bt.kind == "record" then
      for i, name in ipairs(bt.order) do order[i] = name; fields[name] = bt.fields[name] end
    end
    for _, f in ipairs(node.fields) do
      local t = self:synth(f.value, env)
      if not fields[f.key] then order[#order + 1] = f.key end
      fields[f.key] = t
    end
    return bt.kind == "record" and record_of(order, fields) or ANY
  end
  if k == "construct" then return self:construct(node, env) end
  if k == "comprehension" or k == "dict_comprehension" then
    -- a generator over a list binds its element type; key/value generators and dict
    -- comprehensions stay `any`
    local s = scope(env)
    for _, q in ipairs(node.quals) do
      if q.kind == "generator" then
        local st = self:not_nil_collection(self:synth(q.source, s), "generator", q.source)
        local vt = q.value_name and ANY or elem_type(st)
        self:declare(s, q.name, vt, self:decl(q.name, "variable", q.name_tok, q))
        if q.value_name then
          self:declare(s, q.value_name, ANY, self:decl(q.value_name, "variable", q.value_name_tok, q))
        end
      else
        self:synth(q.cond, s)
      end
    end
    if k == "comprehension" then return list_of(self:synth(node.yield, s)) end
    self:synth(node.key, s); self:synth(node.value, s)
    return ANY
  end
  if k == "range" then
    for _, e in ipairs({ node.from, node.to }) do
      local t = self:synth(e, env)
      if not fits(t, NUMBER) then self:err("range expects number, got " .. tyname(t), e) end
    end
    return list_of(NUMBER)
  end
  return ANY
end

-- The scope a lambda's body runs in, and its parameter types: param_types[i], or `any`
-- when param_types is nil.
function Checker:lambda_scope(node, env, param_types)
  local s = scope(env)
  local params = {}
  for i, p in ipairs(node.params) do
    local tok = node.param_toks and node.param_toks[i]
    local t = param_types and param_types[i] or ANY
    self:declare(s, p, t, tok and self:decl(p, "parameter", tok, node))
    params[#params + 1] = t
  end
  return s, params
end

-- The scope a match arm's body runs in, after the arm's pattern and guard are checked.
-- The pattern's types are checked first, so a constructor of another type is reported
-- once, as that, and not again for its shape.
function Checker:enter_case(c, env, subject_t)
  local s = scope(env)
  self:declare_pattern(c.pattern, s, subject_t)
  self:validate_pattern(c.pattern)
  if c.guard then self:synth(c.guard, s) end
  return s
end

-- Synthesizes a match's subject, then calls body(c, s) for each arm with the scope its
-- body runs in. After an unguarded `nil` arm the subject's type loses its nil, and a
-- subject that is a name is narrowed in the arms that follow.
function Checker:each_arm(node, env, body)
  local subject_t = self:synth(node.subject, env)
  local t = subject_t
  for _, c in ipairs(node.cases) do
    local arm_env = env
    if t ~= subject_t and node.subject.kind == "ident" then arm_env = narrowed(env, node.subject.name, t) end
    body(c, self:enter_case(c, arm_env, t))
    if t.kind == "nullable" and is_nil_arm(c) then t = t.base end
  end
end

-- Checks node against a declared type, want.type, going into `if` branches, `match` arms
-- and a block's final expression. want.arg is the argument number when the type is a
-- parameter's. branch names the innermost `if` or `match` branch on the way down (nil
-- above the first one); an expression in a branch that doesn't fit is reported there.
-- A lambda in a branch, with as many parameters as the declared function type, has its
-- body checked against the declared return type; want.whole is then that function type,
-- and a body that doesn't fit is reported as what the branch returns.
-- Returns want.type for an `if` or `match`, so the caller's own check passes, and the
-- expression's own type otherwise.
-- Checks each part of a list or record literal (its `items`, or its `fields` as
-- { key, value }) against the type that part, by `part_type(i, key)`, should have, and
-- labels a wrong part `element 2` or `field 'x'`, followed by the argument it's in, as in
-- `element 2 of argument 1 is string, expected number`. Returns the part types, by
-- index or key, and whether every checked part fit.
function Checker:check_parts(parts, env, want, part_type, label)
  -- the argument, or the part of one, the literal is; nil when it's a whole value
  local within = want.within or (want.arg and not want.whole and ("argument " .. want.arg)) or nil
  local expect = want.expect or (want.arg and "expected ") or nil
  local types, ok = {}, true
  for i, p in ipairs(parts) do
    -- a record field is { key, value }; a list item is the node itself
    local key = p.key
    local value = key and p.value or p
    local pt = part_type(i, key)
    local name = label(i, key) .. (within and (" of " .. within) or "")
    if pt then
      types[key or i] = self:check_against(value, env,
        { type = pt, within = within and name or nil, expect = expect }, name)
      ok = ok and fits(types[key or i], pt)
    else
      types[key or i] = self:synth(value, env)
    end
  end
  return types, ok
end

function Checker:check_against(node, env, want, branch)
  local k, t = node.kind, nil
  -- inside a lambda's body the type is the lambda's return type, not the argument's
  local inner = { type = want.type, arg = not want.whole and want.arg or nil, expect = want.expect }
  -- a list or record literal checked against T? is checked against T
  local lit_want = want.type.kind == "nullable" and want.type.base or want.type
  if k == "if" then
    self:synth(node.cond, env)
    local then_env, else_env = self:if_scopes(node, env)
    self:check_against(node.then_branch, then_env, inner, "then branch")
    self:check_against(node.else_branch, else_env, inner, "else branch")
    t = want.type
  elseif k == "match" then
    self:each_arm(node, env, function(c, s) self:check_against(c.body, s, inner, "match arm") end)
    self:check_exhaustive(node)
    self:check_arms(node)
    t = want.type
  elseif k == "block" then
    local s = scope(env)
    for _, st in ipairs(node.stmts) do self:check_binding(st, s) end
    t = self:check_against(node.result, s, want, branch)
  elseif k == "array" and lit_want.kind == "list" then
    -- each element is checked against the element type, so a wrong one is reported where
    -- it is. With every element fitting, the literal has its own type, which a generic
    -- call works its variables out from; after an error it has the expected type, so the
    -- whole literal isn't reported again.
    local types, ok = self:check_parts(node.items, env, want,
      function() return lit_want.elem end, function(i) return "element " .. i end)
    local et
    for _, it_t in ipairs(types) do et = et and join(et, it_t) or it_t end
    t = ok and list_of(et or ANY) or want.type
  elseif k == "table" and #node.fields > 0 and lit_want.kind == "record" then
    -- the same for a record literal's fields that the record type names; a missing field
    -- is left to the caller's check of the whole record
    local types, ok = self:check_parts(node.fields, env, want,
      function(_, key) return lit_want.fields[key] end, function(_, key) return "field '" .. key .. "'" end)
    local order, seen = {}, {}
    for _, f in ipairs(node.fields) do
      if not seen[f.key] then seen[f.key] = true; order[#order + 1] = f.key end
    end
    t = ok and record_of(order, types) or want.type
  elseif k == "lambda" and want.type.kind == "fun" and #node.params == #want.type.params then
    -- the lambda's parameters take the expected function type's parameter types, and its
    -- body is checked against the return type (outside a branch, only the parts of a
    -- literal it returns report errors; the caller checks the whole function)
    local s, params = self:lambda_scope(node, env, want.type.params)
    local rt = self:check_against(node.body, s, { type = want.type.ret, whole = want.type, arg = want.arg,
      expect = want.expect or (want.arg and "expected ") or nil }, branch)
    t = { kind = "fun", params = params, ret = rt }
  else
    if k == "construct" then
      t = self:construct(node, env, want.type)
      self.type_of[node] = t
    else
      t = self:synth(node, env)
    end
    if branch and not fits(t, want.type) then
      local expected = want.arg and ("argument " .. want.arg .. " expects ") or want.expect or "declared "
      local verb = want.whole and " returns " or " is "
      self:err(branch .. verb .. tyname(t) .. ", " .. expected .. tyname(want.whole or want.type), node)
    end
    return t
  end
  self.type_of[node] = t
  return t
end

-- Checks a constructor's field value against the field's type, the way a call argument
-- is checked. what names the field (`field 'radius'` or `argument 1`).
-- Returns the value's type and whether it fits.
function Checker:check_field(value, ft, what, tag, env)
  local t = self:check_against(value, env, { type = ft })
  if not fits(t, ft) then
    self:err(what .. " of '" .. tag .. "' expects " .. tyname(ft) .. ", got " .. tyname(t), value)
    return t, false
  end
  return t, true
end

-- The type of a constructor's value. For a generic type, the variables are worked out as
-- a call's are: from want (an expected type) first, then from each field value in order.
function Checker:construct(node, env, want)
  local owner = self.ctor_owner and self.ctor_owner[node.tag]
  if owner then self.binding_of[node] = owner.decl end
  local params = owner and self.types[owner.type].params
  local owned, subst = {}, {}
  for _, v in ipairs(params or {}) do owned[v] = true end
  -- written bare, a positional constructor with fields is a function; its variables
  -- become any, as a generic function's do when used as a value
  if node.bare and owner and owner.positional and owner.arity > 0 then
    local t = fill({ kind = "fun", params = owner.arg_types, ret = sum_of(owner.type, params) },
      {}, owned)
    self.type_of[node] = t
    return t
  end
  if params and want and want.kind == "sum" and want.name == owner.type and want.args then
    for i, v in ipairs(params) do
      if want.args[i].kind ~= "any" then subst[v] = want.args[i] end
    end
  end
  local function field(value, ft, what)
    local t, ok = self:check_field(value, fill(ft, subst, owned), what, node.tag, env)
    if ok then match_type(ft, t, subst, owned) end
  end
  local holes = {}
  if node.positional then
    local typed = owner and owner.positional and #node.args == owner.arity
    for i, a in ipairs(node.args) do
      if a.kind == "hole" then holes[#holes + 1] = i
      elseif typed then field(a, owner.arg_types[i], "argument " .. i)
      else self:synth(a, env) end
    end
    if owner then
      if not owner.positional and #owner.fields == 0 then
        self:err("constructor '" .. node.tag .. "' takes no arguments", node)
      elseif not owner.positional then
        self:err("constructor '" .. node.tag .. "' takes named fields, not positional arguments", node)
      elseif #node.args ~= owner.arity then
        self:err("constructor '" .. node.tag .. "' expects " .. owner.arity
          .. " argument" .. (owner.arity == 1 and "" or "s") .. ", got " .. #node.args, node)
      end
    end
  else
    for _, f in ipairs(node.fields) do
      local ft = owner and owner.field_types and owner.field_types[f.key]
      if ft then field(f.value, ft, "field '" .. f.key .. "'") else self:synth(f.value, env) end
    end
    if owner then
      if owner.positional then
        self:err("constructor '" .. node.tag .. "' takes positional arguments, not named fields", node)
      else
        local provided = {}
        for _, f in ipairs(node.fields) do
          provided[f.key] = true
          if not owner.fieldset[f.key] then
            self:err("unknown field '" .. f.key .. "' for constructor '" .. node.tag
              .. "' (fields: " .. table.concat(owner.fields, ", ") .. ")", node)
          end
        end
        for _, fname in ipairs(owner.fields) do
          if not provided[fname] then
            self:err("missing field '" .. fname .. "' for constructor '" .. node.tag .. "'", node)
          end
        end
      end
    end
  end
  if not owner then return ANY end
  local args
  if params then
    args = {}
    for i, v in ipairs(params) do args[i] = subst[v] or ANY end
  end
  local t = sum_of(owner.type, args)
  -- with holes, a function of the holes' fields
  if #holes > 0 and owner.positional and #node.args == owner.arity then
    local hp = {}
    for i, at in ipairs(holes) do hp[i] = fill(owner.arg_types[at], subst, owned) end
    return { kind = "fun", params = hp, ret = t }
  end
  return t
end

-- The type of a call's callee: for a name, its type as declared, a generic function's
-- variables included; anything else is synthesized.
function Checker:callee_type(fnnode, env)
  if fnnode.kind ~= "ident" then
    -- a called field keeps a generic function's variables for the call to work out
    local outer = self.callee
    self.callee = fnnode
    local t = self:synth(fnnode, env)
    self.callee = outer
    return t
  end
  local d = lookup_decl(env, fnnode.name)
  if d then self.binding_of[fnnode] = d end
  local t = lookup(env, fnnode.name) or ANY
  self.type_of[fnnode] = t
  return t
end

-- A call to a generic function works out its variables argument by argument: each
-- argument is checked against its parameter type with the variables set so far filled
-- in (unset ones as any), then matched against it to set more.
function Checker:synth_call(fnnode, args, callnode, env)
  if fnnode.kind == "ident" and fnnode.name == "require" and not lookup(env, "require")
      and #args == 1 and args[1].kind == "string" then
    local mt = M.std_type(args[1].value)
    if mt then return mt end
  end
  local ft = self:callee_type(fnnode, env)
  local owned, subst = owned_vars(ft), {}
  local holes = {}
  -- a call that is argument-checked checks each argument against its parameter; a hole
  -- counts as an argument and leaves its parameter open
  local checked = ft.kind == "fun" and #args == #ft.params
  local argtypes = {}
  for i, a in ipairs(args) do
    if a.kind == "hole" then argtypes[i] = ANY; holes[#holes + 1] = i
    elseif checked then
      local want = fill(ft.params[i], subst, owned)
      argtypes[i] = self:check_against(a, env, { type = want, arg = i })
      if fits(argtypes[i], want) then match_type(ft.params[i], argtypes[i], subst, owned)
      else
        -- the message fills only the variables an argument has set, and names the rest
        local set = {}
        for v in pairs(subst) do set[v] = true end
        self:err("argument " .. i .. " expects " .. tyname(fill(ft.params[i], subst, set))
          .. ", got " .. tyname(argtypes[i]), a)
      end
    else argtypes[i] = self:synth(a, env) end
  end
  if ft.kind ~= "fun" then return ANY end
  if not checked then
    -- a pipe puts its value first and doesn't fill a hole, so say where it went
    local note = callnode.kind == "pipe" and #holes > 0 and " (the piped value is argument 1)" or ""
    self:err("call expects " .. #ft.params .. " argument(s), got " .. #argtypes .. note, callnode)
  end
  -- with holes, a function of the holes' parameters
  if #holes > 0 and checked then
    local hp = {}
    for i, at in ipairs(holes) do hp[i] = fill(ft.params[at], subst, owned) end
    return { kind = "fun", params = hp, ret = fill(ft.ret, subst, owned) }
  end
  return fill(ft.ret, subst, owned)
end

-- t, or any after an error when t is a nullable list or record, which `what` (such as
-- `generator`) can't use until it is checked for nil
function Checker:not_nil_collection(t, what, at)
  if t.kind == "nullable" and (t.base.kind == "list" or t.base.kind == "record") then
    self:err(what .. " expects " .. tyname(t.base) .. ", got " .. tyname(t), at)
    return ANY
  end
  return t
end

-- check a `let` binding and add it to the scope
function Checker:check_binding(node, env)
  if node.pattern then
    -- destructuring let: the pattern's names take their types from the value's
    local vt = self:not_nil_collection(self:synth(node.value, env), "pattern", node.value)
    self:declare_pattern(node.pattern, env, vt)
    return
  end
  if node.param_types then for _, t in pairs(node.param_types) do self:bind_annotation(t) end end
  self:bind_annotation(node.ret_type)
  self:bind_annotation(node.value_type)
  if node.params then
    local ft = self:decl_type(node, env)
    self:declare(env, node.name, ft, self:let_decl(node))   -- declare first (recursion)
    local s = scope(env)
    s.tvars = self:sig_vars(node, env)
    for i = 1, #node.params do
      local tok = node.param_toks and node.param_toks[i]
      self:declare(s, node.params[i], ft.params[i], tok and self:decl(node.params[i], "parameter", tok, node))
    end
    local mark = #self.diags
    local rt = node.ret_type and ft.ret
    local bodyt = rt and self:check_against(node.value, s, { type = rt }) or self:synth(node.value, s)
    if rt then
      if not fits(bodyt, rt) then
        -- insert ahead of any diagnostics the body synth itself produced (e.g. an
        -- operand-type error inside the returned expression), so the return-type
        -- mismatch -- the more directly relevant diagnostic for this binding --
        -- is reported first.
        local msg = "function '" .. node.name .. "' returns " .. tyname(bodyt) .. ", declared " .. tyname(rt)
        table.insert(self.diags, mark + 1, errors.new(msg, node.line or 1, node.col or 1, nil, node.end_line, node.end_col))
      end
    end
  else
    local dt = node.value_type and self:annot(node.value_type, env)
    local vt = dt and self:check_against(node.value, env, { type = dt }) or self:synth(node.value, env)
    if dt then
      if not fits(vt, dt) then
        self:err("'" .. node.name .. "' is declared " .. tyname(dt) .. " but assigned " .. tyname(vt), node)
      end
      self:declare(env, node.name, dt, self:let_decl(node))
    else
      self:declare(env, node.name, vt, self:let_decl(node))
    end
  end
end

local function run(program)
  local c = new_checker()
  c:build_registry(program)
  local genv = scope(nil)
  -- pass 1: declare all top-level binding types (so calls resolve regardless of order)
  for _, node in ipairs(program.stmts) do
    if node.kind == "let" then
      if node.pattern then
        -- destructuring let: declare each bound name as `any`; pass 2 gives them types
        c:declare_pattern(node.pattern, genv)
      else
        c:declare(genv, node.name, c:decl_type(node, genv), c:let_decl(node))
      end
    end
  end
  -- pass 2: check bodies (check_binding re-declares, which is fine/idempotent)
  for _, node in ipairs(program.stmts) do
    if node.kind == "let" then c:check_binding(node, genv)
    elseif node.kind ~= "type_decl" then c:synth(node, genv) end
  end
  return c, genv
end

function M.check(program)
  local c = run(program)
  return c.diags, c.binding_of, c.type_of
end

-- A module's type: a record of its `pub let`s' types, printed as the module's name.
-- nil when the source doesn't parse.
function M.module_type(source, modname)
  local program = require("omelette.parser").parse(source)
  if not program then return nil end
  local _, genv = run(program)
  local order, fields = {}, {}
  for _, node in ipairs(program.stmts) do
    if node.kind == "let" and node.is_pub and node.name then
      order[#order + 1] = node.name
      fields[node.name] = lookup(genv, node.name) or ANY
    end
  end
  local t = record_of(order, fields)
  t.module = modname
  return t
end

local STD = { ["std.list"] = "list", ["std.string"] = "string", ["std.table"] = "table" }

-- The repo or install root holding omelette/typecheck.lua, where std/*.egg sits beside
-- omelette/; nil inside the single-file binary.
local ROOT = (debug.getinfo(1, "S").source or ""):match("^@(.-)omelette[/\\]typecheck%.lua$")

-- Read on each call, so a long-running `omelette lsp` sees edits to std/*.egg.
local function read_std(leaf)
  if not ROOT then return nil end
  local path = ROOT .. "std/" .. leaf .. ".egg"
  local ok, text = pcall(function()
    local fh = io.open(path, "r")
    if not fh then return nil end
    local s = fh:read("*a"); fh:close()
    return s
  end)
  return ok and text or nil
end

-- A stdlib module's source: from the binary's embedded table, else from std/<leaf>.egg.
local function std_source(modname)
  local srcs = package.loaded["omelette.stdsrc"]
  if srcs == nil and package.preload["omelette.stdsrc"] then srcs = require("omelette.stdsrc") end
  if type(srcs) == "table" and srcs[modname] then return srcs[modname] end
  return read_std(STD[modname])
end

local std_cache = {}   -- modname -> { src = text, type = module type, or false when it failed }
local loading = false
-- The type of `require(modname)` for a stdlib module; nil for any other name, or when
-- the module's types can't be loaded.
function M.std_type(modname)
  if not STD[modname] or loading then return nil end
  local src = std_source(modname)
  if not src then return nil end
  local entry = std_cache[modname]
  if not entry or entry.src ~= src then
    loading = true
    local ok, t = pcall(M.module_type, src, modname)
    loading = false
    entry = { src = src, type = ok and t or false }
    std_cache[modname] = entry
  end
  return entry.type or nil
end

return M
