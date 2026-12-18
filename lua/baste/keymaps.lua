local registry = require("baste.registry")

local M = {}

local MOTIONS = { "next_hunk", "prev_hunk", "next_file", "prev_file" }

local global = {}
local attached = {}

---@param keys baste.KeysConfig|false
function M.apply(keys)
  for _, m in ipairs(global) do
    pcall(vim.keymap.del, m[1], m[2])
  end
  global = {}
  if not keys then
    return
  end
  for _, spec in ipairs(registry.list) do
    local lhs = keys[spec.name]
    if lhs and not vim.tbl_contains(MOTIONS, spec.name) then
      vim.keymap.set(spec.modes, lhs, registry.plug(spec.name), { remap = true, desc = "baste: " .. spec.name })
      local modes = spec.modes
      if type(modes) == "string" then
        modes = { modes }
      end
      for _, mode in ipairs(modes) do
        global[#global + 1] = { mode, lhs }
      end
    end
  end
end

local function fallback(lhs, prev)
  return function()
    if prev.callback then
      return prev.callback()
    elseif prev.rhs and prev.rhs ~= "" then
      local rhs = prev.expr == 1 and vim.api.nvim_eval(prev.rhs) or prev.rhs
      vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(rhs, true, false, true), prev.noremap == 1 and "n" or "m", false)
    else
      pcall(vim.cmd.normal, { vim.v.count1 .. lhs, bang = true })
    end
  end
end

---@param buf integer
function M.detach(buf)
  for _, m in ipairs(attached[buf] or {}) do
    pcall(vim.keymap.del, "n", m.lhs, { buffer = buf })
    if m.prev.buffer == 1 then
      vim.api.nvim_buf_call(buf, function()
        vim.fn.mapset("n", false, m.prev)
      end)
    end
  end
  attached[buf] = nil
end

---@param buf integer
---@param keys baste.KeysConfig|false
function M.attach(buf, keys)
  if not (attached[buf] or keys) or (attached[buf] and attached[buf].keys == keys) then
    return
  end
  M.detach(buf)
  if not keys then
    return
  end
  local maps = { keys = keys }
  for _, name in ipairs(MOTIONS) do
    local lhs = keys[name]
    if lhs then
      local prev = vim.api.nvim_buf_call(buf, function()
        return vim.fn.maparg(lhs, "n", false, true)
      end)
      vim.keymap.set("n", lhs, function()
        if not require("baste.actions")[name]() then
          fallback(lhs, prev)()
        end
      end, { buffer = buf, desc = "baste: " .. lhs })
      maps[#maps + 1] = { lhs = lhs, prev = prev }
    end
  end
  attached[buf] = maps
end

return M
