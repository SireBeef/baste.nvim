local M = {}

local function field(key, default, ty, doc, extra)
  return vim.tbl_extend("force", { key = key, default = default, ty = ty, doc = doc }, extra or {})
end

local function group(key, fields, allow_false)
  return { key = key, fields = fields, allow_false = allow_false }
end

local PROMPT = "string|function"
local PROMPT_TYPE = "baste.Prompt"

M.schema = {
  group("backend", {
    field("cmd", { "claude" }, "table", "Command that starts Claude Code. The prompt and flags are appended to it.", { each = "string", nonempty = true, as = "string[]" }),
    field("tools", { "Read", "Grep", "Glob" }, "table", "Read-only tools Claude may use while exploring the project.", { each = "string", as = "string[]" }),
    field("explore", true, "boolean", "Let Claude read the project with `tools` before it proposes edits."),
    field("context_lines", 400, "number", "Most lines of each file sent in a prompt, centred on the cursor.", { min = 1, as = "integer" }),
    field("request", nil, "function", "Replace the Claude call. Receives cmd, prompt, opts, on_done and kind, and returns a job with a kill method.", {
      as = "fun(cmd: string[], prompt: string, opts: table, on_done: fun(reply?: string, err?: string), kind: string): table",
    }),
  }),
  group("prompts", {
    field("intro", nil, PROMPT, "Opening paragraph shared by every prompt.", { as = PROMPT_TYPE }),
    field("explore", nil, PROMPT, "Paragraph that tells Claude to read the project first. Dropped when backend.explore is false.", { as = PROMPT_TYPE }),
    field("format", nil, PROMPT, "The edit-block format Claude must reply in.", { as = PROMPT_TYPE }),
    field("ask", nil, PROMPT, "Whole prompt for an ask.", { as = PROMPT_TYPE }),
    field("next", nil, PROMPT, "Whole prompt for the next step toward the goal.", { as = PROMPT_TYPE }),
    field("check", nil, PROMPT, "Whole prompt for improving a selection or function.", { as = PROMPT_TYPE }),
    field("rewrite", nil, PROMPT, "Whole prompt for rewriting one diverged hunk.", { as = PROMPT_TYPE }),
  }),
  group("pane", {
    field("position", "right", "string", "Where the pane opens next to the current window.", { enum = { "right", "left", "bottom" } }),
    field("size", 0.45, "number", "Fraction of the screen width (height for bottom) when 1 or less, otherwise columns (rows).", { min = 0, exclusive = true }),
    field("follow_cursor", true, "boolean", "Scroll the pane to the row that matches your cursor line."),
    field("indicators", true, "boolean", "Show how many changes wait above and below the pane view."),
  }),
  group("rewrite", {
    field("enabled", true, "boolean", "Ask Claude to rewrite a hunk's target after you diverge from it and pause."),
    field("delay_ms", 1500, "number", "Pause in milliseconds before a diverged hunk is rewritten.", { min = 0, as = "integer" }),
  }),
  field("render_ms", 100, "number", "Debounce in milliseconds between typing and the pane redraw.", { min = 0, as = "integer" }),
  field("done", "until_save", "string", "When a hunk you matched disappears: on save, or at once.", { enum = { "until_save", "immediately" } }),
  group("signs", {
    field("pending", "▸", "string", "Sign for a hunk you have not touched. Set signs = false for none."),
    field("diverged", "≠", "string", "Sign for a hunk where you went your own way."),
    field("done", "✓", "string", "Sign for a hunk that matches the target."),
  }, true),
  field("highlights", {}, "table", "Highlight attributes by group name. They are merged over the theme-derived defaults and survive :colorscheme.", {
    each = "table",
    as = "table<string, vim.api.keyset.highlight>",
  }),
  group("keys", {
    field("ask", "<leader>ba", "string|false", "Ask for a change."),
    field("check", "<leader>bc", "string|false", "Improve the function under the cursor or the selection (normal and visual)."),
    field("next", "<leader>bn", "string|false", "Next step toward the current goal."),
    field("files", "<leader>bf", "string|false", "Pick a file from the change set."),
    field("sync", "<leader>bs", "string|false", "Redraw the pane now."),
    field("close", "<leader>bq", "string|false", "Close the change set and the pane."),
    field("next_hunk", "]c", "string|false", "Next hunk that is not done. Buffer-local, chained to your own mapping."),
    field("prev_hunk", "[c", "string|false", "Previous hunk that is not done."),
    field("next_file", "]f", "string|false", "Next file with pending changes. Buffer-local, chained to your own mapping."),
    field("prev_file", "[f", "string|false", "Previous file with pending changes."),
  }, true),
}

local function type_ok(value, ty)
  for name in ty:gmatch("[^|]+") do
    if name == "false" then
      if value == false then
        return true
      end
    elseif type(value) == name then
      return true
    end
  end
  return false
end

local function check_field(path, value, spec)
  if spec.ty:find("false", 1, true) then
    vim.validate(path, value, function(v)
      return type_ok(v, spec.ty)
    end, (spec.ty:gsub("|", " or ")))
  else
    vim.validate(path, value, vim.split(spec.ty, "|", { plain = true }))
  end
  if spec.enum then
    vim.validate(path, value, function(v)
      return vim.tbl_contains(spec.enum, v)
    end, "one of " .. table.concat(spec.enum, ", "))
  end
  if spec.min then
    vim.validate(path, value, function(v)
      return v > spec.min or (v == spec.min and not spec.exclusive)
    end, ("a number %s %s"):format(spec.exclusive and ">" or ">=", spec.min))
  end
  if spec.nonempty and #value == 0 then
    error(("%s: expected a non-empty list"):format(path), 0)
  end
  if spec.each then
    for k, v in pairs(value) do
      check_field(("%s.%s"):format(path, k), v, { ty = spec.each })
    end
  end
end

local function join(path, key)
  return path == "" and key or path .. "." .. key
end

local build_entries

local function build_group(spec, user, path, warn)
  if user == false and spec.allow_false then
    return false
  end
  if user ~= nil and type(user) ~= "table" then
    error(("%s: expected table%s, got %s"):format(path, spec.allow_false and " or false" or "", type(user)), 0)
  end
  return build_entries(spec.fields, user or {}, path, warn)
end

function build_entries(entries, user, path, warn)
  local out, known = {}, {}
  for _, entry in ipairs(entries) do
    known[entry.key] = true
    local entry_path = join(path, entry.key)
    local value = user[entry.key]
    if entry.fields then
      out[entry.key] = build_group(entry, value, entry_path, warn)
    elseif value ~= nil then
      check_field(entry_path, value, entry)
      out[entry.key] = vim.deepcopy(value)
    else
      out[entry.key] = vim.deepcopy(entry.default)
    end
  end
  for key in pairs(user) do
    if not known[key] then
      warn(("unknown option '%s'"):format(join(path, tostring(key))))
    end
  end
  return out
end

local function default_warn(msg)
  vim.notify("baste: " .. msg, vim.log.levels.WARN)
end

---@param user? baste.UserConfig
---@param warn? fun(msg: string)
---@return baste.Config
function M.build(user, warn)
  if user ~= nil and type(user) ~= "table" then
    error(("opts: expected table, got %s"):format(type(user)), 0)
  end
  return build_entries(M.schema, user or {}, "", warn or default_warn)
end

---@return baste.Config
function M.defaults()
  return M.build({}, function() end)
end

local built, given

---@param user? baste.UserConfig
---@return baste.Config
function M.setup(user)
  built = M.build(user)
  given = user or {}
  return built
end

function M.is_set()
  return built ~= nil
end

---@return baste.Config
function M.get()
  return built or M.defaults()
end

---@return baste.UserConfig? the options last passed to setup
function M.user()
  return given
end

return M
