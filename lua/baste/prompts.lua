local M = {}

M.defaults = {
  intro = "An engineer is writing code by hand. You never edit files: you propose edits, they read them in a side pane as a live diff and type the changes themselves.",
  explore = table.concat({
    "You are running in the project root, {root}. You can only read: {tools}.",
    "Before answering, read what the code relates to (imports, callers, types, the project's CLAUDE.md or README)",
    "so your answer fits the real project, including any other files that must change with it.",
  }, " "),
  format = table.concat({
    "Reply in exactly this format and nothing else. First one line: COMMENT: <what the change is, briefly>.",
    "Then one or more edit blocks:",
    "FILE: <path relative to the project root>",
    "<<<<<<< FIND",
    "<existing text copied verbatim, with enough surrounding lines to match exactly once in that file>",
    "=======",
    "<the text to put in its place>",
    ">>>>>>> REPLACE",
    "Several blocks may follow one FILE: line, and edits may span several files.",
    "Never rewrite a whole file: keep each FIND as small as stays unique.",
    "Each FIND is matched against the file text shown to you below, which already includes the pending proposal.",
    "Reply with just DONE if nothing needs to change.",
  }, "\n"),
  ask = table.concat({
    "{intro}",
    "{explore}",
    "Make the change they ask for, as small edits that fit the project.",
    "{format}",
    "",
    "Goal: {goal}",
    "Their cursor is on line {cursor} of {path}.",
    "",
    "{files}",
  }, "\n"),
  next = table.concat({
    "{intro}",
    "{explore}",
    "Propose the NEXT step toward their goal, as small edits. Do not repeat what is already proposed or done.",
    "{format}",
    "",
    "Goal: {goal}",
    "Their cursor is on line {cursor} of {path}.",
    "",
    "{files}",
  }, "\n"),
  check = table.concat({
    "{intro}",
    "{explore}",
    "Improve the code at lines {first} to {last} of {path}: fix bugs, simplify, fit project conventions.",
    "Keep their names and structure where they are fine. Change only what is worth changing.",
    "{format}",
    "",
    "The code to improve:",
    "<<<",
    "{code}",
    ">>>",
    "",
    "{files}",
  }, "\n"),
  rewrite = table.concat({
    "{intro}",
    "Your proposal for one spot in a file no longer fits: they typed something different there.",
    "Rewrite ONLY that spot so it builds on what they typed (keep their choices unless wrong) and still reaches the goal.",
    "You have no tools: do not read files, answer from what is below. Reply with exactly one fenced code block holding",
    "the complete replacement for the spot, no prose. Do not include the surrounding lines.",
    "",
    "File: {path}",
    "Filetype: {filetype}",
    "Goal: {goal}",
    "",
    "Lines just before the spot:",
    "<<<",
    "{before}",
    ">>>",
    "What they typed there:",
    "<<<",
    "{ours}",
    ">>>",
    "Your proposal for it:",
    "<<<",
    "{target}",
    ">>>",
    "Lines just after the spot:",
    "<<<",
    "{after}",
    ">>>",
  }, "\n"),
}

local function expand(template, vars)
  return (template:gsub("{(%w+)}", function(key)
    local value = vars[key]
    if value ~= nil then
      return tostring(value)
    end
  end))
end

local function natural_join(items)
  if #items <= 1 then
    return table.concat(items, "")
  end
  return table.concat(vim.list_slice(items, 1, #items - 1), ", ") .. " and " .. items[#items]
end

local function window(lines, around, limit)
  if #lines <= limit then
    return lines, 1
  end
  local first = math.max(1, math.min(around - limit / 2, #lines - limit + 1))
  return vim.list_slice(lines, first, first + limit - 1), first
end

local function file_blocks(files, around, limit)
  local out = {}
  for i, f in ipairs(files) do
    local shown, first = window(f.lines, i == 1 and around or 1, limit)
    out[#out + 1] = ("FILE %s%s (current text, from line %d):"):format(f.path, i == 1 and " [open in their editor]" or "", first)
    out[#out + 1] = "<<<"
    out[#out + 1] = table.concat(shown, "\n")
    out[#out + 1] = ">>>"
    out[#out + 1] = ""
  end
  return table.concat(out, "\n")
end

local function lines_of(value)
  return type(value) == "table" and table.concat(value, "\n") or value
end

local function variables(cfg, ctx)
  local files = ctx.files or {}
  local vars = {
    root = ctx.root,
    goal = ctx.goal,
    cursor = ctx.cursor,
    path = ctx.path or (files[1] and files[1].path),
    first = ctx.first,
    last = ctx.last,
    filetype = ctx.filetype,
    tools = natural_join(cfg.backend.tools),
    files = file_blocks(files, ctx.first or ctx.cursor or 1, cfg.backend.context_lines),
    code = lines_of(ctx.code),
    before = lines_of(ctx.before),
    after = lines_of(ctx.after),
    ours = lines_of(ctx.ours),
    target = lines_of(ctx.target),
  }
  return vars
end

local function resolve(cfg, name, ctx)
  local value = cfg.prompts[name] or M.defaults[name]
  if type(value) == "function" then
    return value(ctx)
  end
  return value
end

---@param cfg baste.Config
---@param name "ask"|"next"|"check"|"rewrite"
---@param ctx table
---@return string
function M.build(cfg, name, ctx)
  local vars = variables(cfg, ctx)
  local call_ctx = vim.tbl_extend("force", ctx, { vars = vars, name = name })
  for _, part in ipairs({ "intro", "explore", "format" }) do
    local text = resolve(cfg, part, call_ctx)
    vars[part] = expand(text, vars)
  end
  if not cfg.backend.explore or name == "rewrite" then
    vars.explore = ""
  end
  local text = resolve(cfg, name, call_ctx)
  if vars.explore == "" then
    text = text:gsub("{explore}\n?", "")
  end
  return expand(text, vars)
end

return M
