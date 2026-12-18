local autocmds = require("baste.autocmds")
local buffers = require("baste.buffers")
local claude = require("baste.backend.claude")
local config = require("baste.config")
local core = require("baste.core")
local edits = require("baste.edits")
local prompts = require("baste.prompts")
local state = require("baste.state")
local view = require("baste.ui.view")

local M = {}

local function failure_note(prefix, err, width)
  return prefix .. vim.split(err, "\n", { plain = true })[1]:sub(1, width)
end

local function send(cs, kind, prompt, on_reply, meta)
  local backend = config.get().backend
  local opts = {
    cwd = cs.root,
    tools = kind ~= "rewrite" and backend.explore and backend.tools or {},
    project = claude.project(cs.root),
  }
  local handle = vim.tbl_extend("force", meta or {}, { kind = kind })
  cs.jobs[handle] = true
  local request = backend.request or claude.request
  handle.job = request(backend.cmd, prompt, opts, function(reply, err)
    if cs.jobs[handle] then
      cs.jobs[handle] = nil
      on_reply(reply, err)
    end
  end, kind)
  view.repaint_winbar(cs)
  return handle
end

local function cancel(cs, handle)
  cs.jobs[handle] = nil
  pcall(handle.job.kill, handle.job, 15)
end

---@param cs baste.ChangeSet
function M.cancel_all(cs)
  for handle in pairs(cs.jobs) do
    cancel(cs, handle)
  end
end

---@param cs baste.ChangeSet
---@param reply string
function M.apply_reply(cs, reply)
  local parsed = edits.parse(reply)
  if parsed.done then
    cs.status = "nothing to change"
    view.repaint_winbar(cs)
    return
  end
  cs.comment = parsed.comment
  for _, e in ipairs(parsed.edits) do
    e.file = buffers.resolve(cs.root, e.file)
  end
  local applied, errors = core.add_edits(cs, parsed.edits, buffers.read)
  vim.list_extend(errors, parsed.errors)
  cs.status = ("%d edit%s applied"):format(applied, applied == 1 and "" or "s")
    .. (#errors > 0 and (", %d skipped"):format(#errors) or "")
  if #errors > 0 then
    vim.notify("baste: " .. table.concat(errors, "\n"), vim.log.levels.WARN)
  end
  cs.asked = {}
  for _, p in ipairs(cs.order) do
    local buf = buffers.buf_of(p)
    if buf then
      autocmds.watch(buf)
    end
    state.settle(cs, p)
    view.refresh(cs, p)
  end
  view.enter()
end

---@param cs baste.ChangeSet
---@param kind "ask"|"next"|"check"
---@param ctx table
function M.propose(cs, kind, ctx)
  local prompt = prompts.build(config.get(), kind, ctx)
  cs.status = nil
  send(cs, kind, prompt, function(reply, err)
    if err then
      cs.status = failure_note("failed: ", err, 60)
      view.repaint_winbar(cs)
      return
    end
    M.apply_reply(cs, reply)
  end)
end

local function live_rewrite(cs)
  for handle in pairs(cs.jobs) do
    if handle.kind == "rewrite" then
      return handle
    end
  end
end

---@return table? wanted the first diverged hunk not yet asked about
---@return table<string, true> current signatures of every diverged hunk
local function diverged_hunks(cs, path, r)
  local wanted
  local current = {}
  for _, h in ipairs(r.hunks) do
    if h.state == "diverged" then
      local ours_sig = table.concat(h.ours, "\n")
      local sig = h.base_start .. "@" .. ours_sig
      current[sig] = true
      if not wanted and not cs.asked[path .. "\0" .. sig] then
        wanted = { hunk = h, sig = sig, ours_sig = ours_sig }
      end
    end
  end
  return wanted, current
end

local function rewrite_status(err, lines, applied)
  if err then
    return failure_note("rewrite failed: ", err, 50)
  elseif not lines then
    return "rewrite unreadable"
  elseif applied then
    return "target rewritten"
  end
end

---@param cs baste.ChangeSet
---@param path string
function M.run_rewrites(cs, path)
  if state.get(cs.root) ~= cs then
    return
  end
  local r = view.refresh(cs, path)
  if not r then
    return
  end
  local wanted, current = diverged_hunks(cs, path, r)
  local live = live_rewrite(cs)
  if live and not current[live.sig] then
    cancel(cs, live)
    view.repaint_winbar(cs)
    live = nil
  end
  if not wanted or live then
    return
  end
  local h = wanted.hunk
  cs.asked[path .. "\0" .. wanted.sig] = true
  local prompt = prompts.build(config.get(), "rewrite", {
    root = cs.root,
    path = buffers.rel(cs.root, path),
    filetype = vim.filetype.match({ filename = path }) or "",
    goal = cs.goal or "improve the code",
    before = vim.list_slice(r.lines, math.max(1, h.row_start - 4), h.row_start - 1),
    after = vim.list_slice(r.lines, h.row_start + h.row_count, h.row_start + h.row_count + 3),
    ours = h.ours,
    target = h.target,
  })
  send(cs, "rewrite", prompt, function(reply, err)
    local lines = not err and edits.parse_block(reply)
    local fc = cs.files[path]
    local applied = lines and fc and core.rewrite_hunk(fc, buffers.read(path) or {}, h.key, wanted.ours_sig, lines)
    cs.status = rewrite_status(err, lines, applied)
    state.settle(cs, path)
    view.refresh(cs, path)
    vim.schedule(function()
      M.run_rewrites(cs, path)
    end)
  end, { sig = wanted.sig })
end

---@param cs baste.ChangeSet
---@param path string
function M.schedule_rewrite(cs, path)
  local opts = config.get().rewrite
  if opts.enabled then
    state.debounce(cs, "rewrite", opts.delay_ms, function()
      M.run_rewrites(cs, path)
    end)
  end
end

return M
