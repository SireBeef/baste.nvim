local core = require("baste.core")

local M = {}

M.ns = vim.api.nvim_create_namespace("baste_pane")
M.ns_indicator = vim.api.nvim_create_namespace("baste_pane_indicator")

local wins = {}
local bufs, paths = {}, {}

function M.new_buf(name, filetype)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].modifiable = false
  vim.bo[buf].filetype = filetype or ""
  pcall(vim.api.nvim_buf_set_name, buf, "baste://" .. name)
  return buf
end

---@param path string the file the buffer shows the target of
---@return integer
function M.buf_for(path, filetype)
  local buf = bufs[path]
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    buf = M.new_buf(path, filetype)
    bufs[path], paths[buf] = buf, path
  end
  return buf
end

---@param path string
function M.drop_buf(path)
  local buf = bufs[path]
  bufs[path] = nil
  if buf then
    paths[buf] = nil
    if vim.api.nvim_buf_is_valid(buf) then
      vim.api.nvim_buf_delete(buf, { force = true })
    end
  end
end

---@return string? the file whose target the pane shows now
function M.shown_path()
  local win = M.win()
  return win and paths[vim.api.nvim_win_get_buf(win)]
end

local function row_hl(row)
  if row.state == "done" then
    return "BasteDone", "BasteDone"
  elseif row.state == "diverged" then
    if row.kind == "same" then
      return nil
    end
    return "BasteDiverged", "BasteDivergedWord"
  elseif row.kind == "added" then
    return "BasteAdded"
  elseif row.kind == "changed" then
    return "BasteChanged", "BasteChangedWord"
  end
end

function M.paint(buf, r)
  local current = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  vim.bo[buf].modifiable = true
  if not vim.deep_equal(current, r.lines) then
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, r.lines)
  end
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = false
  vim.api.nvim_buf_clear_namespace(buf, M.ns, 0, -1)
  for i, row in ipairs(r.rows) do
    local text = r.lines[i]
    local line_hl, word_hl = row_hl(row)
    if line_hl and #text > 0 then
      vim.api.nvim_buf_set_extmark(buf, M.ns, i - 1, 0, { end_col = #text, hl_group = line_hl, priority = 200 })
    end
    if row.kind == "changed" and row.old and word_hl and row.state ~= "done" then
      for _, rg in ipairs(core.word_ranges(row.old, text)) do
        vim.api.nvim_buf_set_extmark(buf, M.ns, i - 1, rg[1], {
          end_col = math.min(rg[2], #text),
          hl_group = word_hl,
          priority = 210,
        })
      end
    end
  end
  for _, rm in ipairs(r.removed) do
    local virt = {}
    for _, l in ipairs(rm.lines) do
      virt[#virt + 1] = { { "- " .. l, "BasteRemoved" } }
    end
    local below = rm.row > #r.lines
    vim.api.nvim_buf_set_extmark(buf, M.ns, math.max(0, below and #r.lines - 1 or rm.row - 1), 0, {
      virt_lines = virt,
      virt_lines_above = not below,
    })
  end
end

function M.win()
  local win = wins[vim.api.nvim_get_current_tabpage()]
  if win and vim.api.nvim_win_is_valid(win) then
    return win
  end
end

function M.is_pane(win)
  for _, w in pairs(wins) do
    if w == win then
      return true
    end
  end
  return false
end

local function is_code_win(win)
  return not M.is_pane(win) and vim.api.nvim_win_get_config(win).relative == ""
end

M.is_code_win = is_code_win

---@return integer? the window the engineer types in
function M.main_win()
  local cur = vim.api.nvim_get_current_win()
  if is_code_win(cur) then
    return cur
  end
  local prev = vim.fn.win_getid(vim.fn.winnr("#"))
  if prev ~= 0 and not M.is_pane(prev) then
    return prev
  end
  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if is_code_win(w) then
      return w
    end
  end
end

function M.show(buf, opts)
  local tab = vim.api.nvim_get_current_tabpage()
  local win = M.win()
  if win then
    if vim.api.nvim_win_get_buf(win) ~= buf then
      vim.api.nvim_win_set_buf(win, buf)
    end
    return win
  end
  local cur = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_get_config(cur).relative ~= "" then
    return nil
  end
  local bottom = opts.position == "bottom"
  local total = bottom and vim.o.lines or vim.o.columns
  local size = opts.size <= 1 and math.floor(total * opts.size) or math.floor(opts.size)
  win = vim.api.nvim_open_win(buf, false, {
    split = opts.position == "bottom" and "below" or opts.position,
    win = cur,
    [bottom and "height" or "width"] = math.max(1, size),
  })
  wins[tab] = win
  vim.wo[win].number = true
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = "no"
  vim.wo[win].cursorline = true
  vim.wo[win].wrap = false
  vim.wo[win].foldenable = false
  return win
end

function M.hide()
  local tab = vim.api.nvim_get_current_tabpage()
  local win = wins[tab]
  wins[tab] = nil
  if win and vim.api.nvim_win_is_valid(win) and win ~= vim.api.nvim_get_current_win() then
    vim.api.nvim_win_close(win, true)
  end
end

function M.winbar(text)
  local win = M.win()
  if win then
    vim.wo[win].winbar = (text:gsub("%%", "%%%%"))
  end
end

function M.indicators(buf, r, top, bottom)
  vim.api.nvim_buf_clear_namespace(buf, M.ns_indicator, 0, -1)
  local above, below = core.outside(r, top, bottom)
  local function put(row, text)
    vim.api.nvim_buf_set_extmark(buf, M.ns_indicator, row - 1, 0, {
      virt_text = { { " " .. text .. " ", "BasteIndicator" } },
      virt_text_pos = "right_align",
    })
  end
  local function noun(n)
    return n == 1 and "change" or "changes"
  end
  if above.count > 0 then
    put(top, ("▲ %d %s above (line %d)"):format(above.count, noun(above.count), above.line))
  end
  if below.count > 0 then
    put(bottom, ("▼ %d %s below (line %d)"):format(below.count, noun(below.count), below.line))
  end
end

function M.follow(buf, r, line, indicators)
  local win = M.win()
  if not win or vim.api.nvim_win_get_buf(win) ~= buf then
    return
  end
  local n = #r.lines
  local height = vim.api.nvim_win_get_height(win)
  local row = math.min(core.row_for_line(r, line), math.max(1, n))
  local top = math.max(1, math.min(row - math.floor(height / 2), n - height + 1))
  vim.api.nvim_win_set_cursor(win, { row, 0 })
  vim.api.nvim_win_call(win, function()
    vim.fn.winrestview({ topline = top })
  end)
  if indicators == false then
    vim.api.nvim_buf_clear_namespace(buf, M.ns_indicator, 0, -1)
  else
    M.indicators(buf, r, top, math.min(n, top + height - 1))
  end
  return row, top
end

return M
