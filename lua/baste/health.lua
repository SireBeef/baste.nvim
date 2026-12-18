local config = require("baste.config")

local M = {}

local function neovim()
  if vim.fn.has("nvim-0.11") == 1 then
    vim.health.ok("Neovim " .. tostring(vim.version()))
  else
    vim.health.error("Neovim 0.11 or newer is required", "Upgrade Neovim")
  end
end

local function claude(cmd)
  local exe = cmd[1]
  if vim.fn.executable(exe) ~= 1 then
    vim.health.error(("`%s` is not executable"):format(exe), "Install Claude Code or set backend.cmd")
    return
  end
  local argv = vim.list_extend(vim.deepcopy(cmd), { "--version" })
  local ok, out = pcall(function()
    return vim.system(argv, { text = true }):wait(10000)
  end)
  if not ok or out.code ~= 0 then
    vim.health.error(("`%s` did not run: %s"):format(table.concat(argv, " "), ok and vim.trim(out.stderr or "") or tostring(out)))
    return
  end
  vim.health.ok(("`%s` runs: %s"):format(exe, vim.trim(out.stdout)))
end

local function options(opts)
  local warnings = {}
  local ok, cfg = pcall(config.build, opts, function(msg)
    warnings[#warnings + 1] = msg
  end)
  if not ok then
    vim.health.error("Invalid options: " .. tostring(cfg))
    return nil
  end
  if not config.is_set() then
    vim.health.info("setup() has not been called, using the defaults")
  end
  vim.health.ok("Options are valid")
  for _, w in ipairs(warnings) do
    vim.health.warn(w)
  end
  return cfg
end

function M.check()
  vim.health.start("baste")
  vim.health.info("baste " .. require("baste").version)
  neovim()
  local cfg = options(config.user())
  claude(cfg and cfg.backend.cmd or config.defaults().backend.cmd)
end

return M
