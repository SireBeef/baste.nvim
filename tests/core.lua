local core = require("baste.core")
local edits = require("baste.edits")

local BASE = { "a", "b", "c", "d", "e", "f", "g", "h" }

local function states(r)
  return vim.tbl_map(function(h)
    return h.state
  end, r.hunks)
end

test("core: edit applies once, reports misses and ambiguity", function()
  local lines, errs, n = core.apply_edits({ "x = 1", "y = 2", "y = 2" }, {
    { find = "x = 1", replace = "x = 10" },
    { find = "y = 2", replace = "y = 3" },
    { find = "zzz", replace = "q" },
  })
  eq(lines, { "x = 10", "y = 2", "y = 2" }, "lines")
  eq(n, 1, "applied")
  eq(#errs, 2, "errors")
end)

test("core: edit reply parser", function()
  local r = edits.parse(table.concat({
    "COMMENT: tidy",
    "FILE: src/a.lua",
    "<<<<<<< FIND",
    "local x = 1",
    "=======",
    "local x = 2",
    "local y = 3",
    ">>>>>>> REPLACE",
    "FILE: src/b.lua",
    "<<<<<<< FIND",
    "foo",
    "=======",
    ">>>>>>> REPLACE",
  }, "\n"))
  eq(r.errors, {}, "errors")
  eq(r.comment, "tidy", "comment")
  eq(r.edits[1], { file = "src/a.lua", find = "local x = 1", replace = "local x = 2\nlocal y = 3" }, "edit 1")
  eq(r.edits[2], { file = "src/b.lua", find = "foo", replace = "" }, "edit 2")
  eq(edits.parse("DONE").done, true, "done")
  eq(#edits.parse("FILE: a\n<<<<<<< FIND\nx").errors, 1, "unterminated")
end)

test("core: untouched merge is just the base", function()
  local r = core.merge(BASE, BASE, BASE)
  eq(r.lines, BASE, "lines")
  eq(r.hunks, {}, "hunks")
end)

test("core: pending hunk shows the target, changed vs added vs removed", function()
  local target = { "a", "B", "c", "d", "e", "new", "f", "h" }
  local r = core.merge(BASE, BASE, target)
  eq(r.lines, target, "lines")
  eq(states(r), { "pending", "pending", "pending" }, "states")
  eq(r.rows[2].kind, "changed", "changed row")
  eq(r.rows[2].old, "b", "old text")
  eq(r.rows[6].kind, "added", "added row")
  eq(r.removed[1].lines, { "g" }, "removed g")
end)

test("core: your edits outside the target's changes carry through", function()
  local ours = { "a", "b", "c", "d", "e", "f", "mine", "h" }
  local target = { "A", "b", "c", "d", "e", "f", "g", "h" }
  local r = core.merge(BASE, ours, target)
  eq(r.lines, { "A", "b", "c", "d", "e", "f", "mine", "h" }, "carried line survives")
  eq(states(r), { "pending" }, "only the claude change is a hunk")
end)

test("core: ours == target is done, then gone after save", function()
  local target = { "a", "B", "c", "d", "e", "f", "g", "h" }
  local fc = core.new_file(BASE, target)
  local ours = vim.deepcopy(target)
  local r = core.render(fc, ours)
  eq(states(r), { "done" }, "done before save")
  eq(r.rows[2].state, "done", "dimmed row")
  core.mark_saved(fc, ours)
  r = core.render(fc, ours)
  eq(r.hunks, {}, "no hunks after save")
  eq(r.lines, target, "text still shown")
end)

test("core: render never changes what was saved, only mark_saved and prune_saved do", function()
  local target = { "a", "B", "c", "d", "e", "f", "g", "h" }
  local fc = core.new_file(BASE, target)
  core.mark_saved(fc, vim.deepcopy(target))
  local saved = vim.deepcopy(fc.saved)
  assert(next(saved), "something was saved")
  eq(states(core.render(fc, BASE)), { "pending" }, "reverted text is pending")
  eq(fc.saved, saved, "render left the saved set alone")
  core.prune_saved(fc, BASE)
  eq(fc.saved, {}, "prune_saved forgot it")
  eq(states(core.render(fc, target)), { "done" }, "retyped text is done, not saved")
end)

test("core: done hunk turns live again when its target changes", function()
  local target = { "a", "B", "c", "d", "e", "f", "g", "h" }
  local fc = core.new_file(BASE, target)
  local ours = vim.deepcopy(target)
  core.mark_saved(fc, ours)
  fc.target = { "a", "BB", "c", "d", "e", "f", "g", "h" }
  eq(states(core.render(fc, ours)), { "diverged" }, "live again")
end)

test("core: differing edit is diverged", function()
  local ours = { "a", "mine", "c", "d", "e", "f", "g", "h" }
  local target = { "a", "B", "c", "d", "e", "f", "g", "h" }
  local r = core.merge(BASE, ours, target)
  eq(states(r), { "diverged" }, "state")
  eq(r.lines, target, "shows claude's target")
  eq(r.hunks[1].ours, { "mine" }, "ours kept on the hunk")
end)

test("core: rewrite of a diverged hunk leaves the rest of the target alone", function()
  local ours = { "a", "mine", "c", "d", "e", "f", "g", "h" }
  local fc = core.new_file(BASE, { "a", "B", "c", "d", "e", "f", "G", "h" })
  local r = core.render(fc, ours)
  local h
  for _, x in ipairs(r.hunks) do
    if x.state == "diverged" then
      h = x
    end
  end
  assert(core.rewrite_hunk(fc, ours, h.key, "mine", { "mine2", "extra" }))
  eq(fc.target, { "a", "mine2", "extra", "c", "d", "e", "f", "G", "h" }, "target")
  assert(not core.rewrite_hunk(fc, { "a", "other", "c", "d", "e", "f", "g", "h" }, h.key, "mine", { "x" }), "stale")
end)

test("core: line mapping follows the alignment", function()
  local target = { "a", "x1", "x2", "b", "c", "d", "e", "f", "g", "h" }
  local r = core.merge(BASE, BASE, target)
  eq(core.row_for_line(r, 1), 1, "a")
  eq(core.row_for_line(r, 2), 4, "b is pushed down by the insertion")
  eq(core.row_for_line(r, 8), 10, "h")
end)

test("core: next/prev hunk skips done", function()
  local target = { "A", "b", "c", "d", "E", "f", "G", "h" }
  local ours = { "a", "b", "c", "d", "E", "f", "g", "h" }
  local r = core.merge(BASE, ours, target)
  eq(states(r), { "pending", "done", "pending" }, "states")
  eq(core.next_hunk(r, 1, 8, 1), 7, "next skips done")
  eq(core.next_hunk(r, 7, 8, -1), 1, "prev skips done")
  eq(core.next_hunk(r, 7, 8, 1), nil, "none after")
end)

test("core: word ranges mark only changed words", function()
  eq(core.word_ranges("let x = 1;", "let y = 1;"), { { 4, 5 } }, "one word")
end)

test("core regression: two consecutive asks on one file never lose surrounding code", function()
  local file = {
    "pub struct Menu {",
    "    selected: usize,",
    "    blink_tick: u8,",
    "}",
    "",
    "impl Menu {",
    "    fn tick(&mut self) {",
    "        self.blink_tick += 1;",
    "    }",
    "}",
  }
  local cs = { files = {}, order = {} }
  local read = function()
    return vim.deepcopy(file)
  end
  local n = core.add_edits(cs, { { file = "m.rs", find = "    blink_tick: u8,", replace = "    blink_tick: u8,\n    blink_on: bool," } }, read)
  eq(n, 1, "first ask")
  local typed = vim.deepcopy(file)
  table.insert(typed, 4, "    blink_on: bool,")
  file = typed
  n = core.add_edits(cs, { { file = "m.rs", find = "        self.blink_tick += 1;", replace = "        self.blink_tick += 1;\n        self.blink_on = !self.blink_on;" } }, read)
  eq(n, 1, "second ask")
  local r = core.render(cs.files["m.rs"], file)
  eq(r.lines, {
    "pub struct Menu {",
    "    selected: usize,",
    "    blink_tick: u8,",
    "    blink_on: bool,",
    "}",
    "",
    "impl Menu {",
    "    fn tick(&mut self) {",
    "        self.blink_tick += 1;",
    "        self.blink_on = !self.blink_on;",
    "    }",
    "}",
  }, "target keeps every surrounding line")
  eq(states(r), { "pending" }, "only the new hunk is live")
end)
