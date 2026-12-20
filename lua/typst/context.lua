local M = {}

local protected = {
  code = "code",
  comment = "comment",
  label = "reference",
  ref = "reference",
  raw_span = "raw",
  raw_blck = "raw",
  raw_block = "raw",
  string = "string",
}

function M.root(buf)
  local ok, tree = pcall(function()
    local parser = vim.treesitter.get_parser(buf, "typst")
    return parser and parser:parse()[1]
  end)
  return ok and tree and tree:root() or nil
end

local function open_math(node, row)
  local first = node:child(0)
  if not first or first:type() ~= "$" or first:start() ~= row then
    return false
  end
  for index = 1, node:child_count() - 1 do
    local child = node:child(index)
    if not child:named() or child:has_error() or child:missing() then
      return false
    end
  end
  return true
end

--- Classify a byte position, returning the containing math node when applicable.
function M.at(buf, row, col, root)
  if vim.bo[buf].filetype ~= "typst" then
    return "unknown"
  end
  root = root or M.root(buf)
  if not root then
    return "unknown"
  end

  local node = root:descendant_for_range(row, col, row, col) or root
  while node do
    local kind = node:type()
    if protected[kind] then
      return protected[kind]
    elseif kind == "math" then
      if node:has_error() then
        return "unknown"
      end
      local start_row, start_col = node:start()
      if row == start_row and col <= start_col then
        return "prose"
      end
      return "math", node
    elseif kind == "ERROR" then
      if open_math(node, row) then
        local _, start_col = node:start()
        if col > start_col then
          return "math", node
        end
      end
      return "unknown"
    end
    node = node:parent()
  end
  return "prose"
end

function M.in_math(buf, row, col)
  buf = buf and buf ~= 0 and buf or vim.api.nvim_get_current_buf()
  if row == nil then
    local win = buf == vim.api.nvim_get_current_buf() and vim.api.nvim_get_current_win() or vim.fn.bufwinid(buf)
    if win == -1 then
      return false
    end
    local cursor = vim.api.nvim_win_get_cursor(win)
    row, col = cursor[1] - 1, cursor[2]
  end
  local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
  if not line then
    return false
  end
  -- At end of line there is no character to classify.
  if col == #line and col > 0 then
    local kind, node = M.at(buf, row, col - 1)
    if kind == "math" then
      local end_row, end_col = node:end_()
      return node:type() == "ERROR" or end_row ~= row or end_col ~= col
    end
    return false
  end
  return M.at(buf, row, col) == "math"
end

return M
