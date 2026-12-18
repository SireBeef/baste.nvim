local M = {}

local function enclosing_function(buf, row)
  local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ""
  local col = #(line:match("^%s*") or "")
  local ok, node = pcall(vim.treesitter.get_node, { bufnr = buf, pos = { row, col } })
  while ok and node do
    local t = node:type()
    if t:find("function") or t:find("method") then
      local first, _, last = node:range()
      return first + 1, last + 1
    end
    node = node:parent()
  end
end

local function paragraph(buf, row)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local function blank(i)
    return (lines[i] or ""):match("^%s*$") ~= nil
  end
  local at = row + 1
  if blank(at) then
    return at, at
  end
  local first, last = at, at
  while first > 1 and not blank(first - 1) do
    first = first - 1
  end
  while last < #lines and not blank(last + 1) do
    last = last + 1
  end
  return first, last
end

function M.around_cursor(buf, row)
  local first, last = enclosing_function(buf, row)
  if first then
    return first, last
  end
  return paragraph(buf, row)
end

function M.selection()
  local mode = vim.fn.mode()
  if mode == "v" or mode == "V" or mode == "\22" then
    local a, b = vim.fn.line("v"), vim.fn.line(".")
    return math.min(a, b), math.max(a, b)
  end
end

return M
