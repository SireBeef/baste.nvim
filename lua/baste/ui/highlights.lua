local M = {}

local GROUP = "baste_colors"

local function fg_of(names)
  for _, name in ipairs(names) do
    local fg = vim.api.nvim_get_hl(0, { name = name, link = false }).fg
    if fg then
      return fg
    end
  end
end

local function themed()
  local added = fg_of({ "Added", "DiagnosticOk" })
  local changed = fg_of({ "Changed", "DiagnosticInfo" })
  local removed = fg_of({ "Removed", "DiagnosticError" })
  local diverged = fg_of({ "DiagnosticWarn", "WarningMsg" })
  return {
    BasteAdded = { fg = added },
    BasteChanged = { fg = changed },
    BasteChangedWord = { fg = changed, bold = true, underline = true },
    BasteRemoved = { fg = removed, strikethrough = true },
    BasteDiverged = { fg = diverged },
    BasteDivergedWord = { fg = diverged, bold = true, underline = true },
    BasteDone = { link = "Comment" },
    BasteIndicator = { fg = fg_of({ "DiagnosticInfo", "Special" }), bold = true },
    BasteSignPending = { fg = changed },
    BasteSignDiverged = { fg = diverged },
    BasteSignDone = { link = "Comment" },
  }
end

function M.names()
  local names = vim.tbl_keys(themed())
  table.sort(names)
  return names
end

---@param overrides table<string, vim.api.keyset.highlight>
function M.define(overrides)
  for name, attrs in pairs(themed()) do
    vim.api.nvim_set_hl(0, name, vim.tbl_extend("force", attrs, { default = true }))
  end
  for name, attrs in pairs(overrides) do
    vim.api.nvim_set_hl(0, name, attrs)
  end
end

---@param overrides table<string, vim.api.keyset.highlight>
function M.setup(overrides)
  M.define(overrides)
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup(GROUP, { clear = true }),
    callback = function()
      M.define(overrides)
    end,
  })
end

return M
