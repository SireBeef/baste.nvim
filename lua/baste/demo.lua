local actions = require("baste.actions")
local buffers = require("baste.buffers")
local claude = require("baste.backend.claude")
local config = require("baste.config")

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
    "  if menu.selected < 1 then",
    "    menu.selected = 1",
    "  end",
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
  "COMMENT: wrap with modulo instead of clamping",
  "FILE: menu.lua",
  "<<<<<<< FIND",
  "function M.new(items)",
  "=======",
  "function M.new(items)",
  '  assert(#items > 0, "a menu needs at least one item")',
  ">>>>>>> REPLACE",
  "<<<<<<< FIND",
  "  menu.selected = menu.selected + delta",
  "  if menu.selected < 1 then",
  "    menu.selected = 1",
  "  end",
  "=======",
  "  menu.selected = (menu.selected - 1 + delta) % #menu.items + 1",
  ">>>>>>> REPLACE",
  "FILE: input.lua",
  "<<<<<<< FIND",
  "  local delta = keys[key]",
  "=======",
  "  local delta = keys[key] or 0",
  ">>>>>>> REPLACE",
}, "\n")

M.hint = "baste demo: type the proposed change in the left buffer, ]c for the next change, ]f for the other file"

local demo_roots = {}
local inner

local function answer(prompt, kind)
  if kind == "ask" then
    return M.reply
  elseif kind ~= "rewrite" then
    return "DONE"
  end
  local ours = prompt:match("What they typed there:\n<<<\n(.-)\n>>>")
  if not ours then
    return nil, "the demo cannot read a custom rewrite prompt"
  end
  return ("```lua\n%s\n```"):format(ours)
end

function M.request(cmd, prompt, opts, on_done, kind)
  if not demo_roots[opts.cwd] then
    return inner(cmd, prompt, opts, on_done, kind)
  end
  vim.defer_fn(function()
    on_done(answer(prompt, kind))
  end, kind == "rewrite" and 400 or 800)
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
  demo_roots[buffers.root_of(vim.api.nvim_get_current_buf())] = true
  install_backend()
  vim.notify(M.hint, vim.log.levels.INFO)
  actions.ask(M.goal)
end

return M
