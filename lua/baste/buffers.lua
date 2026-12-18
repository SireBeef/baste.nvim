local M = {}

function M.norm(p)
  return vim.fs.normalize(vim.uv.fs_realpath(p) or p)
end

function M.root_of(buf)
  return M.norm(vim.fs.root(buf, ".git") or vim.fn.getcwd())
end

function M.path_of(buf)
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then
    return nil
  end
  return M.norm(vim.fn.fnamemodify(name, ":p"))
end

function M.buf_of(path)
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(b) and vim.bo[b].buftype == "" and M.path_of(b) == path then
      return b
    end
  end
end

function M.read(path)
  local buf = M.buf_of(path)
  if buf then
    return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  end
  if vim.fn.filereadable(path) == 1 then
    local lines = vim.fn.readfile(path)
    return #lines > 0 and lines or { "" }
  end
end

function M.rel(root, path)
  local prefix = root .. "/"
  return path:sub(1, #prefix) == prefix and path:sub(#prefix + 1) or path
end

function M.resolve(root, file)
  if vim.startswith(file, "/") then
    return M.norm(file)
  end
  return M.norm(root .. "/" .. file)
end

return M
