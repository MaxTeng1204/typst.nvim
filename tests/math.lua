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
local function contains(row, text, change)
  local screen = run([[
    local row, change = ...
    if change then
      vim.api.nvim_buf_set_lines(0, change.first, change.last, false, change.lines)
      vim.api.nvim_win_set_cursor(0, { change.cursor, 0 })
      assert(vim.fn.mode() == "i")
      vim.api.nvim_exec_autocmds("TextChangedI", { buffer = 0 })
    end
    -- Sample the frame before any deferred refresh can run.
    vim.cmd(change and "redraw!" or "redraw")
    local cells = {}
    for col = 1, 50 do cells[col] = vim.fn.screenstring(row, col) end
    return table.concat(cells)
  ]], row, change)
  assert(screen:find(text, 1, true), ("expected %q in screen row %d: %q"):format(text, row, screen))
end
local function mode(wanted, keys)
  rpc("nvim_input", keys)
  assert(vim.wait(500, function() return rpc("nvim_get_mode").mode == wanted end))
end
local function type_at(keys, row, line)
  rpc("nvim_input", keys)
  assert(vim.wait(500, function()
    return rpc("nvim_buf_get_lines", 0, row - 1, row, false)[1] == line
  end), line)
end

local ok, failure = pcall(function()
  local source = {
    "Text $ alpha + beta = gamma $ tail",
    "$beta$",
    "$a/b$",
    "// $alpha$",
    "`$alpha$`",
    "*/",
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
  run([[
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    vim.api.nvim_exec_autocmds("CursorMovedI", { buffer = 0 })
    assert(vim.fn.screenstring(2, 1) == "β", "CursorMovedI revealed source before redraw")
    vim.cmd("redraw")
    assert(vim.fn.screenstring(2, 1) == "$", "Cursor line did not reveal source on redraw")
  ]])
  contains(1, "Text α + β = γ")
  contains(2, source[2])

  for _, prefix in ipairs({ "a", "ab", "abc" }) do
    contains(1, "Text α + β = γ", {
      first = 1, last = 2, lines = { prefix .. " $beta$" }, cursor = 2,
    })
    contains(2, prefix .. " $beta$")
  end
  contains(1, "Text α + β = γ", { first = 1, last = 1, lines = { "Below" }, cursor = 2 })
  contains(2, "Below")
  contains(2, "Text α + β = γ", { first = 0, last = 0, lines = { "Above" }, cursor = 1 })
  contains(1, "Above")
  rpc("nvim_input", "<Down>")
  assert(vim.wait(500, function() return rpc("nvim_win_get_cursor", 0)[1] == 2 end))
  contains(2, source[1])
  contains(4, "abc β")
  source = { "Above", source[1], "Below", "abc $beta$", source[3], source[4], source[5], source[6] }
  assert(vim.deep_equal(rpc("nvim_buf_get_lines", 0, 0, -1, false), source))
  mode("n", "<Esc>")
  contains(2, "Text α + β = γ")

  rpc("nvim_win_set_cursor", 0, { 1, 0 })
  mode("i", "i")
  type_at("/", 1, "/Above")
  contains(2, "Text α + β = γ")
  type_at("*", 1, "/*Above")
  contains(2, source[2])
  type_at("<BS>", 1, "/Above")
  contains(2, "Text α + β = γ")
  type_at("<BS>", 1, "Above")
  mode("n", "<Esc>")

  run([[
    local math_display = require("typst.math")
    math_display.detach(0)
    vim.g.typst_test_reveal = "buffer"
    math_display.attach(0)
  ]])
  mode("i", "i")
  contains(2, source[2])
  contains(4, source[4])
  mode("n", "<Esc>")
  contains(2, "Text α + β = γ")

  run([[
    local math_display = require("typst.math")
    math_display.detach(0)
    vim.g.typst_test_reveal = "source"
    math_display.attach(0)
  ]])
  contains(2, source[2])
  contains(4, source[4])
  assert(vim.deep_equal(rpc("nvim_buf_get_lines", 0, 0, -1, false), source))
  assert(run("return vim.wo.conceallevel == 0 and vim.wo.concealcursor == ''"))

  run([[
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "$alpha$", "$gam$", "Notes" })
    vim.api.nvim_win_set_cursor(0, { 3, 0 })
    vim.g.typst_test_reveal = "line"
    require("typst.math").attach(0)
  ]])
  contains(1, "α")
  mode("i", "i")

  run([[
    local parser = vim.treesitter.get_parser(0, "typst")
    local parse = parser.parse
    local finish, blocking

    parser.parse = function(self, range, callback)
      if not callback then
        blocking = true
        return self:trees()
      end
      assert(not finish, "Started another parse while one was pending")
      finish = function() callback(nil, parse(self, range)) end
    end

    local function insert(row, col, text)
      vim.api.nvim_buf_set_text(0, row, col, row, col, { text })
      vim.api.nvim_exec_autocmds("TextChangedI", { buffer = 0 })
      vim.cmd("redraw!")
      assert(not blocking, "Renderer requested a blocking parse")
      assert(finish, "No callback parse requested")
      assert(vim.fn.screenstring(1, 1) == "α", "Untouched formula lost its rendering")
    end

    insert(2, 0, "x")
    insert(1, 4, "m")
    insert(1, 5, "a")
    finish()
    finish = nil
    vim.cmd("redraw")
    assert(vim.fn.screenstring(2, 1) == "γ", "Completed parse did not render the latest formula")

    insert(2, 1, "y")
    require("typst.math").detach(0)
    finish()
    vim.cmd("redraw")
    assert(vim.fn.screenstring(1, 1) == "$" and vim.fn.screenstring(2, 1) == "$",
      "Late parse completion rendered detached math")
    assert(vim.deep_equal(vim.api.nvim_buf_get_lines(0, 0, -1, false), { "$alpha$", "$gamma$", "xyNotes" }))
  ]])
end)
vim.fn.jobstop(child)
assert(ok, failure)
