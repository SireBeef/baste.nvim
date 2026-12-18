local M = {}

local function rest(args)
  return table.concat(vim.list_slice(args.fargs, 2), " ")
end

local function selection(args)
  if args.range > 0 then
    return { first = args.line1, last = args.line2 }
  end
end

---@class baste.ActionSpec
---@field name string
---@field params string parameter list of the public function, as LuaCATS
---@field doc string one-line description
---@field modes string|string[] modes of the <Plug> map
---@field command? boolean reachable as :Baste {name}
---@field args? fun(cmd: table): any turns :Baste arguments into the action's argument

---@type baste.ActionSpec[]
M.list = {
  { name = "ask", params = "goal?: string", doc = "Ask Claude for a change. Prompts for the goal when omitted.", modes = "n", command = true, args = rest },
  { name = "check", params = "range?: { first: integer, last: integer }", doc = "Improve the selection or the function under the cursor.", modes = { "n", "x" }, command = true, args = selection },
  { name = "next", params = "", doc = "Ask for the next step toward the current goal.", modes = "n", command = true },
  { name = "files", params = "", doc = "Pick a file from the change set.", modes = "n", command = true },
  { name = "sync", params = "", doc = "Redraw the pane now.", modes = "n", command = true },
  { name = "close", params = "", doc = "Close the change set and the pane.", modes = "n", command = true },
  { name = "reset", params = "", doc = "Start a fresh Claude conversation for the project.", modes = "n", command = true },
  { name = "demo", params = "", doc = "Open the offline two-file walk-through.", modes = "n", command = true },
  { name = "next_hunk", params = "", doc = "Jump to the next hunk.", modes = "n" },
  { name = "prev_hunk", params = "", doc = "Jump to the previous hunk.", modes = "n" },
  { name = "next_file", params = "", doc = "Jump to the next file of the change set.", modes = "n" },
  { name = "prev_file", params = "", doc = "Jump to the previous file of the change set.", modes = "n" },
}

---@param name string
---@return string
function M.plug(name)
  return ("<Plug>(baste-%s)"):format((name:gsub("_", "-")))
end

---@return string[]
function M.commands()
  local out = {}
  for _, spec in ipairs(M.list) do
    if spec.command then
      out[#out + 1] = spec.name
    end
  end
  return out
end

---@param name string
---@return baste.ActionSpec?
function M.command(name)
  for _, spec in ipairs(M.list) do
    if spec.command and spec.name == name then
      return spec
    end
  end
end

return M
