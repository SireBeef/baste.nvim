local H = require("tests.helpers")
local baste = require("baste")
local core = require("baste.core")
local pane = require("baste.ui.pane")
local state = require("baste.state")

local function start(opts)
  local seen = H.capture_notify()
  baste.setup(vim.tbl_deep_extend("force", { keys = false, rewrite = { delay_ms = 60 } }, opts or {}))
  baste.demo()
  local buf = vim.api.nvim_get_current_buf()
  H.on_cleanup(function()
    if vim.api.nvim_buf_is_valid(buf) then
      vim.api.nvim_set_current_buf(buf)
      baste.close()
    end
  end)
  wait_for(pane.win, "the demo's proposal")
  baste.sync()
  return buf, seen
end

local function pane_groups()
  local groups = {}
  for _, m in ipairs(vim.api.nvim_buf_get_extmarks(vim.api.nvim_win_get_buf(pane.win()), pane.ns, 0, -1, { details = true })) do
    local d = assert(m[4])
    local group = d.hl_group or (d.virt_lines and d.virt_lines[1][1][2])
    if group then
      groups[group] = true
    end
  end
  return groups
end

test("demo: starts like a fresh ask, every hunk pending in the normal colors", function()
  local buf, seen = start()
  local cs, path = state.locate(buf)
  local states = H.states(assert(cs).results[path])
  assert(#states > 1, "several hunks")
  eq(vim.tbl_count(vim.tbl_filter(function(s)
    return s ~= "pending"
  end, states)), 0, "only pending hunks: " .. vim.inspect(states))
  local groups = pane_groups()
  for _, want in ipairs({ "BasteAdded", "BasteChanged", "BasteChangedWord", "BasteRemoved" }) do
    assert(groups[want], want .. " missing: " .. vim.inspect(groups))
  end
  assert(not groups.BasteDiverged and not groups.BasteDone, "no diverged or done marks: " .. vim.inspect(groups))
  assert(H.winbar():find("also: input.lua 1", 1, true), H.winbar())
  eq(#seen, 1, "one hint")
  eq(seen[1].level, vim.log.levels.INFO, "hint level")
  assert(seen[1].msg:find("]c", 1, true) and seen[1].msg:find("]f", 1, true), seen[1].msg)
end)

test("demo: a change typed differently is rewritten to build on what was typed", function()
  local buf = start()
  local mine = "  menu.selected = (menu.selected + delta - 1) % #menu.items + 1"
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local typed = core.apply_edits(lines, {
    { find = "  menu.selected = menu.selected + delta\n  if menu.selected < 1 then\n    menu.selected = 1\n  end", replace = mine },
  })
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, typed)
  vim.api.nvim_exec_autocmds("TextChanged", { buffer = buf })
  H.counts_are("1 pending · 1 diverged · 0 done")
  wait_for(function()
    return H.winbar():find("target rewritten", 1, true) ~= nil
  end, "the demo's rewrite")
  H.counts_are("1 pending · 0 diverged · 1 done")
  assert(vim.tbl_contains(H.pane_lines(), mine), "pane shows the typed version")
end)
