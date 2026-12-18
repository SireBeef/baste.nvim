local baste = require("baste")
local pane = require("baste.ui.pane")

local M = {}

local cleanups = {}

---@param fn fun()
function M.on_cleanup(fn)
  cleanups[#cleanups + 1] = fn
end

function M.cleanup()
  for i = #cleanups, 1, -1 do
    pcall(cleanups[i])
  end
  cleanups = {}
  vim.cmd("silent! only")
  vim.cmd("silent! %bwipeout!")
end

function M.states(r)
  return vim.tbl_map(function(h)
    return h.state
  end, r.hunks)
end

function M.winbar()
  return pane.win() and vim.wo[pane.win()].winbar or ""
end

function M.pane_lines()
  return vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(pane.win()), 0, -1, false)
end

function M.wait_for_winbar(text)
  local ok = vim.wait(5000, function()
    return M.winbar():find(text, 1, true) ~= nil
  end, 20)
  assert(ok, ("expected '%s' in winbar: %s"):format(text, M.winbar()))
end

function M.counts_are(text)
  baste.sync()
  assert(M.winbar():find(text, 1, true), ("expected '%s' in winbar: %s"):format(text, M.winbar()))
end

local function close_set(buf)
  return function()
    if vim.api.nvim_buf_is_valid(buf) then
      vim.api.nvim_set_current_buf(buf)
      baste.close()
    end
  end
end

---@param files table<string, string[]> must include a.lua, which is opened
---@return string root, integer buf
function M.project(files)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir .. "/.git", "p")
  for name, lines in pairs(files) do
    vim.fn.writefile(lines, dir .. "/" .. name)
  end
  vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/a.lua"))
  local buf = vim.api.nvim_get_current_buf()
  M.on_cleanup(close_set(buf))
  return vim.fs.normalize(assert(vim.uv.fs_realpath(dir))), buf
end

---@return { msg: string, level: integer }[] seen
function M.capture_notify()
  local seen = {}
  local original = vim.notify
  rawset(vim, "notify", function(msg, level)
    seen[#seen + 1] = { msg = msg, level = level }
  end)
  M.on_cleanup(function()
    rawset(vim, "notify", original)
  end)
  return seen
end

---@param replies (string|fun(): string)[] one per request, in order
---@param opts? baste.UserConfig
---@return { prompt: string, opts: table, kind: string }[] calls
function M.stub(replies, opts)
  local calls = {}
  local function request(_, prompt, request_opts, on_done, kind)
    calls[#calls + 1] = { prompt = prompt, opts = request_opts, kind = kind }
    local reply = table.remove(replies, 1)
    local job = { dead = false }
    function job.kill()
      job.dead = true
    end
    vim.defer_fn(function()
      if not job.dead then
        on_done(type(reply) == "function" and reply() or reply)
      end
    end, 40)
    return job
  end
  baste.setup(vim.tbl_deep_extend("force", { rewrite = { delay_ms = 60 }, backend = { request = request } }, opts or {}))
  return calls
end

function M.edit(file, find, replace)
  return ("FILE: %s\n<<<<<<< FIND\n%s\n=======\n%s\n>>>>>>> REPLACE\n"):format(file, find, replace)
end

M.staged_files = {
  ["menu.lua"] = {
    "local M = {}",
    "",
    "function M.new(items)",
    "  return { items = items, selected = 1 }",
    "end",
    "",
    "function M.move(menu, delta)",
    "  menu.selected = menu.selected + delta",
    "  return menu",
    "end",
    "",
    "function M.label(menu)",
    "  return menu.items[menu.selected]",
    "end",
    "",
    "return M",
  },
  ["input.lua"] = {
    'local menu = require("menu")',
    "",
    "local keys = { j = 1, k = -1 }",
    "",
    "local function handle(state, key)",
    "  local delta = keys[key]",
    "  return menu.move(state, delta)",
    "end",
    "",
    "return handle",
  },
}

local STAGED_REPLY = "COMMENT: wrap the selection and guard the unknown-key and empty cases\n"
  .. M.edit("menu.lua", "  return { items = items, selected = 1 }", "  return { items = items, selected = 1, wrap = true }")
  .. M.edit(
    "menu.lua",
    "  menu.selected = menu.selected + delta",
    "  local count = #menu.items\n  menu.selected = (menu.selected - 1 + delta) % count + 1"
  )
  .. M.edit("menu.lua", "  return menu.items[menu.selected]", '  return menu.items[menu.selected] or ""')
  .. M.edit("input.lua", "  local delta = keys[key]", "  local delta = keys[key] or 0")

local STAGED_TYPING = {
  { find = "  return { items = items, selected = 1 }", replace = "  return { items = items, selected = 1, wrap = true }" },
  { find = "  menu.selected = menu.selected + delta", replace = "  menu.selected = (menu.selected + delta - 1) % #menu.items + 1" },
}

---@param opts? baste.UserConfig
---@return integer buf menu.lua
function M.staged(opts)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir .. "/.git", "p")
  for name, lines in pairs(M.staged_files) do
    vim.fn.writefile(lines, dir .. "/" .. name)
  end
  vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/menu.lua"))
  local buf = vim.api.nvim_get_current_buf()
  M.on_cleanup(close_set(buf))
  M.stub({ STAGED_REPLY }, vim.tbl_deep_extend("force", { rewrite = { delay_ms = 100000 } }, opts or {}))
  baste.ask("wrap the menu selection around at both ends")
  M.wait_for_winbar("also: input.lua")
  local typed = require("baste.core").apply_edits(vim.api.nvim_buf_get_lines(buf, 0, -1, false), STAGED_TYPING)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, typed)
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  baste.sync()
  return buf
end

return M
