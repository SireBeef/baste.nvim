local core = require("baste.core")
local pane = require("baste.ui.pane")

local function marks(buf, ns)
  local out = {}
  for _, m in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })) do
    out[#out + 1] = { row = m[2] + 1, col = m[3], d = m[4] }
  end
  return out
end

local function hl_on(buf, row)
  local out = {}
  for _, m in ipairs(marks(buf, pane.ns)) do
    if m.row == row and m.d.hl_group then
      out[#out + 1] = m.d.hl_group
    end
  end
  return out
end

local BASE = { "a", "let x = 1;", "c", "d", "e", "f", "g", "h" }

test("pane: pending changed, added, removed, done and diverged use their colors", function()
  local ours = { "a", "let x = 1;", "c", "d", "E", "f", "g", "mine" }
  local r = core.merge(BASE, ours, { "a", "let y = 1;", "c", "d", "E", "f", "g", "H2" })
  local buf = pane.new_buf("t1", "lua")
  pane.paint(buf, r)
  eq(vim.api.nvim_buf_get_lines(buf, 0, -1, false), r.lines, "buffer shows merged target")
  eq(hl_on(buf, 2), { "BasteChanged", "BasteChangedWord" }, "pending changed row plus word")
  eq(hl_on(buf, 5), { "BasteDone" }, "done row dimmed")
  eq(r.hunks[3].state, "diverged", "last hunk diverged")
  eq(hl_on(buf, 8), { "BasteDiverged", "BasteDivergedWord" }, "diverged row")
end)

test("pane: removed lines are strikethrough virtual lines", function()
  local r = core.merge(BASE, BASE, { "a", "let x = 1;", "c", "d", "e", "f", "h" })
  local buf = pane.new_buf("t2", "lua")
  pane.paint(buf, r)
  local found
  for _, m in ipairs(marks(buf, pane.ns)) do
    if m.d.virt_lines then
      found = m.d.virt_lines[1][1]
    end
  end
  eq(found, { "- g", "BasteRemoved" }, "virt line")
  eq(vim.api.nvim_get_hl(0, { name = "BasteRemoved" }).strikethrough, true, "strikethrough")
end)

test("pane: groups carry foreground colors and the word group is bold underlined", function()
  for _, name in ipairs({ "BasteAdded", "BasteChanged", "BasteRemoved", "BasteDiverged" }) do
    assert(vim.api.nvim_get_hl(0, { name = name }).fg, name .. " has no fg")
  end
  local w = vim.api.nvim_get_hl(0, { name = "BasteChangedWord" })
  assert(w.bold and w.underline, "word group")
  vim.cmd("highlight clear")
  vim.api.nvim_set_hl(0, "Changed", { fg = 0x123456 })
  vim.cmd("doautocmd ColorScheme")
  eq(vim.api.nvim_get_hl(0, { name = "BasteChanged" }).fg, 0x123456, "re-defined on ColorScheme")
end)

test("pane: follow centers the matching row and shows above/below rows", function()
  local base, target = {}, {}
  for i = 1, 100 do
    base[i] = "line " .. i
    target[i] = (i == 5 or i == 50 or i == 95) and "CHANGED " .. i or "line " .. i
  end
  vim.cmd("enew!")
  local main = vim.api.nvim_get_current_win()
  local buf = pane.new_buf("t3", "lua")
  local win = pane.show(buf, { position = "right", size = 0.4 })
  vim.api.nvim_win_call(assert(win), function()
    vim.cmd.resize(20)
  end)
  eq(vim.api.nvim_get_current_win(), main, "focus not stolen")
  local r = core.merge(base, base, target)
  pane.paint(buf, r)
  local row = pane.follow(buf, r, 50)
  eq(row, 50, "row")
  eq(vim.fn.getwininfo(win)[1].topline, 40, "centered")
  local texts = {}
  for _, m in ipairs(marks(buf, pane.ns_indicator)) do
    texts[#texts + 1] = m.d.virt_text[1][1]
  end
  eq(texts, { " ▲ 1 change above (line 5) ", " ▼ 1 change below (line 95) " }, "indicators")
  eq(vim.api.nvim_get_current_win(), main, "still not stolen")
  pane.hide()
end)
