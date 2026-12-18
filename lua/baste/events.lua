local config = require("baste.config")
local session = require("baste.session")
local state = require("baste.state")
local view = require("baste.ui.view")

local M = {}

M.on_enter = view.enter

---@param buf integer
function M.on_change(buf)
  local cs, path = state.locate(buf)
  if not cs or not path then
    return
  end
  state.settle(cs, path)
  state.debounce(cs, "render", config.get().render_ms, function()
    view.refresh(cs, path)
  end)
  session.schedule_rewrite(cs, path)
end

---@param buf integer
function M.on_save(buf)
  local cs, path = state.locate(buf)
  if cs and path then
    state.settle(cs, path, true)
    view.refresh(cs, path)
  end
end

---@param buf integer
function M.on_cursor(buf)
  local cs, path = state.locate(buf)
  if cs and cs.results[path] then
    view.follow(cs, path)
  end
end

return M
