local paths = require("typst.paths")
local M = {}
local api, ts = vim.api, vim.treesitter
local project = require("typst.project")
local active_picker

local function read(path)
  local buf = paths.buffer(path)
  if buf > 0 and api.nvim_buf_is_loaded(buf) then
    return api.nvim_buf_get_lines(buf, 0, -1, false)
  end
  if vim.fn.filereadable(path) == 1 then return vim.fn.readfile(path) end
end

local function fallback_scan(lines, add, include)
  local depth, raw, quoted = 0, nil, false
  for row, line in ipairs(lines) do
    local visible, pos = {}, 1
    while pos <= #line do
      local pair = line:sub(pos, pos + 1)
      local char = line:sub(pos, pos)
      if quoted then
        if char == '"' then quoted = false end
        pos = pos + (char == "\\" and 2 or 1)
      elseif raw then
        local _, last = line:find(raw, pos, true)
        if not last then break end
        pos, raw = last + 1, nil
      elseif pair == "/*" then
        depth, pos = depth + 1, pos + 2
      elseif depth > 0 then
        if pair == "*/" then depth, pos = depth - 1, pos + 2 else pos = pos + 1 end
      elseif pair == "//" then
        break
      elseif char == "`" then
        raw = line:match("^`+", pos)
        pos = pos + #raw
      elseif char == "\\" then
        pos = pos + 2
      elseif char == '"' then
        quoted, pos = true, pos + 1
      else
        visible[pos] = char
        pos = pos + 1
      end
    end
    for col = 1, #line do visible[col] = visible[col] or " " end
    local markup = table.concat(visible)
    if markup:match("^%s*=+%s") then add("heading", line, row, markup:find("=", 1, true) - 1) end
    local col, key = markup:match("()<([^%s<>]+)>%s*$")
    if key then
      local before = markup:sub(1, col - 1)
      if not before:find("#", 1, true) or before:match("[%)%]}]%s*$") then
        add("label", key, row, col - 1)
      end
    end
    if markup:match("^%s*#include%s") or markup:match("^%s*#import%s") then
      include(line:match('^%s*#%a+%s+"([^"\\]+%.typ)"'))
    end
  end
end

local function is_markup_label(node)
  if node:has_error() then return false end
  local parent = node:parent()
  while parent do
    local kind = parent:type()
    if kind == "content" or kind == "heading" then return true end
    if kind == "code" or kind == "math" or kind == "ERROR" then return false end
    parent = parent:parent()
  end
  return true
end

local function scan(lines, add, include)
  local source = table.concat(lines, "\n")
  local ok, parser = pcall(ts.get_string_parser, source, "typst")
  if not ok or not parser then
    return fallback_scan(lines, add, include)
  end
  local root = parser:parse()[1]:root()
  local query = ts.query.parse("typst", "[(heading)(include)(import)(label)(math)(call)] @node")
  for _, node in query:iter_captures(root, source) do
    local kind = node:type()
    local row, col = node:start()
    local text = ts.get_node_text(node, source)
    if kind == "include" or kind == "import" then
      include(text:match('^%a+%s+"([^"\\]+%.typ)"'))
    elseif kind == "call" then
      local name = text:match("^([%a_]+)%s*%(")
      if name == "figure" or name == "table" then add(name, text, row + 1, col) end
    elseif kind == "label" and is_markup_label(node) then
      add(kind, text:sub(2, -2), row + 1, col)
    elseif kind ~= "label" then
      add(kind == "math" and "equation" or kind, text, row + 1, col)
    end
  end
end

local function collect(buf, entry)
  local root = project.get_root(buf) or vim.fs.dirname(entry)
  local real_root = paths.realpath(root)
  local items, snapshots = {}, {}
  local function visit(path)
    path = vim.fs.normalize(path, { expand_env = false })
    local real = paths.realpath(path)
    if snapshots[real] ~= nil or not paths.inside(real, real_root) then return end
    local lines = read(path)
    snapshots[real] = lines or false
    if not lines then return end
    local function add(kind, text, row, col)
      items[#items + 1] = {
        kind = kind, text = kind == "file" and text or text:gsub("%s+", " "),
        path = path, row = row, col = col, lines = lines,
      }
    end
    add("file", vim.fs.basename(path), 1, 0)
    scan(lines, add, function(name)
      if not name or name:sub(1, 1) == "@" then return end
      local child = name:sub(1, 1) == "/" and vim.fs.joinpath(root, name:sub(2))
        or vim.fs.joinpath(vim.fs.dirname(path), name)
      visit(child)
    end)
  end
  visit(entry)
  return items
end

local function can_reference(key)
  if key:match("^[%w_][%w_:.%-]*$") and not key:match("%.$") then return true end
  local text = "@" .. key
  local ok, parser = pcall(ts.get_string_parser, text, "typst")
  local tree = ok and parser and parser:parse()[1]
  local node = tree and tree:root():named_descendant_for_range(0, 0, 0, #text)
  return node and node:type() == "ref" and not node:has_error()
end

function M.outline(kind, query)
  local buf = api.nvim_get_current_buf()
  local win = api.nvim_get_current_win()
  local tick = api.nvim_buf_get_changedtick(buf)
  local source = api.nvim_buf_get_name(buf)
  local cursor = api.nvim_win_get_cursor(win)
  local request = {}
  active_picker = request
  local function valid()
    return active_picker == request and api.nvim_get_current_win() == win
      and api.nvim_get_current_buf() == buf and api.nvim_buf_get_changedtick(buf) == tick
      and api.nvim_buf_get_name(buf) == source
  end
  local filter = query and vim.fn.tolower(query)
  project.entry(buf, function(path)
    if not path or not valid() then return end
    local wanted = kind == "reference" and "label" or kind
    local labels = {}
    local items = vim.tbl_filter(function(item)
      if item.kind == "label" then labels[item.text] = (labels[item.text] or 0) + 1 end
      return (not wanted or item.kind == wanted) and (not filter or vim.fn.tolower(item.text):find(filter, 1, true))
    end, collect(buf, path))
    if #items == 0 then return vim.notify("No matching Typst entries") end
    require("typst.picker").select(items, {
      prompt = "Typst " .. (kind or "outline"),
      format_item = function(item)
        return ("%s  %s  (%s:%d)"):format(item.kind, item.text, vim.fs.basename(item.path), item.row)
      end,
    }, function(item)
      if not valid() then return end
      active_picker = nil
      if not item then return end
      if not vim.deep_equal(read(item.path), item.lines) then
        return vim.notify("Typst navigation target changed. Reopen the picker.")
      end
      if kind == "reference" then
        if not vim.deep_equal(api.nvim_win_get_cursor(win), cursor) or not vim.bo[buf].modifiable then return end
        if labels[item.text] ~= 1 or not can_reference(item.text) then
          return vim.notify("Cannot insert an unambiguous Typst reference for " .. item.text)
        end
        api.nvim_put({ "@" .. item.text }, "c", true, true)
        return
      end
      vim.cmd("normal! m'")
      if api.nvim_buf_get_name(buf) ~= item.path then
        vim.cmd.edit({ args = { vim.fn.fnameescape(item.path) }, mods = { hide = true } })
      end
      api.nvim_win_set_cursor(0, { item.row, item.col })
      vim.cmd("normal! zv")
    end)
  end)
end

function M.select()
  local ok, node = pcall(ts.get_node)
  if not ok or not node then
    return vim.notify("Install the Typst parser for structural selection", vim.log.levels.WARN)
  end
  local targets = {
    math = true, code = true, call = true, heading = true, ref = true, label = true,
    raw = true, raw_span = true, raw_blck = true, raw_block = true,
  }
  while node and not targets[node:type()] do node = node:parent() end
  if not node then return vim.notify("No Typst construct under the cursor") end
  if node:parent() and node:parent():type() == "code" then node = node:parent() end
  local sr, sc, er, ec = node:range()
  if node:has_error() or (sr == er and sc == ec) then return end
  if vim.fn.mode():match("^[vV\22]") then vim.cmd("normal! \027") end
  api.nvim_win_set_cursor(0, { sr + 1, sc })
  vim.cmd("normal! v")
  if vim.o.selection ~= "exclusive" then
    if ec == 0 then
      er = er - 1
      local line = api.nvim_buf_get_lines(0, er, er + 1, false)[1]
      ec = #line
      if vim.o.selection == "old" and ec > 0 then
        ec = ec - 1 + vim.str_utf_start(line, ec)
      end
    else
      local line = api.nvim_buf_get_lines(0, er, er + 1, false)[1]
      ec = ec - 1 + vim.str_utf_start(line, ec)
    end
  end
  api.nvim_win_set_cursor(0, { er + 1, ec })
end

return M
