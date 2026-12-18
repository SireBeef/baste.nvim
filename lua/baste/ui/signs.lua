local core = require("baste.core")

local M = {}

M.ns = vim.api.nvim_create_namespace("baste_signs")

local HL = {
  pending = "BasteSignPending",
  diverged = "BasteSignDiverged",
  done = "BasteSignDone",
}

function M.clear(buf)
  vim.api.nvim_buf_clear_namespace(buf, M.ns, 0, -1)
end

---@param signs baste.SignsConfig|false
function M.paint(buf, r, signs)
  M.clear(buf)
  if not signs then
    return
  end
  local n = vim.api.nvim_buf_line_count(buf)
  for _, h in ipairs(r.hunks) do
    vim.api.nvim_buf_set_extmark(buf, M.ns, core.anchor(h, n) - 1, 0, { sign_text = signs[h.state], sign_hl_group = HL[h.state] })
  end
end

return M
