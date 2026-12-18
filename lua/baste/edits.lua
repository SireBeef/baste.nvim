local M = {}

function M.parse(text)
  local out = { edits = {}, errors = {}, comment = nil, done = false }
  local state, file = "idle", nil
  local find, replace = {}, {}
  local lines = vim.split((text or ""):gsub("\r", ""), "\n", { plain = true })
  if vim.trim(text or "") == "DONE" then
    out.done = true
    return out
  end
  for _, line in ipairs(lines) do
    if state == "idle" then
      local path = line:match("^FILE:%s*(.-)%s*$")
      local comment = line:match("^COMMENT:%s*(.-)%s*$")
      if path then
        file = path:gsub("^`(.*)`$", "%1")
      elseif line == "<<<<<<< FIND" then
        if file then
          state, find, replace = "find", {}, {}
        else
          out.errors[#out.errors + 1] = "edit block without a FILE: line"
        end
      elseif comment then
        out.comment = comment
      end
    elseif state == "find" then
      if line == "=======" then
        state = "replace"
      else
        find[#find + 1] = line
      end
    else
      if line == ">>>>>>> REPLACE" then
        local f = table.concat(find, "\n")
        if f == "" then
          out.errors[#out.errors + 1] = file .. ": empty FIND"
        else
          out.edits[#out.edits + 1] = { file = file, find = f, replace = table.concat(replace, "\n") }
        end
        state = "idle"
      else
        replace[#replace + 1] = line
      end
    end
  end
  if state ~= "idle" then
    out.errors[#out.errors + 1] = "unterminated edit block"
  end
  return out
end

function M.parse_block(text)
  local code = (text or ""):match("```[^\n]*\n(.-)\n?```")
  if not code then
    return nil
  end
  return vim.split((code:gsub("%s+$", "")), "\n", { plain = true })
end

return M
