local math_display = require("typst.math")
local saved_config = package.loaded["typst.config"]
local get_parser = vim.treesitter.get_parser
local buf = vim.api.nvim_create_buf(true, false)
vim.api.nvim_set_current_buf(buf)
vim.cmd("noautocmd setlocal filetype=typst noswapfile")
package.loaded["typst.config"] = { get = function() return { math = { enabled = true, reveal = "line" } } end }
vim.treesitter.get_parser = function() error("parser unavailable") end
math_display.attach(buf)
math_display.detach(buf)
vim.treesitter.get_parser = get_parser
package.loaded["typst.config"] = saved_config
vim.api.nvim_buf_delete(buf, { force = true })

local ok_parser, parser = pcall(vim.treesitter.language.add, "typst")
if not ok_parser or not parser then
  return
end

local child = vim.fn.jobstart({
  vim.v.progpath, "--clean", "--headless", "--embed", "-n", "-i", "NONE",
}, { rpc = true })
assert(child > 0)
local function rpc(method, ...)
  return vim.rpcrequest(child, method, ...)
end
local function run(code, ...)
  return rpc("nvim_exec_lua", code, { ... })
end
local function contains(row, text)
  local screen = run([[
    local row = ...
    vim.cmd("redraw!")
    local cells = {}
    for col = 1, 50 do cells[col] = vim.fn.screenstring(row, col) end
    return table.concat(cells)
  ]], row)
  assert(screen:find(text, 1, true), ("expected %q in screen row %d: %q"):format(text, row, screen))
end
local function mode(wanted, keys)
  rpc("nvim_input", keys)
  assert(vim.wait(500, function() return rpc("nvim_get_mode").mode == wanted end))
end

local ok, failure = pcall(function()
  local source = {
    "Text $ alpha + beta = gamma $ tail",
    "$beta$",
    "$a/b$",
    "// $alpha$",
    "`$alpha$`",
  }
  run([[
    local runtimepath, source = ...
    vim.o.runtimepath = runtimepath
    vim.cmd("noautocmd setlocal filetype=typst")
    vim.api.nvim_buf_set_lines(0, 0, -1, false, source)
    vim.g.typst_test_reveal = "line"
    package.loaded["typst.config"] = {
      get = function() return { math = { enabled = true, reveal = vim.g.typst_test_reveal } } end,
    }
    require("typst.math").attach(0)
  ]], vim.o.runtimepath, source)
  contains(1, "Text α + β = γ")
  contains(1, "tail")
  contains(2, "β")
  contains(3, "$a/b$")
  contains(4, "// $alpha$")
  contains(5, "`$alpha$`")
  assert(vim.deep_equal(rpc("nvim_buf_get_lines", 0, 0, -1, false), source))

  mode("i", "i")
  contains(1, source[1])
  contains(2, "β")
  rpc("nvim_input", "<Down>")
  assert(vim.wait(500, function() return rpc("nvim_win_get_cursor", 0)[1] == 2 end))
  contains(1, "Text α + β = γ")
  contains(2, source[2])
  mode("n", "<Esc>")
  contains(2, "β")

  run([[
    local math_display = require("typst.math")
    math_display.detach(0)
    vim.g.typst_test_reveal = "buffer"
    math_display.attach(0)
  ]])
  mode("i", "i")
  contains(1, source[1])
  contains(2, source[2])
  mode("n", "<Esc>")
  contains(1, "Text α + β = γ")

  run([[
    local math_display = require("typst.math")
    math_display.detach(0)
    vim.g.typst_test_reveal = "source"
    math_display.attach(0)
  ]])
  contains(1, source[1])
  contains(2, source[2])
  assert(vim.deep_equal(rpc("nvim_buf_get_lines", 0, 0, -1, false), source))
  assert(run("return vim.wo.conceallevel == 0 and vim.wo.concealcursor == ''"))
end)
vim.fn.jobstop(child)
assert(ok, failure)
