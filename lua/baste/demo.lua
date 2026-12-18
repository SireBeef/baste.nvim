local buffers = require("baste.buffers")
local claude = require("baste.backend.claude")
local config = require("baste.config")
local core = require("baste.core")
local events = require("baste.events")
local session = require("baste.session")
local state = require("baste.state")

local M = {}

M.goal = "wrap the menu selection around at both ends"

M.files = {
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

M.reply = table.concat({
  "COMMENT: wrap the selection and guard the unknown-key and empty cases",
  "FILE: menu.lua",
  "<<<<<<< FIND",
  "  return { items = items, selected = 1 }",
  "=======",
  "  return { items = items, selected = 1, wrap = true }",
  ">>>>>>> REPLACE",
  "<<<<<<< FIND",
  "  menu.selected = menu.selected + delta",
  "=======",
  "  local count = #menu.items",
  "  menu.selected = (menu.selected - 1 + delta) % count + 1",
  ">>>>>>> REPLACE",
  "<<<<<<< FIND",
  "  return menu.items[menu.selected]",
  "=======",
  '  return menu.items[menu.selected] or ""',
  ">>>>>>> REPLACE",
  "FILE: input.lua",
  "<<<<<<< FIND",
  "  local delta = keys[key]",
  "=======",
  "  local delta = keys[key] or 0",
  ">>>>>>> REPLACE",
}, "\n")

M.typed = {
  { find = "  return { items = items, selected = 1 }", replace = "  return { items = items, selected = 1, wrap = true }" },
  { find = "  menu.selected = menu.selected + delta", replace = "  menu.selected = (menu.selected + delta - 1) % #menu.items + 1" },
}

M.rewrite_reply = table.concat({
  "```lua",
  "  menu.selected = (menu.selected + delta - 1) % #menu.items + 1",
  "  menu.last_delta = delta",
  "```",
}, "\n")

local demo_roots = {}
local inner

function M.request(cmd, prompt, opts, on_done, kind)
  if not demo_roots[opts.cwd] then
    return inner(cmd, prompt, opts, on_done, kind)
  end
  vim.defer_fn(function()
    on_done(kind == "rewrite" and M.rewrite_reply or "DONE")
  end, 400)
  return { kill = function() end }
end

local function install_backend()
  local user = vim.deepcopy(config.user() or {})
  user.backend = user.backend or {}
  if user.backend.request ~= M.request then
    inner = user.backend.request or claude.request
    user.backend.request = M.request
    config.setup(user)
  end
end

function M.start()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir .. "/.git", "p")
  for name, lines in pairs(M.files) do
    vim.fn.writefile(lines, dir .. "/" .. name)
  end
  vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/menu.lua"))
  local buf = vim.api.nvim_get_current_buf()
  local root = buffers.root_of(buf)
  demo_roots[root] = true
  install_backend()
  local cs = state.ensure(root)
  cs.goal = M.goal
  session.apply_reply(cs, M.reply)
  local typed = core.apply_edits(vim.api.nvim_buf_get_lines(buf, 0, -1, false), M.typed)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, typed)
  events.on_change(buf)
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
end

return M
