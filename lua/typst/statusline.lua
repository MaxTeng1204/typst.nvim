local M = {}
local cache = {}
local api = vim.api
local group = api.nvim_create_augroup("TypstStatusline", {})

function M.attach(buf)
  local item = { profile = require("typst.config").get(buf).profile }
  cache[buf] = item
  local function count()
    item.words = api.nvim_buf_call(buf, function() return vim.fn.wordcount().words end)
  end
  local function context()
    if api.nvim_get_current_buf() == buf then
      item.math = require("typst.context").in_math()
    end
  end
  api.nvim_create_autocmd({ "BufWritePost", "InsertLeave", "CursorHold" }, {
    buffer = buf, group = group, callback = count,
  })
  api.nvim_create_autocmd({ "CursorMoved", "CursorHoldI", "InsertLeave" }, {
    buffer = buf, group = group, callback = context,
  })
  count()
  context()
end

function M.detach(buf)
  api.nvim_clear_autocmds({ group = group, buffer = buf })
  cache[buf] = nil
end

function M.get(buf)
  buf = buf and buf ~= 0 and buf or api.nvim_get_current_buf()
  if not cache[buf] then return {} end
  local result = vim.deepcopy(cache[buf])
  local compile, preview = package.loaded["typst.compile"], package.loaded["typst.preview"]
  if compile then
    result.compile = compile.status(buf)
    if compile.pages then result.pages = compile.pages(buf) end
  end
  if preview then result.preview = preview.status(buf) end
  return result
end

return M
