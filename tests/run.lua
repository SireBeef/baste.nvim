local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.rtp:prepend(root)
package.path = root .. "/?.lua;" .. package.path
vim.cmd("runtime plugin/baste.lua")

local helpers = require("tests.helpers")
local baste = require("baste")

local failures, passed = 0, 0

function _G.test(name, fn)
  vim.cmd("highlight clear")
  baste.setup({ keys = false, rewrite = { delay_ms = 100000 } })
  local ok, err = pcall(fn)
  helpers.cleanup()
  if ok then
    passed = passed + 1
    print("ok   " .. name)
  else
    failures = failures + 1
    print("FAIL " .. name .. ": " .. tostring(err))
  end
end

function _G.eq(actual, expected, what)
  if not vim.deep_equal(actual, expected) then
    error(("%s: expected %s, got %s"):format(what or "value", vim.inspect(expected), vim.inspect(actual)), 2)
  end
end

function _G.wait_for(pred, what)
  if not vim.wait(5000, pred, 20) then
    error("timed out waiting for " .. what, 2)
  end
end

for _, name in ipairs({ "core", "pane", "changeset", "lifecycle", "demo", "claude", "config", "version" }) do
  dofile(root .. "/tests/" .. name .. ".lua")
end

print(("\n%d passed, %d failed"):format(passed, failures))
vim.cmd(failures == 0 and "qa!" or "cq!")
