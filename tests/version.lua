local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")

test("version: the newest changelog entry matches baste.version", function()
  local version = require("baste").version
  assert(version:match("^%d+%.%d+%.%d+$"), "semantic version")
  local newest
  for _, line in ipairs(vim.fn.readfile(root .. "/CHANGELOG.md")) do
    newest = newest or line:match("^## %[(%d+%.%d+%.%d+)%]")
  end
  eq(newest, version, "newest changelog version")
end)

test("version: checkhealth reports it", function()
  vim.cmd("checkhealth baste")
  local buf = vim.api.nvim_get_current_buf()
  wait_for(function()
    return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n"):find("baste " .. require("baste").version, 1, true)
  end, "checkhealth to show the version")
end)
