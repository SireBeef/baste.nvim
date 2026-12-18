local buffers = require("baste.buffers")
local config = require("baste.config")
local keymaps = require("baste.keymaps")
local state = require("baste.state")

local M = {}

local GROUP = "baste"

local function group()
  return vim.api.nvim_create_augroup(GROUP, { clear = false })
end

local function events()
  return require("baste.events")
end

function M.setup()
  local g = vim.api.nvim_create_augroup(GROUP, { clear = true })
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    vim.b[b].baste_watched = nil
  end
  vim.api.nvim_create_autocmd({ "BufEnter", "WinEnter" }, {
    group = g,
    callback = function()
      if state.any() then
        events().on_enter()
      end
    end,
  })
  for _, cs in pairs(state.sets()) do
    for path in pairs(cs.files) do
      local buf = buffers.buf_of(path)
      if buf then
        M.watch(buf)
      end
    end
  end
end

---@param buf integer
function M.watch(buf)
  if vim.b[buf].baste_watched then
    return
  end
  vim.b[buf].baste_watched = true
  keymaps.attach(buf, config.get().keys)
  local g = group()
  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
    group = g,
    buffer = buf,
    callback = function()
      events().on_change(buf)
    end,
  })
  vim.api.nvim_create_autocmd("BufWritePost", {
    group = g,
    buffer = buf,
    callback = function()
      events().on_save(buf)
    end,
  })
  vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
    group = g,
    buffer = buf,
    callback = function()
      events().on_cursor(buf)
    end,
  })
end

function M.unwatch(buf)
  vim.api.nvim_clear_autocmds({ group = group(), buffer = buf })
  keymaps.detach(buf)
  vim.b[buf].baste_watched = nil
end

return M
