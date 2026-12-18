local M = {}

function M.decode(stdout)
  local ok, data = pcall(vim.json.decode, stdout or "")
  if not ok or type(data) ~= "table" or type(data.result) ~= "string" then
    return nil, "unreadable reply from claude"
  end
  if data.is_error then
    return nil, data.result, data.session_id
  end
  return data.result, nil, data.session_id
end

local projects = {}

function M.project(root)
  projects[root] = projects[root] or { running = false, queue = {} }
  return projects[root]
end

function M.reset(root)
  local p = M.project(root)
  p.id = nil
end

local function argv_for(cmd, prompt, opts, resume)
  local argv = vim.list_extend(vim.deepcopy(cmd), { "-p", prompt, "--output-format", "json" })
  vim.list_extend(argv, { "--tools", table.concat(opts.tools, ",") })
  if #opts.tools > 0 then
    vim.list_extend(argv, { "--allowedTools", table.concat(opts.tools, ",") })
  end
  if not opts.project then
    argv[#argv + 1] = "--no-session-persistence"
  elseif resume then
    vim.list_extend(argv, { "--resume", resume })
  end
  return argv
end

function M.request(cmd, prompt, opts, on_done)
  local project = opts.project
  local job = { cancelled = false }
  local proc

  local function release()
    if not project then
      return
    end
    project.running = false
    local nxt = table.remove(project.queue, 1)
    if nxt then
      nxt()
    end
  end

  local function finish(result, err)
    release()
    on_done(result, err)
  end

  local exec
  local function handle_out(out, resume, retried)
    if job.cancelled then
      return release()
    end
    local result, decode_err, sid = M.decode(out.stdout)
    if result and out.code == 0 then
      if project and sid then
        project.id = sid
      end
      return finish(result)
    end
    if resume and not retried then
      if project.id == resume then
        project.id = nil
      end
      return exec(nil, true)
    end
    finish(nil, vim.trim(out.stderr or "") ~= "" and vim.trim(out.stderr) or decode_err or "claude failed")
  end

  function exec(resume, retried)
    local ok, handle = pcall(vim.system, argv_for(cmd, prompt, opts, resume), { text = true, cwd = opts.cwd }, function(out)
      vim.schedule(function()
        handle_out(out, resume, retried)
      end)
    end)
    if ok then
      proc = handle
    else
      vim.schedule(function()
        finish(nil, tostring(handle))
      end)
    end
  end

  local function begin()
    if project then
      project.running = true
    end
    exec(project and project.id)
  end

  function job.kill(_, signal)
    job.cancelled = true
    if proc then
      pcall(proc.kill, proc, signal)
    elseif project then
      for i, fn in ipairs(project.queue) do
        if fn == begin then
          table.remove(project.queue, i)
          break
        end
      end
    end
  end

  if project and project.running then
    project.queue[#project.queue + 1] = begin
  else
    begin()
  end
  return job
end

return M
