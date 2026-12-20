local M = {}
local api, ts = vim.api, vim.treesitter
local project = require("typst.project")

local function read(path)
  local buf = vim.fn.bufnr(path)
  if buf > 0 and api.nvim_buf_is_loaded(buf) then
    return api.nvim_buf_get_lines(buf, 0, -1, false)
  end
  if vim.fn.filereadable(path) == 1 then return vim.fn.readfile(path) end
end

local function scan(lines, add, include)
  local source = table.concat(lines, "\n")
  local ok, parser = pcall(ts.get_string_parser, source, "typst")
  if not ok or not parser then
    for i, line in ipairs(lines) do
      if line:match("^=+%s") then add("heading", line, i, 0) end
      if not line:match("^%s*//") then
        local col, key = line:match("()<([^%s<>]+)>%s*$")
        if key then add("label", key, i, col - 1) end
        include(line:match('^%s*#include%s+"([^"]+)"') or line:match('^%s*#import%s+"([^"]+%.typ)"'))
      end
    end
    return
  end
  local root = parser:parse()[1]:root()
  local query = ts.query.parse("typst", "[(heading)(include)(import)(label)(math)(call)] @node")
  for _, node in query:iter_captures(root, source) do
    local kind = node:type()
    local row, col = node:start()
    local text = ts.get_node_text(node, source)
    if kind == "include" or kind == "import" then
      include(text:match('^%a+%s+"([^"]+%.typ)"'))
    elseif kind == "call" then
      local name = text:match("^([%a_]+)%s*%(")
      if name == "figure" or name == "table" then add(name, text, row + 1, col) end
    elseif kind == "label" then
      add(kind, text:sub(2, -2), row + 1, col)
    else
      add(kind == "math" and "equation" or kind, text, row + 1, col)
    end
  end
end

local function collect(buf, entry)
  local root = project.get_root(buf)
  local items, seen = {}, {}
  local function visit(path)
    path = vim.fs.normalize(path)
    if seen[path] then return end
    seen[path] = true
    local lines = read(path)
    if not lines then return end
    local function add(kind, text, row, col)
      items[#items + 1] = {
        kind = kind, text = text:gsub("%s+", " "), path = path, row = row, col = col,
      }
    end
    add("file", vim.fs.basename(path), 1, 0)
    scan(lines, add, function(name)
      if not name or name:sub(1, 1) == "@" then return end
      local dir = name:sub(1, 1) == "/" and root or vim.fs.dirname(path)
      local child = vim.fs.normalize(vim.fs.joinpath(dir, name))
      local real = vim.uv.fs_realpath(child) or child
      if vim.fs.relpath(vim.uv.fs_realpath(root) or root, real) then visit(child) end
    end)
  end
  visit(entry)
  return items
end

function M.outline(kind, query)
  local buf = api.nvim_get_current_buf()
  local tick = api.nvim_buf_get_changedtick(buf)
  project.entry(buf, function(path)
    if not path or api.nvim_get_current_buf() ~= buf then return end
    local wanted = kind == "reference" and "label" or kind
    local items = vim.tbl_filter(function(item)
      return (not wanted or item.kind == wanted) and (not query or item.text:lower():find(query:lower(), 1, true))
    end, collect(buf, path))
    if #items == 0 then return vim.notify("No matching Typst entries") end
    require("typst.picker").select(items, {
      prompt = "Typst " .. (kind or "outline"),
      format_item = function(item)
        return ("%s  %s  (%s:%d)"):format(item.kind, item.text, vim.fs.basename(item.path), item.row)
      end,
    }, function(item)
      if not item or api.nvim_get_current_buf() ~= buf then return end
      if kind == "reference" then
        if api.nvim_buf_get_changedtick(buf) == tick then
          api.nvim_put({ "@" .. item.text }, "c", true, true)
        end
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
  local targets = { math = true, code = true, call = true, heading = true, raw = true, ref = true, label = true }
  while node and not targets[node:type()] do node = node:parent() end
  if not node then return vim.notify("No Typst construct under the cursor") end
  if node:parent() and node:parent():type() == "code" then node = node:parent() end
  local sr, sc, er, ec = node:range()
  api.nvim_win_set_cursor(0, { sr + 1, sc })
  vim.cmd("normal! v")
  if vim.o.selection ~= "exclusive" then
    if ec == 0 then
      er = er - 1
      ec = #api.nvim_buf_get_lines(0, er, er + 1, false)[1]
    end
    ec = math.max(0, ec - 1)
  end
  api.nvim_win_set_cursor(0, { er + 1, ec })
end

return M
