local autocmds = require("baste.autocmds")
local buffers = require("baste.buffers")
local claude = require("baste.backend.claude")
local core = require("baste.core")
local pane = require("baste.ui.pane")
local range = require("baste.range")
local session = require("baste.session")
local signs = require("baste.ui.signs")
local state = require("baste.state")
local view = require("baste.ui.view")

local M = {}

local function focus_buf()
  local win = pane.main_win()
  return win and vim.api.nvim_win_get_buf(win), win
end

local function open_file(path)
  local win = pane.main_win()
  if not win then
    return
  end
  vim.api.nvim_set_current_win(win)
  if buffers.path_of(vim.api.nvim_win_get_buf(win)) ~= path then
    vim.cmd("edit " .. vim.fn.fnameescape(path))
  end
end

local function context_files(cs, path)
  local files = {}
  local function add(p)
    local fc = cs.files[p]
    local lines = fc and core.render(fc, buffers.read(p) or {}).lines or buffers.read(p)
    if lines then
      files[#files + 1] = { path = buffers.rel(cs.root, p), lines = lines }
    end
  end
  add(path)
  for _, p in ipairs(cs.order) do
    if p ~= path and #files < 4 then
      add(p)
    end
  end
  return files
end

local function goto_first_hunk(cs, path)
  local r = view.refresh(cs, path)
  local line = r and core.next_hunk(r, 0, vim.api.nvim_buf_line_count(0), 1)
  if line then
    vim.api.nvim_win_set_cursor(0, { line, 0 })
  end
end

local function jump_file(dir)
  local cs, path = state.locate(focus_buf())
  if not cs then
    return false
  end
  local files = state.live_files(cs)
  if #files == 0 then
    vim.notify("baste: no files with pending changes")
    return true
  end
  local idx = 0
  for i, p in ipairs(files) do
    if p == path then
      idx = i
    end
  end
  local nxt
  if idx == 0 then
    nxt = files[dir > 0 and 1 or #files]
  else
    nxt = files[(idx - 1 + dir) % #files + 1]
  end
  open_file(nxt)
  goto_first_hunk(cs, nxt)
  return true
end

local function jump_hunk(dir)
  local buf = vim.api.nvim_get_current_buf()
  local cs, path = state.locate(buf)
  local r = cs and view.refresh(cs, path)
  local line = r and core.next_hunk(r, vim.api.nvim_win_get_cursor(0)[1], vim.api.nvim_buf_line_count(buf), dir)
  if line then
    vim.api.nvim_win_set_cursor(0, { line, 0 })
    return true
  end
  return false
end

function M.next_hunk()
  return jump_hunk(1)
end

function M.prev_hunk()
  return jump_hunk(-1)
end

function M.next_file()
  return jump_file(1)
end

function M.prev_file()
  return jump_file(-1)
end

function M.files()
  local cs = state.set_for(focus_buf())
  if not cs or #cs.order == 0 then
    vim.notify("baste: no change set yet")
    return
  end
  local items = {}
  for _, p in ipairs(cs.order) do
    items[#items + 1] = { path = p, label = ("%s  (%d pending)"):format(buffers.rel(cs.root, p), state.live_count(cs, p)) }
  end
  vim.ui.select(items, {
    prompt = "Change set files",
    format_item = function(item)
      return item.label
    end,
  }, function(item)
    if item then
      open_file(item.path)
      goto_first_hunk(cs, item.path)
    end
  end)
end

local function propose(kind, goal, check)
  local buf = focus_buf()
  if not buf or vim.bo[buf].buftype ~= "" or vim.api.nvim_buf_get_name(buf) == "" then
    vim.notify("baste: open a file first", vim.log.levels.WARN)
    return
  end
  local cs = state.ensure(buffers.root_of(buf))
  if goal then
    cs.goal = goal
  end
  local ctx = {
    kind = kind,
    root = cs.root,
    goal = cs.goal or "improve this code",
    cursor = view.cursor_line(buf),
    files = context_files(cs, buffers.path_of(buf)),
  }
  if check then
    ctx.first, ctx.last = check.first, check.last
    ctx.code = vim.api.nvim_buf_get_lines(buf, check.first - 1, check.last, false)
  end
  session.propose(cs, kind, ctx)
end

---@param goal? string
function M.ask(goal)
  local function go(text)
    if text and vim.trim(text) ~= "" then
      propose("ask", vim.trim(text))
    end
  end
  if goal and goal ~= "" then
    go(goal)
  else
    vim.ui.input({ prompt = "What change do you want? " }, go)
  end
end

function M.next()
  local buf = focus_buf()
  local cs = buf and state.set_for(buf)
  if not cs or not cs.goal then
    return M.ask()
  end
  propose("next")
end

---@param opts? { first: integer, last: integer }
function M.check(opts)
  local buf = focus_buf()
  local first, last
  if opts and opts.first then
    first, last = opts.first, opts.last
  else
    first, last = range.selection()
    if not first then
      first, last = range.around_cursor(buf, view.cursor_line(buf) - 1)
    end
  end
  propose("check", nil, { first = first, last = last })
end

function M.reset()
  local root = buffers.root_of(focus_buf())
  claude.reset(root)
  local cs = state.get(root)
  if cs then
    session.cancel_all(cs)
  end
  vim.notify("baste: started a fresh project conversation")
end

function M.sync()
  local cs, path = state.locate(focus_buf())
  if cs and path then
    state.settle(cs, path)
    view.refresh(cs, path)
  end
end

function M.close()
  local buf = focus_buf()
  if not buf then
    return
  end
  local cs = state.remove(buffers.root_of(buf))
  if not cs then
    return
  end
  session.cancel_all(cs)
  for _, t in pairs(cs.timers) do
    t:stop()
    t:close()
  end
  for _, p in ipairs(cs.order) do
    local b = buffers.buf_of(p)
    if b then
      signs.clear(b)
      autocmds.unwatch(b)
    end
    pane.drop_buf(p)
  end
  pane.hide()
end

function M.demo()
  require("baste.demo").start()
end

return M
