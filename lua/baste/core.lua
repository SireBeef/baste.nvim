local M = {}

local function join(lines)
  return #lines == 0 and "" or table.concat(lines, "\n") .. "\n"
end

local function slice(t, first0, count)
  return vim.list_slice(t, first0 + 1, first0 + count)
end

function M.diff(a, b)
  local editor = vim --[[@as table]]
  local impl = (vim.text and vim.text.diff) or editor.diff
  local out = {}
  local hunks = impl(join(a), join(b), { result_type = "indices", algorithm = "histogram" }) --[[@as integer[][] ]]
  for _, h in ipairs(hunks) do
    out[#out + 1] = {
      a = h[2] > 0 and h[1] - 1 or h[1],
      ac = h[2],
      b = h[4] > 0 and h[3] - 1 or h[3],
      bc = h[4],
    }
  end
  return out
end

function M.new_file(base, target)
  return { base = base, target = target, saved = {} }
end

function M.apply_edits(lines, edits)
  local text = table.concat(lines, "\n")
  local errors, applied = {}, 0
  for _, e in ipairs(edits) do
    local first, last = text:find(e.find, 1, true)
    if not first then
      errors[#errors + 1] = "find text not found: " .. vim.trim(e.find:match("[^\n]*")):sub(1, 50)
    elseif text:find(e.find, last + 1, true) then
      errors[#errors + 1] = "find text matches more than once: " .. vim.trim(e.find:match("[^\n]*")):sub(1, 50)
    else
      text = text:sub(1, first - 1) .. e.replace .. text:sub(last + 1)
      applied = applied + 1
    end
  end
  return vim.split(text, "\n", { plain = true }), errors, applied
end

function M.word_ranges(old, new)
  local function tokens(s)
    local out, i = {}, 1
    while i <= #s do
      local _, e = s:find("^[%w_\128-\255]+", i)
      if not e then
        _, e = s:find("^%s+", i)
      end
      e = e or i
      out[#out + 1] = { s = i - 1, e = e, text = s:sub(i, e) }
      i = e + 1
    end
    return out
  end
  local a, b = tokens(old), tokens(new)
  local function texts(t)
    return vim.tbl_map(function(x)
      return x.text
    end, t)
  end
  local ranges = {}
  for _, h in ipairs(M.diff(texts(a), texts(b))) do
    if h.bc > 0 then
      local s, e = b[h.b + 1].s, b[h.b + h.bc].e
      local last = ranges[#ranges]
      if last and last[2] >= s then
        last[2] = e
      else
        ranges[#ranges + 1] = { s, e }
      end
    end
  end
  return ranges
end

local function clusters_of(base, ours, target)
  local items = {}
  for _, h in ipairs(M.diff(base, target)) do
    items[#items + 1] = { t = true, s = h.a, e = h.a + h.ac, h = h }
  end
  for _, h in ipairs(M.diff(base, ours)) do
    items[#items + 1] = { t = false, s = h.a, e = h.a + h.ac, h = h }
  end
  table.sort(items, function(x, y)
    if x.s ~= y.s then
      return x.s < y.s
    end
    if x.e ~= y.e then
      return x.e < y.e
    end
    return x.t and not y.t
  end)
  local out = {}
  ---@type {s: integer, e: integer, items: table[]}?
  local cur
  for _, it in ipairs(items) do
    if cur and (it.s < cur.e or (cur.s == cur.e and it.s == it.e and it.s == cur.s)) then
      cur.e = math.max(cur.e, it.e)
      cur.items[#cur.items + 1] = it
    else
      cur = { s = it.s, e = it.e, items = { it } }
      out[#out + 1] = cur
    end
  end
  return out
end

local function push(out, text, row)
  out.lines[#out.lines + 1] = text
  out.rows[#out.rows + 1] = row
end

local function cluster_facts(cluster, target)
  local facts = { has_t = false, has_o = false, o_delta = 0, t_delta = 0 }
  local parts = {}
  for _, it in ipairs(cluster.items) do
    if it.t then
      facts.has_t = true
      facts.t_delta = facts.t_delta + it.h.bc - it.h.ac
      parts[#parts + 1] = it.h.a .. ":" .. it.h.ac .. ":" .. table.concat(slice(target, it.h.b, it.h.bc), "\n")
    else
      facts.has_o = true
      facts.o_delta = facts.o_delta + it.h.bc - it.h.ac
    end
  end
  facts.key = table.concat(parts, "|")
  return facts
end

local function classify(facts, ours_lines, target_lines, saved)
  if not facts.has_t then
    return "carried"
  elseif not facts.has_o then
    return "pending"
  elseif vim.deep_equal(ours_lines, target_lines) then
    return saved[facts.key] and "saved" or "done"
  end
  return "diverged"
end

local function push_hunk_rows(out, state, id, ours_lines, target_lines)
  local function row(text, kind, old)
    push(out, text, { state = state, hunk = id, kind = kind, old = old })
  end
  if state == "done" then
    for _, l in ipairs(target_lines) do
      row(l, "same")
    end
    return
  end
  local ti = 0
  local function same_until(n)
    while ti < n do
      row(target_lines[ti + 1], "same")
      ti = ti + 1
    end
  end
  for _, p in ipairs(M.diff(ours_lines, target_lines)) do
    same_until(p.b)
    for k = 0, p.bc - 1 do
      if k < p.ac then
        row(target_lines[p.b + k + 1], "changed", ours_lines[p.a + k + 1])
      else
        row(target_lines[p.b + k + 1], "added")
      end
    end
    ti = ti + p.bc
    if p.ac > p.bc then
      out.removed[#out.removed + 1] = {
        row = #out.lines + 1,
        lines = slice(ours_lines, p.a + p.bc, p.ac - p.bc),
        hunk = id,
        state = state,
      }
    end
  end
  same_until(#target_lines)
end

function M.merge(base, ours, target, saved)
  saved = saved or {}
  local out = { lines = {}, rows = {}, hunks = {}, segments = {}, removed = {}, keys = {} }
  local ours_shift, target_shift, pos = 0, 0, 0

  local function context(from0, to0)
    if to0 <= from0 then
      return
    end
    out.segments[#out.segments + 1] = {
      ours_start = from0 + ours_shift + 1,
      ours_count = to0 - from0,
      row_start = #out.lines + 1,
      row_count = to0 - from0,
    }
    for i = from0, to0 - 1 do
      push(out, base[i + 1], {})
    end
  end

  for _, c in ipairs(clusters_of(base, ours, target)) do
    context(pos, c.s)
    local facts = cluster_facts(c, target)
    local o_start, o_count = c.s + ours_shift, (c.e - c.s) + facts.o_delta
    local t_start, t_count = c.s + target_shift, (c.e - c.s) + facts.t_delta
    local ours_lines, target_lines = slice(ours, o_start, o_count), slice(target, t_start, t_count)
    local state = classify(facts, ours_lines, target_lines, saved)
    if facts.has_t then
      out.keys[facts.key] = state
    end

    local row_start = #out.lines + 1
    local seg = { ours_start = o_start + 1, ours_count = o_count, row_start = row_start }
    if state == "carried" or state == "saved" then
      for _, l in ipairs(ours_lines) do
        push(out, l, {})
      end
    else
      local id = #out.hunks + 1
      push_hunk_rows(out, state, id, ours_lines, target_lines)
      seg.hunk = id
      out.hunks[id] = {
        id = id,
        key = facts.key,
        state = state,
        ours_start = o_start + 1,
        ours_count = o_count,
        row_start = row_start,
        row_count = #out.lines - row_start + 1,
        target_start = t_start,
        target_count = t_count,
        ours = ours_lines,
        target = target_lines,
        base_start = c.s,
      }
    end
    seg.row_count = #out.lines - row_start + 1
    out.segments[#out.segments + 1] = seg
    ours_shift, target_shift, pos = ours_shift + facts.o_delta, target_shift + facts.t_delta, c.e
  end
  context(pos, #base)
  return out
end

function M.render(fc, ours)
  return M.merge(fc.base, ours, fc.target, fc.saved)
end

local function settle(fc, ours, save)
  for key, state in pairs(M.render(fc, ours).keys) do
    if state == "done" and save then
      fc.saved[key] = true
    elseif state ~= "done" and state ~= "saved" then
      fc.saved[key] = nil
    end
  end
end

function M.mark_saved(fc, ours)
  settle(fc, ours, true)
end

function M.prune_saved(fc, ours)
  settle(fc, ours, false)
end

function M.add_edits(cs, edits, read)
  local by_file, order = {}, {}
  for _, e in ipairs(edits) do
    if not by_file[e.file] then
      by_file[e.file] = {}
      order[#order + 1] = e.file
    end
    table.insert(by_file[e.file], e)
  end
  local errors, applied = {}, 0
  for _, path in ipairs(order) do
    local ours = read(path)
    if not ours then
      errors[#errors + 1] = path .. ": cannot read file"
    else
      local fc = cs.files[path]
      local current = fc and M.render(fc, ours).lines or ours
      local new, errs, n = M.apply_edits(current, by_file[path])
      for _, err in ipairs(errs) do
        errors[#errors + 1] = path .. ": " .. err
      end
      if n > 0 then
        if not fc then
          cs.order[#cs.order + 1] = path
        end
        cs.files[path] = M.new_file(vim.deepcopy(ours), new)
        applied = applied + n
      end
    end
  end
  return applied, errors
end

function M.rewrite_hunk(fc, ours, key, ours_sig, lines)
  local r = M.render(fc, ours)
  for _, h in ipairs(r.hunks) do
    if h.key == key and h.state == "diverged" and table.concat(h.ours, "\n") == ours_sig then
      local new = vim.list_slice(fc.target, 1, h.target_start)
      vim.list_extend(new, lines)
      vim.list_extend(new, vim.list_slice(fc.target, h.target_start + h.target_count + 1))
      fc.target = new
      return true
    end
  end
  return false
end

function M.counts(r)
  local c = { pending = 0, diverged = 0, done = 0 }
  for _, h in ipairs(r.hunks) do
    c[h.state] = c[h.state] + 1
  end
  return c
end

function M.live(r)
  local c = M.counts(r)
  return c.pending + c.diverged
end

function M.row_for_line(r, line)
  local n = math.max(1, #r.lines)
  for _, s in ipairs(r.segments) do
    if line >= s.ours_start and line < s.ours_start + s.ours_count then
      return math.min(n, s.row_start + math.min(line - s.ours_start, math.max(0, s.row_count - 1)))
    end
  end
  return 1
end

function M.anchor(h, nlines)
  return math.max(1, math.min(h.ours_start, nlines))
end

function M.next_hunk(r, line, nlines, dir)
  local best
  for _, h in ipairs(r.hunks) do
    if h.state ~= "done" then
      local a = M.anchor(h, nlines)
      if dir > 0 and a > line and (not best or a < best) then
        best = a
      elseif dir < 0 and a < line and (not best or a > best) then
        best = a
      end
    end
  end
  return best
end

function M.outside(r, top, bottom)
  local above, below = { count = 0 }, { count = 0 }
  for _, h in ipairs(r.hunks) do
    if h.state ~= "done" then
      local last = h.row_start + math.max(0, h.row_count - 1)
      if last < top then
        above.count = above.count + 1
        above.line = h.row_start
      elseif h.row_start > bottom then
        below.count = below.count + 1
        below.line = below.line or h.row_start
      end
    end
  end
  return above, below
end

return M
