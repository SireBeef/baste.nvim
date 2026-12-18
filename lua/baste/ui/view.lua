local autocmds = require("baste.autocmds")
local buffers = require("baste.buffers")
local config = require("baste.config")
local core = require("baste.core")
local pane = require("baste.ui.pane")
local signs = require("baste.ui.signs")
local state = require("baste.state")

local M = {}

local COMMENT_WIDTH = 60

local function shorten(text)
  if vim.fn.strchars(text) <= COMMENT_WIDTH then
    return text
  end
  return vim.fn.strcharpart(text, 0, COMMENT_WIDTH - 1) .. "…"
end

---@param buf integer
---@return integer
function M.cursor_line(buf)
  local win = vim.fn.bufwinid(buf)
  return win ~= -1 and vim.api.nvim_win_get_cursor(win)[1] or 1
end

local function pending_elsewhere(cs, path)
  local out = {}
  for _, p in ipairs(cs.order) do
    if p ~= path then
      local n = state.live_count(cs, p)
      if n > 0 then
        out[#out + 1] = ("%s %d"):format(vim.fs.basename(p), n)
      end
    end
  end
  return out
end

local function winbar_text(cs, path)
  local r = cs.results[path]
  local parts = { " baste", vim.fs.basename(path) }
  if r then
    local c = core.counts(r)
    parts[#parts + 1] = ("%d pending · %d diverged · %d done"):format(c.pending, c.diverged, c.done)
  end
  local status = state.status(cs)
  if status then
    parts[#parts + 1] = status
  end
  if cs.comment and cs.comment ~= "" then
    parts[#parts + 1] = shorten(cs.comment)
  end
  local others = pending_elsewhere(cs, path)
  if #others > 0 then
    parts[#parts + 1] = "also: " .. table.concat(others, " · ")
  end
  return table.concat(parts, "  │  ")
end

---@param cs baste.ChangeSet
function M.repaint_winbar(cs)
  local path = pane.shown_path()
  if path and cs.files[path] then
    pane.winbar(winbar_text(cs, path))
  end
end

function M.follow(cs, path)
  local r = cs.results[path]
  local buf = buffers.buf_of(path)
  local opts = config.get().pane
  if r and buf and opts.follow_cursor and pane.shown_path() == path then
    pane.follow(pane.buf_for(path), r, M.cursor_line(buf), opts.indicators)
  end
end

---@return table? the render result, nil when the file cannot be read
function M.refresh(cs, path)
  local fc = cs.files[path]
  if not fc then
    return
  end
  local lines = buffers.read(path)
  if not lines then
    return
  end
  local r = core.render(fc, lines)
  cs.results[path] = r
  local buf = buffers.buf_of(path)
  if buf then
    signs.paint(buf, r, config.get().signs)
  end
  if pane.shown_path() == path then
    pane.paint(pane.buf_for(path), r)
    pane.winbar(winbar_text(cs, path))
    M.follow(cs, path)
  end
  return r
end

---@param buf integer
local function sync_pane(buf)
  local cs, path = state.locate(buf)
  if not cs or not path then
    pane.hide()
    return
  end
  autocmds.watch(buf)
  local win = pane.show(pane.buf_for(path, vim.bo[buf].filetype), config.get().pane)
  if win then
    M.refresh(cs, path)
  end
end

function M.enter()
  local win = vim.api.nvim_get_current_win()
  if not pane.is_code_win(win) then
    return
  end
  local buf = vim.api.nvim_win_get_buf(win)
  if vim.bo[buf].buftype == "" then
    sync_pane(buf)
  end
end

return M
