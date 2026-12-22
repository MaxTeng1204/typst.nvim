local M = {}
local api = vim.api
local context = require("typst.context")
local raw_modes = { raw_span = "C", raw_blck = "c", raw_block = "c" }
local protected = { comment = true, label = true, ref = true, url = true, escape = true }
local boundaries = { code = true, content = true, math = true, string = true, ERROR = true }
local fence = string.rep(string.char(96), 3)
local default_text = { "text" }
local default_restricted = { "op", "str.from-unicode" }

local function path_of(buf)
  local path = api.nvim_buf_get_name(buf)
  return path ~= "" and vim.fs.normalize(path) or ""
end

function M.prepare(buf, rule)
  local paths = rule.includedPaths
  if paths == nil or (type(paths) == "table" and #paths == 0) then
    return true
  end
  local path = path_of(buf)
  local root = require("typst.project").get_root(buf)
  local relative = path ~= "" and root and vim.fs.relpath(root, path) or nil
  for _, item in ipairs(type(paths) == "table" and paths or { paths }) do
    if type(item) == "function" then
      local ok, allowed = pcall(item, { buf = buf, path = relative or path, absolute_path = path, root = root })
      if ok and allowed == true then
        return true
      end
    else
      local absolute = item:match("^[/~]") or item:match("^%a:[/\\]")
      local candidate = absolute and path or relative
      if candidate and candidate ~= "" then
        local ok, pattern = pcall(vim.glob.to_lpeg, vim.fs.normalize(item))
        if ok and pattern:match(candidate) then
          return true
        end
      end
    end
  end
  return false
end

local function before(row, col, other_row, other_col)
  return row < other_row or (row == other_row and col < other_col)
end

local function first_child_after(node, row, col)
  local lo, hi = 0, node:child_count()
  while lo < hi do
    local mid = math.floor((lo + hi) / 2)
    if before(row, col, node:child(mid):end_()) then
      hi = mid
    else
      lo = mid + 1
    end
  end
  return lo
end

local function contains(node, sr, sc, er, ec)
  local nr, nc, lr, lc = node:range()
  return not before(sr, sc, nr, nc) and not before(lr, lc, er, ec)
end

local function matches(scopes, call)
  for _, scope in ipairs(scopes or {}) do
    if type(scope) == "string" then
      if scope == call.name and call.argument == 0 then
        return true
      end
    elseif scope.name == call.name and (scope.arguments == nil or vim.tbl_contains(scope.arguments, call.argument)) then
      return true
    end
  end
  return false
end

local function argument_index(node, row, col)
  local index = 0
  for child in node:iter_children() do
    if before(row, col, child:end_()) then
      break
    end
    if child:type() == "," or child:type() == ";" then
      index = index + 1
    end
  end
  return index
end

local function argument_count(group)
  local count = 0
  for child in group:iter_children() do
    if child:named() and child:type() ~= "comment" then
      count = count + 1
    end
  end
  return count
end

local function call_scope(node, source, row, col)
  local callee, arg = node:named_child(0), node:child(1)
  if not callee or not arg or before(row, col, callee:end_()) then
    return
  end
  local index, is_content = 0, arg:type() == "content"
  if is_content then
    while callee and callee:type() == "call" do
      local previous = callee:child(1)
      if not previous then
        return
      end
      index = index + (previous:type() == "group" and argument_count(previous) or 1)
      callee = callee:named_child(0)
    end
  elseif arg:type() == "group" then
    index = argument_index(arg, row, col)
  elseif arg:type() == "(" then
    index = argument_index(node, row, col)
  elseif not raw_modes[arg:type()] then
    return
  end
  if callee and (callee:type() == "ident" or callee:type() == "field") then
    return { name = vim.treesitter.get_node_text(callee, source), argument = index, node = node, content = is_content }
  end
end

local function outer_calls(ctx, node, source, row, col)
  node = node:parent()
  while node do
    if node:type() == "call" then
      local call = call_scope(node, source, row, col)
      if call then
        call.outer = true
        table.insert(ctx.calls, call)
      end
    end
    node = node:parent()
  end
end

local function open_math(node, row)
  for i = 1, node:child_count() - 1 do
    local child = node:child(i)
    if not child:named() or child:has_error() or child:missing() or child:start() ~= row then
      return false
    end
  end
  return true
end

local function classify(root, source, row, col, point, line)
  local leaf = root:descendant_for_range(row, col, row, col + 1) or root
  if point and col == #line and col > 0 then
    local previous = root:descendant_for_range(row, col - 1, row, col) or root
    while previous ~= root do
      local kind = previous:type()
      if kind == "ERROR" or protected[kind] then
        leaf = previous
        break
      end
      previous = previous:parent()
    end
    if leaf == root then
      local i = first_child_after(root, row, col)
      previous = i > 0 and root:child(i - 1)
      if previous and previous:type() == "ERROR" and previous:end_() == row then
        leaf = previous
      end
    end
  end
  local ctx = { node = leaf, mode = "t", calls = {} }
  local node = leaf
  local text, in_code
  while node do
    local kind = node:type()
    if protected[kind] or node:missing() then
      return
    elseif raw_modes[kind] then
      local blob, language
      for child in node:iter_children() do
        if child:type() == "blob" then
          blob = child
        elseif child:type() == "ident" then
          language = vim.treesitter.get_node_text(child, source)
        end
      end
      if not blob or not contains(blob, row, col, row, col + (point and 0 or 1)) then
        return
      end
      ctx.mode, ctx.language, ctx.blob = raw_modes[kind], language, blob
      outer_calls(ctx, node, source, row, col)
      return ctx
    elseif kind == "ERROR" or kind == "math" then
      local first = node:child(0)
      if not first or first:type() ~= "$" or before(row, col, first:end_())
          or (kind == "ERROR" and (row ~= first:start() or not open_math(node, row)))
          or (kind == "math" and node:has_error()) or (not point and leaf:type() == "$") then
        return
      end
      local dr, dc = first:end_()
      local opening = type(source) == "number" and api.nvim_buf_get_lines(source, dr, dr + 1, false)[1]
        or vim.split(source, "\n", { plain = true })[dr + 1]
      local display = dc == #opening or opening:sub(dc + 1, dc + 1):match("%s")
      if display and kind == "math" then
        local closing_row, closing_col = node:child(node:child_count() - 1):start()
        if closing_row == dr then
          display = closing_col > dc and opening:sub(closing_col, closing_col):match("%s")
        end
      end
      ctx.math = display and "M" or "n"
      if in_code then
        ctx.mode = text and "string" or "code"
      else
        ctx.mode = text and "T" or ctx.math
      end
      outer_calls(ctx, node, source, row, col)
      return ctx
    elseif kind == "string" then
      if leaf:type() == '"' and not point then
        return
      end
      text = true
    elseif kind == "content" then
      ctx.content = node
    elseif kind == "code" and not ctx.content then
      in_code = true
    elseif kind == "call" then
      local call = call_scope(node, source, row, col)
      if call then
        table.insert(ctx.calls, call)
      end
    end
    node = node:parent()
  end
  ctx.mode = text and "string" or (in_code and "code" or "t")
  return ctx
end

-- Recovery can leave an unterminated fence's body outside its ERROR node.
-- shortcut: bound recovery inspection, use incremental error indexing for distant malformed spans.
local function unsafe_fence(root, row, col)
  local budget = 128
  local function visit(node)
    budget = budget - 1
    if budget < 0 then
      return true
    end
    if not node:has_error() or before(row, col, node:start()) then
      return false
    end
    local first = node:child(0)
    if node:type() == "ERROR" and first and first:type() == fence then
      return true
    end
    for child in node:iter_children() do
      if before(row, col, child:start()) then
        break
      end
      if visit(child) then
        return true
      end
    end
    return false
  end
  return root:has_error() and visit(root)
end

local function crosses_boundary(node, sr, sc, er, ec, source, guarded)
  local kind = node:type()
  if not contains(node, sr, sc, er, ec) then
    if protected[kind] or boundaries[kind] or raw_modes[kind] then
      return true
    elseif kind == "call" then
      local callee = node:named_child(0)
      while callee and callee:type() == "call" do
        callee = callee:named_child(0)
      end
      if callee and (callee:type() == "ident" or callee:type() == "field")
          and guarded[vim.treesitter.get_node_text(callee, source)] then
        return true
      end
    end
  end
  for i = first_child_after(node, sr, sc), node:child_count() - 1 do
    local child = node:child(i)
    local row, col = child:start()
    if not before(row, col, er, ec) then
      break
    end
    if crosses_boundary(child, sr, sc, er, ec, source, guarded) then
      return true
    end
  end
  return false
end

local function in_scope(rule, ctx, options, manual)
  local included = matches(rule.includedMacros, ctx.calls[1] or {})
  if #(rule.includedMacros or {}) > 0 and not included then
    return false
  end
  for _, call in ipairs(ctx.calls) do
    if vim.tbl_contains(rule.excludedEnvironments or {}, call.name)
        or matches(rule.excludedMacros, call)
        or (not included and (matches(default_restricted, call) or matches(options.restricted_macros, call))) then
      return false
    end
    if ctx.math and not call.outer
        and (matches(default_text, call) or matches(options.text_macros, call) or (call.name == "text" and call.content)) then
      ctx.mode = "T"
    end
  end
  local flags = rule.options or ""
  local all = not flags:find("[tmMncCT]")
  if rule.language and rule.language ~= ctx.language then
    return false
  elseif ctx.mode == "c" then
    return rule.language or flags:find("c", 1, true) or (manual and all)
  elseif ctx.mode == "C" then
    return flags:find("C", 1, true) or (manual and all)
  elseif ctx.mode == "code" or ctx.mode == "string" then
    return all and (included or type(rule.context) == "function" or #(rule.context or {}) > 0)
  elseif ctx.mode == "T" then
    return all or flags:find("T", 1, true) and (not flags:find("[mMn]") or flags:find("[m" .. ctx.math .. "]"))
  elseif ctx.math and not all then
    return not flags:find("T", 1, true) and flags:find("[m" .. ctx.math .. "]")
  end
  return all or flags:find(ctx.mode, 1, true)
end

local function embedded(ctx, buf, options, cache)
  local language = ctx.language
  local math = language and vim.tbl_contains(options.math_languages or {}, language)
  if not math and not (language and vim.tbl_contains(options.typst_languages or {}, language)) then
    return
  end
  local id = ctx.blob:id()
  cache.embedded = cache.embedded or {}
  if cache.embedded[id] ~= nil then
    return cache.embedded[id]
  end
  local sr, sc, er, ec = ctx.blob:range()
  local size = api.nvim_buf_get_offset(buf, er) + ec - api.nvim_buf_get_offset(buf, sr) - sc
  -- shortcut: cap opt-in embedded parsing at 16 KiB, use injected incremental trees for larger blocks.
  if size > 16384 then
    cache.embedded[id] = false
    return false
  end
  local prefix = math and "$ " or ""
  local source = prefix .. vim.treesitter.get_node_text(ctx.blob, buf) .. (math and " $" or "")
  local ok, tree = pcall(function()
    return vim.treesitter.get_string_parser(source, "typst"):parse()[1]
  end)
  local result = ok and tree and { root = tree:root(), source = source, row = sr, col = sc - #prefix } or false
  cache.embedded[id] = result
  return result
end

local function view_at(buf, root, sr, sc, er, ec, cache, options, rule)
  local point = sr == er and sc == ec
  local line = api.nvim_buf_get_lines(buf, sr, sr + 1, false)[1] or ""
  local first = classify(root, buf, sr, sc, point, line)
  if not first then
    return
  end
  cache.unsafe = cache.unsafe or {}
  if cache.unsafe[sr] == nil then
    cache.unsafe[sr] = unsafe_fence(root, sr, #line)
  end
  if cache.unsafe[sr] then
    return
  end
  local source = buf
  local outer
  if first.blob and contains(first.blob, sr, sc, er, ec) then
    local raw = embedded(first, buf, options, cache)
    if raw then
      sc = sr == raw.row and sc - raw.col or sc
      ec = er == raw.row and ec - raw.col or ec
      sr, er = sr - raw.row, er - raw.row
      root, source = raw.root, raw.source
      outer = first
      first = classify(root, source, sr, sc, point, "")
      if not first then
        return
      end
      first.language = outer.language
      first.embedded_node, first.node = first.node, outer.node
      vim.list_extend(first.calls, outer.calls)
    end
  end
  if not point then
    local guarded = {}
    for _, scopes in ipairs({
      default_text, default_restricted, options.text_macros or {}, options.restricted_macros or {},
      rule.excludedMacros or {}, rule.excludedEnvironments or {},
    }) do
      for _, scope in ipairs(scopes) do
        guarded[type(scope) == "string" and scope or scope.name] = true
      end
    end
    if crosses_boundary(root, sr, sc, er, ec, source, guarded) then
      return
    end
  end
  if not point and ec > 0 then
    local last = classify(root, source, er, ec - 1, false, "")
    if outer and last then
      vim.list_extend(last.calls, outer.calls)
    end
    if not last or first.mode ~= last.mode or #first.calls ~= #last.calls then
      return
    end
    for i, call in ipairs(first.calls) do
      local other = last.calls[i]
      if call.node:id() ~= other.node:id() or call.argument ~= other.argument then
        return
      end
    end
  end
  return first
end

function M.check(rule, buf, srow, scol, erow, ecol, cache, manual)
  if vim.bo[buf].filetype ~= "typst" then
    return
  end
  cache = cache or {}
  if cache.root == nil then
    cache.root = context.root(buf) or false
    cache.path = path_of(buf)
  end
  local info = {
    buf = buf, row = srow, col = scol, path = cache.path or path_of(buf),
    range = { srow = srow, scol = scol, erow = erow, ecol = ecol },
  }
  local options = cache.options or {}
  if not cache.root then
    local scoped = (rule.options or ""):find("[tmMncCT]") or rule.language
      or type(rule.context) == "function" or #(rule.context or {}) > 0
      or #(rule.includedMacros or {}) > 0 or #(rule.excludedMacros or {}) > 0 or #(rule.excludedEnvironments or {}) > 0
    return manual and not scoped and info or nil
  end
  local ctx = view_at(buf, cache.root, srow, scol, erow, ecol, cache, options, rule)
  if not ctx or not in_scope(rule, ctx, options, manual) then
    return
  end
  info.node, info.ctx = ctx.node, ctx
  local functions = type(rule.context) == "function" and { rule.context } or rule.context
  if functions and #functions > 0 then
    cache.contexts = cache.contexts or {}
    for _, fn in ipairs(functions) do
      if cache.contexts[fn] == nil then
        local ok, accepted = pcall(fn, info)
        cache.contexts[fn] = ok and accepted == true
      end
      if cache.contexts[fn] then
        return info
      end
    end
    return
  end
  return info
end

return M
