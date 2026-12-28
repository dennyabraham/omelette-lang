local M = {}

local function nth_line(source, n)
  local i, cur = 1, 1
  for line in (source .. "\n"):gmatch("(.-)\n") do
    if cur == n then return line end
    cur = cur + 1
    i = i + 1
  end
  return nil
end

-- Without an end position, a diagnostic covers one column.
function M.new(message, line, col, source, end_line, end_col)
  local snippet = source and nth_line(source, line) or nil
  return { message = message, line = line, col = col, snippet = snippet,
           end_line = end_line or line, end_col = end_col or col + 1 }
end

function M.render(d)
  local out = string.format("%s: %s (line %d, col %d)", d.severity == "warning" and "warning" or "error",
    d.message, d.line, d.col)
  if d.snippet then
    out = out .. "\n  " .. d.snippet .. "\n  " .. string.rep(" ", (d.col or 1) - 1) .. "^"
  end
  return out
end

return M
