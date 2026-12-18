local config = require("baste.config")
local registry = require("baste.registry")

---@class baste.Module: baste.API
local M = {}

M.version = "0.0.1"

---@param opts? baste.UserConfig
function M.setup(opts)
  local cfg = config.setup(opts)
  require("baste.ui.highlights").setup(cfg.highlights)
  require("baste.autocmds").setup()
  require("baste.keymaps").apply(cfg.keys)
end

for _, spec in ipairs(registry.list) do
  M[spec.name] = function(...)
    if not config.is_set() then
      M.setup({ keys = false })
    end
    return require("baste.actions")[spec.name](...)
  end
end

---@param cmd table the arguments of the :Baste command
function M.command(cmd)
  local name = cmd.fargs[1] or "ask"
  local spec = registry.command(name)
  if not spec then
    vim.notify("baste: unknown action " .. name, vim.log.levels.ERROR)
    return
  end
  return M[name](spec.args and spec.args(cmd))
end

return M
