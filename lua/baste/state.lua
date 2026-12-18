local buffers = require("baste.buffers")
local config = require("baste.config")
local core = require("baste.core")

local M = {}

---@class baste.Job
---@field kind string
---@field job { kill: fun(self, signal?: integer) }
---@field sig? string

---@class baste.ChangeSet
---@field root string
---@field files table<string, table>
---@field order string[]
---@field results table<string, table>
---@field goal? string
---@field comment? string
---@field status? string
---@field jobs table<baste.Job, true>
---@field asked table<string, true>
---@field timers { render: uv.uv_timer_t, rewrite: uv.uv_timer_t }

local sets = {}

---@param root string
---@return baste.ChangeSet
function M.new(root)
  return {
    root = root,
    files = {},
    order = {},
    results = {},
    jobs = {},
    asked = {},
    timers = { render = vim.uv.new_timer(), rewrite = vim.uv.new_timer() },
  }
end

function M.any()
  return next(sets) ~= nil
end

function M.sets()
  return sets
end

function M.set_for(buf)
  return sets[buffers.root_of(buf)]
end

---@param root string
---@return baste.ChangeSet?
function M.get(root)
  return sets[root]
end

---@param root string
---@return baste.ChangeSet
function M.ensure(root)
  sets[root] = sets[root] or M.new(root)
  return sets[root]
end

function M.remove(root)
  local cs = sets[root]
  sets[root] = nil
  return cs
end

---@param buf? integer
---@return baste.ChangeSet? cs
---@return string? path
function M.locate(buf)
  if not next(sets) or not buf or not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "" then
    return
  end
  local path = buffers.path_of(buf)
  local cs = path and sets[buffers.root_of(buf)]
  if cs and cs.files[path] then
    return cs, path
  end
end

---@param cs baste.ChangeSet
---@param name "render"|"rewrite"
function M.debounce(cs, name, ms, fn)
  local timer = cs.timers[name]
  timer:stop()
  timer:start(ms, 0, vim.schedule_wrap(fn))
end

---@param cs baste.ChangeSet
---@param path string
---@param saved? boolean the file was just written
function M.settle(cs, path, saved)
  local lines = buffers.read(path)
  local fc = cs.files[path]
  if not (lines and fc) then
    return
  end
  if saved or config.get().done == "immediately" then
    core.mark_saved(fc, lines)
  else
    core.prune_saved(fc, lines)
  end
end

function M.live_count(cs, path)
  local lines = buffers.read(path)
  return lines and core.live(core.render(cs.files[path], lines)) or 0
end

function M.live_files(cs)
  local out = {}
  for _, p in ipairs(cs.order) do
    if M.live_count(cs, p) > 0 then
      out[#out + 1] = p
    end
  end
  return out
end

---@param cs baste.ChangeSet
---@return string? what the pane's winbar says is happening, or the last outcome
function M.status(cs)
  local rewriting
  for handle in pairs(cs.jobs) do
    if handle.kind ~= "rewrite" then
      return "exploring…"
    end
    rewriting = true
  end
  return rewriting and "rewriting…" or cs.status
end

return M
