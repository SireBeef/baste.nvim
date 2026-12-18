local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.rtp:prepend(root)

local function snapshot()
  local keymaps = {}
  for _, mode in ipairs({ "n", "x", "i", "o", "v", "s", "c", "t" }) do
    vim.list_extend(keymaps, vim.api.nvim_get_keymap(mode))
  end
  return {
    autocmds = #vim.api.nvim_get_autocmds({}),
    keymaps = #keymaps,
    buffer_keymaps = #vim.api.nvim_buf_get_keymap(0, "n"),
    highlight = vim.api.nvim_get_hl(0, { name = "BasteAdded" }),
  }
end

local function fail(msg)
  io.stderr:write(msg .. "\n")
  vim.cmd("cq!")
end

local function modules()
  local base = root .. "/lua/"
  local out = {}
  for _, file in ipairs(vim.fn.globpath(base, "**/*.lua", false, true)) do
    out[#out + 1] = (file:sub(#base + 1):gsub("%.lua$", ""):gsub("/init$", ""):gsub("/", "."))
  end
  table.sort(out)
  return out
end

local names = modules()
if #names < 15 then
  fail("module discovery found " .. #names)
end
local before = snapshot()
for _, name in ipairs(names) do
  local ok, err = pcall(require, name)
  if not ok then
    fail("require " .. name .. " failed: " .. tostring(err))
  end
end
local after = snapshot()
if not vim.deep_equal(before, after) then
  fail("requiring modules changed global state: " .. vim.inspect({ before = before, after = after }))
end

vim.cmd("runtime plugin/baste.lua")
if vim.fn.maparg("<leader>ba", "n") ~= "" then
  fail("keys mapped without setup")
end
if vim.fn.maparg("<Plug>(baste-ask)", "n") == "" then
  fail("<Plug> map missing without setup")
end

vim.cmd("Baste demo")
if not vim.wait(5000, function()
  return #vim.api.nvim_tabpage_list_wins(0) == 2
end, 20) then
  fail(":Baste demo without setup did not open the pane")
end
if vim.fn.maparg("<leader>ba", "n") ~= "" then
  fail("command mapped keys")
end
vim.cmd("qa!")
