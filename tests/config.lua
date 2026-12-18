local H = require("tests.helpers")
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local baste = require("baste")
local config = require("baste.config")
local highlights = require("baste.ui.highlights")
local registry = require("baste.registry")
local pane = require("baste.ui.pane")

local function capture(fn)
  local seen = H.capture_notify()
  local ok, err = pcall(fn)
  return seen, ok, err
end

local function mapped(lhs)
  return vim.fn.maparg(lhs, "n") ~= ""
end

---@param opts table
local function setup_invalid(opts)
  baste.setup(opts)
end

test("config: a wrong option type errors with its path", function()
  local _, ok, err = capture(function()
    setup_invalid({ pane = { size = "wide" } })
  end)
  eq(ok, false, "setup failed")
  assert(err:find("pane.size: expected number", 1, true), err)
  _, ok, err = capture(function()
    setup_invalid({ keys = { ask = 3 } })
  end)
  assert(err:find("keys.ask: expected string or false", 1, true), err)
  _, ok, err = capture(function()
    setup_invalid({ pane = { position = "top" } })
  end)
  assert(err:find("pane.position: expected one of right, left, bottom", 1, true), err)
end)

test("config: an unknown option warns and names the key", function()
  local seen = capture(function()
    baste.setup({ pane = { sizee = 1 }, rewrite_ms = 5 })
  end)
  local text = vim.inspect(seen)
  assert(text:find("pane.sizee", 1, true), text)
  assert(text:find("rewrite_ms", 1, true), text)
  eq(seen[1].level, vim.log.levels.WARN, "warning level")
end)

test("config: setup with no options maps the default keys", function()
  baste.setup()
  for _, lhs in ipairs({ "<leader>ba", "<leader>bc", "<leader>bn", "<leader>bf", "<leader>bs", "<leader>bq" }) do
    assert(mapped(lhs), lhs .. " not mapped")
  end
  eq(vim.fn.maparg("<leader>ba", "n"), "<Plug>(baste-ask)", "maps to the plug")
  eq(vim.fn.maparg("<leader>bc", "x"), "<Plug>(baste-check)", "check in visual mode")
end)

test("config: keys = false maps nothing, plug maps remain", function()
  baste.setup({ keys = false })
  for _, lhs in ipairs({ "<leader>ba", "<leader>bc", "<leader>bn", "<leader>bf", "<leader>bs", "<leader>bq" }) do
    assert(not mapped(lhs), lhs .. " still mapped")
  end
  for _, spec in ipairs(registry.list) do
    assert(vim.fn.maparg(registry.plug(spec.name), "n") ~= "", spec.name .. " plug missing")
  end
end)

test("config: one key set to false skips only that key", function()
  baste.setup({ keys = { ask = false, close = "<leader>zz" } })
  assert(not mapped("<leader>ba"), "ask skipped")
  assert(mapped("<leader>bc"), "check kept")
  assert(mapped("<leader>zz"), "custom close")
  assert(not mapped("<leader>bq"), "default close replaced")
end)

test("config: a user highlight override survives :colorscheme", function()
  baste.setup({ highlights = { BasteAdded = { fg = 0xff0000 } } })
  eq(vim.api.nvim_get_hl(0, { name = "BasteAdded" }).fg, 0xff0000, "applied")
  vim.cmd("colorscheme default")
  eq(vim.api.nvim_get_hl(0, { name = "BasteAdded" }).fg, 0xff0000, "kept after colorscheme")
  assert(vim.api.nvim_get_hl(0, { name = "BasteChanged" }).fg, "theme default restored")
end)

test("config: the user's own :highlight wins over the default", function()
  vim.cmd("highlight clear")
  vim.api.nvim_set_hl(0, "BasteRemoved", { fg = 0x00ff00 })
  baste.setup()
  eq(vim.api.nvim_get_hl(0, { name = "BasteRemoved" }).fg, 0x00ff00, "default = true does not override")
end)

test("config: modules are loaded without side effects and :Baste works without setup", function()
  local result = vim.system({ vim.v.progpath, "--headless", "-u", "NONE", "-l", root .. "/tests/fresh.lua" }, { text = true }):wait(20000)
  eq(result.code, 0, "fresh process: " .. (result.stderr or ""))
end)

test("config: buffers outside a change set get no handlers and typing in them is harmless", function()
  local member = H.staged({ keys = false })
  vim.cmd("enew!")
  local other = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_set_lines(other, 0, -1, false, { "typing" })
  for _, event in ipairs({ "TextChanged", "TextChangedI", "CursorMoved", "CursorMovedI", "BufWritePost" }) do
    vim.api.nvim_exec_autocmds(event, { buffer = other })
  end
  eq(#vim.api.nvim_get_autocmds({ group = "baste", buffer = other }), 0, "no handlers attached")
  assert(#vim.api.nvim_get_autocmds({ group = "baste", buffer = member }) > 0, "the member buffer is watched")
end)

local function geometry(position, size)
  H.staged({ keys = false, pane = { position = position, size = size } })
  local pane_win = pane.win()
  local main = vim.api.nvim_get_current_win()
  local out = {
    pane = vim.api.nvim_win_get_position(pane_win),
    main = vim.api.nvim_win_get_position(main),
    width = vim.api.nvim_win_get_width(pane_win),
    height = vim.api.nvim_win_get_height(pane_win),
  }
  return out
end

test("config: pane.position left opens left of the code", function()
  local g = geometry("left", 0.3)
  assert(g.pane[2] < g.main[2], "pane column is left of main: " .. vim.inspect(g))
  eq(g.width, math.floor(vim.o.columns * 0.3), "width from size")
end)

test("config: pane.position bottom opens below the code", function()
  local g = geometry("bottom", 0.4)
  assert(g.pane[1] > g.main[1], "pane row is below main: " .. vim.inspect(g))
  eq(g.pane[2], g.main[2], "same column")
  eq(g.height, math.floor(vim.o.lines * 0.4), "height from size")
end)

test("config: pane.position right and an absolute size", function()
  local g = geometry("right", 30)
  assert(g.pane[2] > g.main[2], "pane column is right of main: " .. vim.inspect(g))
  eq(g.width, 30, "absolute columns")
end)

test("config: defaults come from one schema and validate", function()
  local cfg = config.defaults()
  eq(cfg.pane.position, "right", "position")
  eq(cfg.keys.next_hunk, "]c", "motion key")
  eq(config.build({ signs = false }).signs, false, "signs off")
end)

test("config: prompts are overridable by string or function", function()
  local prompts = require("baste.prompts")
  local ctx = { root = "/r", goal = "G", cursor = 1, files = { { path = "a.lua", lines = { "x" } } } }
  local cfg = config.build({ prompts = { ask = "custom {goal} in {path}", intro = function()
    return "INTRO"
  end } })
  eq(prompts.build(cfg, "ask", ctx), "custom G in a.lua", "string template")
  cfg = config.build({ prompts = { intro = function(c)
    return "hello " .. c.goal
  end } })
  assert(prompts.build(cfg, "ask", ctx):find("hello G", 1, true), "function part")
  cfg = config.build({ backend = { explore = false } })
  assert(not prompts.build(cfg, "ask", ctx):find("Read, Grep and Glob", 1, true), "explore paragraph dropped")
  assert(prompts.build(config.defaults(), "ask", ctx):find("Read, Grep and Glob", 1, true), "default keeps it")
end)

test("docs: doc/baste.txt and README are in sync with the defaults", function()
  local doc = dofile(root .. "/scripts/gen_doc.lua")
  eq(doc.stale(), {}, "stale files (run nvim --headless -u NONE -l scripts/gen_doc.lua)")
  local text = table.concat(vim.fn.readfile(root .. "/doc/baste.txt"), "\n")
  for _, name in ipairs(highlights.names()) do
    assert(text:find(name, 1, true), name .. " is not documented")
  end
  for _, spec in ipairs(registry.list) do
    assert(text:find(registry.plug(spec.name), 1, true), spec.name .. " plug is not documented")
  end
end)

test("config: a second setup rebinds the motions of a buffer already in a change set", function()
  H.staged({ keys = { next_hunk = "]x" } })
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  vim.cmd("normal ]x")
  eq(vim.api.nvim_win_get_cursor(0)[1], 8, "first setup's key moves to the next hunk")
  baste.setup({ keys = { next_hunk = "]y" } })
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  vim.cmd("normal ]y")
  eq(vim.api.nvim_win_get_cursor(0)[1], 8, "new key moves")
  assert(vim.fn.maparg("]x", "n") == "", "old key is gone")
  baste.setup({ keys = false })
  assert(vim.fn.maparg("]y", "n") == "", "keys = false removes the motions")
end)

test("health: setup() without options counts as called", function()
  local lines = {}
  local original = {}
  for _, level in ipairs({ "start", "ok", "info", "warn", "error" }) do
    original[level] = vim.health[level]
    rawset(vim.health, level, function(msg)
      lines[#lines + 1] = level .. ": " .. msg
    end)
  end
  H.on_cleanup(function()
    for level, fn in pairs(original) do
      rawset(vim.health, level, fn)
    end
  end)
  baste.setup()
  require("baste.health").check()
  local text = table.concat(lines, "\n")
  assert(not text:find("has not been called", 1, true), text)
  assert(text:find("Options are valid", 1, true), text)
end)
