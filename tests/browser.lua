if vim.env.TYPST_TEST_BROWSER ~= "1" then return end

local api, typst = vim.api, require("typst")
local dir = vim.fn.tempname()
local source = dir .. "/main.typ"
local original_open, original_path = vim.ui.open, vim.env.PATH
local url, result, buf
local ok, failure = xpcall(function()
  vim.fn.mkdir(dir, "p")
  local lines = {}
  for i = 1, 5 do
    lines[#lines + 1] = "= Page number " .. i
    lines[#lines + 1] = "A long line of words on page number " .. i
    if i < 5 then lines[#lines + 1] = "#pagebreak()" end
  end
  vim.fn.writefile(lines, source)
  if vim.env.TYPST_TEST_TINYMIST then
    vim.env.PATH = vim.fs.dirname(vim.env.TYPST_TEST_TINYMIST) .. (vim.fn.has("win32") == 1 and ";" or ":") .. original_path
  end
  typst.setup({ lsp = { enabled = false } })
  vim.cmd.edit(vim.fn.fnameescape(source))
  buf = api.nvim_get_current_buf()
  vim.ui.open = function(uri) url = uri; return {} end
  vim.cmd("Typst preview start browser")
  assert(vim.wait(10000, function() return url ~= nil end), "Browser preview startup failed")
  assert(url:match("^http://127%.0%.0%.1:%d+$"))
  vim.system({ "node", "tests/browser.cjs", url }, {
    timeout = 25000,
    stdout = vim.schedule_wrap(function(_, data)
      if data and data:find("ready") and api.nvim_get_current_buf() == buf then
        api.nvim_win_set_cursor(0, { 14, 5 })
        vim.cmd("Typst preview sync")
      end
    end),
  }, function(r) result = r end)
  assert(vim.wait(27000, function() return result end) and result.code == 0, result and result.stderr or "Chrome timed out")
  assert(vim.wait(3000, function()
    local pos = api.nvim_win_get_cursor(0)
    return pos[1] == 14 and pos[2] > 15
  end), "Double-click did not move the source cursor")
end, debug.traceback)

vim.ui.open, vim.env.PATH = original_open, original_path
if buf then
  typst.preview.stop(buf)
  api.nvim_buf_delete(buf, { force = true })
end
vim.fn.delete(dir, "rf")
typst.setup({})
assert(ok, failure)
