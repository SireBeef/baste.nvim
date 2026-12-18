local H = require("tests.helpers")
local baste = require("baste")
local config = require("baste.config")
local prompts = require("baste.prompts")
local pane = require("baste.ui.pane")

local A = { "local a = 1", "", "local function f()", "  return a", "end", "", "local function g()", "  return 2", "end", "", "return { f = f, g = g }" }
local B = { "local b = 1", "return b" }

test("claude: prompt asks for the edit format and carries project context", function()
  local p = prompts.build(config.defaults(), "ask", { kind = "ask", root = "/r", goal = "do it", cursor = 3, files = { { path = "a.lua", lines = A } } })
  assert(p:find("<<<<<<< FIND", 1, true) and p:find(">>>>>>> REPLACE", 1, true), "format")
  assert(p:find("Read, Grep and Glob", 1, true), "tools")
  assert(p:find("local function g()", 1, true), "file text")
end)

test("claude: ask applies edits across two files and the winbar names the second", function()
  local root = H.project({ ["a.lua"] = A, ["b.lua"] = B })
  local calls = H.stub({ "COMMENT: x\n" .. H.edit("a.lua", "  return a", "  return a + 1") .. H.edit("b.lua", "return b", "return b + 1") })
  baste.ask("bump both")
  H.wait_for_winbar("also: b.lua 1")
  assert(H.winbar():find("1 pending · 0 diverged · 0 done", 1, true), H.winbar())
  eq(calls[1].opts.cwd, root, "cwd at the git root")
  eq(calls[1].opts.tools, { "Read", "Grep", "Glob" }, "read-only tools")
end)

test("claude: a long comment is truncated in the winbar", function()
  H.project({ ["a.lua"] = A })
  local long = ("word "):rep(30)
  H.stub({ "COMMENT: " .. long .. "\n" .. H.edit("a.lua", "  return a", "  return a + 1") })
  baste.ask("go")
  H.wait_for_winbar("word word")
  assert(H.winbar():find("…", 1, true), H.winbar())
  assert(not H.winbar():find(long, 1, true), "comment was not truncated: " .. H.winbar())
end)

test("claude: ambiguous or missing find is reported, not guessed", function()
  H.project({ ["a.lua"] = { "x = 1", "x = 1", "y = 2" } })
  local seen = H.capture_notify()
  H.stub({ H.edit("a.lua", "x = 1", "x = 2") .. H.edit("a.lua", "nope", "z") })
  baste.ask("go")
  wait_for(function()
    return #seen > 0
  end, "warning")
  assert(seen[1].msg:find("more than once") and seen[1].msg:find("not found"), seen[1].msg)
  eq(pane.win(), nil, "nothing applied")
end)

test("claude regression: two consecutive asks on one file keep the surrounding code", function()
  H.project({ ["a.lua"] = A })
  local calls = H.stub({
    H.edit("a.lua", "local a = 1", "local a = 1\nlocal c = 2"),
    H.edit("a.lua", "  return 2", "  return 3"),
  })
  baste.ask("first")
  wait_for(pane.win, "first reply")
  baste.ask("second")
  local expected = vim.deepcopy(A)
  table.insert(expected, 2, "local c = 2")
  expected[9] = "  return 3"
  wait_for(function()
    return #calls == 2 and vim.deep_equal(H.pane_lines(), expected)
  end, "the pane to show both changes and every other line")
  assert(calls[2].prompt:find("local c = 2", 1, true), "second prompt includes the pending proposal")
end)

test("claude: a diverged hunk is rewritten after a pause, only that hunk", function()
  local _, buf = H.project({ ["a.lua"] = A })
  local calls = H.stub({
    H.edit("a.lua", "  return a", "  return a + 1") .. H.edit("a.lua", "  return 2", "  return 20"),
    "```lua\n  return a * 2\n  -- scaled\n```",
  })
  baste.ask("go")
  wait_for(pane.win, "reply")
  vim.api.nvim_buf_set_lines(buf, 3, 4, false, { "  return a * 2" })
  vim.api.nvim_exec_autocmds("TextChanged", { buffer = buf })
  wait_for(function()
    return #calls == 2
  end, "rewrite request")
  eq(calls[2].kind, "rewrite", "kind")
  eq(calls[2].opts.tools, {}, "no tools for the rewrite")
  eq(calls[2].opts.project, calls[1].opts.project, "same project conversation")
  assert(calls[2].prompt:find("  return a * 2", 1, true), "prompt has what was typed")
  wait_for(function()
    return H.pane_lines()[5] == "  -- scaled"
  end, "rewritten target")
  eq(H.pane_lines()[4], "  return a * 2", "rewritten line")
  eq(H.pane_lines()[9], "  return 20", "other hunk untouched")
  assert(not vim.wait(150, function()
    return #calls > 2
  end), "the rewrite was asked for again")
end)

test("claude: a rewrite reply for stale typing is dropped", function()
  local _, buf = H.project({ ["a.lua"] = A })
  local calls = H.stub({
    H.edit("a.lua", "  return a", "  return a + 1"),
    "```lua\n  return STALE\n```",
    "```lua\n  return fresh\n```",
  })
  baste.ask("go")
  wait_for(pane.win, "reply")
  vim.api.nvim_buf_set_lines(buf, 3, 4, false, { "  return x" })
  vim.api.nvim_exec_autocmds("TextChanged", { buffer = buf })
  wait_for(function()
    return #calls == 2
  end, "first rewrite request")
  vim.api.nvim_buf_set_lines(buf, 3, 4, false, { "  return xy" })
  vim.api.nvim_exec_autocmds("TextChanged", { buffer = buf })
  wait_for(function()
    return H.pane_lines()[4] == "  return fresh"
  end, "fresh rewrite wins")
  assert(not table.concat(H.pane_lines(), "\n"):find("STALE"), "stale reply dropped")
end)

test("claude: reset starts a new conversation and drops in-flight replies", function()
  H.project({ ["a.lua"] = A })
  H.stub({ H.edit("a.lua", "local a = 1", "local a = 2") })
  baste.ask("go")
  baste.reset()
  assert(not vim.wait(200, pane.win), "a dropped reply opened the pane")
end)

test("claude: reset kills the running request and frees the project queue", function()
  H.project({ ["a.lua"] = A })
  local reply = '{"result":"FILE: a.lua\\n<<<<<<< FIND\\nlocal a = 1\\n=======\\nlocal a = 2\\n>>>>>>> REPLACE\\n"}'
  local script = ('case "$2" in *SLOWGOAL*) sleep 30;; *) printf %%s \'%s\';; esac'):format(reply)
  baste.setup({ backend = { cmd = { "sh", "-c", script, "claude" } } })
  baste.ask("SLOWGOAL")
  baste.reset()
  baste.ask("FASTGOAL")
  wait_for(pane.win, "the second request to run without waiting for the first")
end)
