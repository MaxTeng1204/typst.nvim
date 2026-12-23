local options = { enabled = true, packs = { "math" }, engine = "native" }
local saved_config = package.loaded["typst.config"]
local saved_snippets = package.loaded["typst.snippets"]
local saved_luasnip = package.loaded.luasnip
local saved_select = vim.ui.select
local saved_notify = vim.notify
package.loaded["typst.config"] = { get = function() return { snippets = options } end }
package.loaded["typst.snippets"] = nil

local snippets = require("typst.snippets")
local buf = vim.api.nvim_create_buf(true, false)
vim.api.nvim_set_current_buf(buf)
vim.cmd("noautocmd setlocal filetype=typst noswapfile")
vim.keymap.set({ "i", "s" }, "<Tab>", "<Nop>", { buffer = buf })
local tab = vim.fn.maparg("<Tab>", "i", false, true)

local items, choose
vim.ui.select = function(choices, picker_options, callback)
  items, choose = choices, callback
  assert(picker_options.format_item(items[1]) == items[1].trigger .. " (" .. items[1].pack .. ")")
end

snippets.pick()
assert(items[1].trigger == "equation")
for _, item in ipairs(items) do
  assert(item.pack == "math")
end
choose(nil)
assert(vim.api.nvim_get_current_line() == "")

snippets.pick()
local other = vim.api.nvim_create_buf(true, false)
vim.api.nvim_set_current_buf(other)
choose(items[1])
assert(vim.api.nvim_get_current_line() == "")
assert(vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == "")
vim.api.nvim_set_current_buf(buf)

snippets.pick()
vim.api.nvim_set_current_line("edit while picker is open")
choose(items[1])
assert(vim.api.nvim_get_current_line() == "edit while picker is open")
vim.api.nvim_set_current_line("")

snippets.pick()
choose(items[1])
assert(vim.api.nvim_get_current_line() == "$ x = y $")
assert(vim.snippet.active())
vim.snippet.stop()
assert(vim.deep_equal(vim.fn.maparg("<Tab>", "i", false, true), tab))

snippets.register({ trigger = "equation", pack = "math", body = "custom" })
snippets.pick()
assert(items[1].body == "custom")
snippets.register({ trigger = "equation", pack = "math", enabled = false })
snippets.pick()
assert(items[1].trigger == "fraction")
assert(not pcall(snippets.register, { trigger = "broken" }))

options.enabled = false
local notice
vim.notify = function(message) notice = message end
choose = nil
snippets.pick()
assert(not choose and notice == "Typst snippets are disabled")
options.enabled = true
options.engine = "luasnip"
local received
package.loaded.luasnip = { lsp_expand = function(body) received = body end }
vim.api.nvim_set_current_line("")
snippets.pick()
choose(items[1])
assert(received == items[1].body)

vim.ui.select = saved_select
vim.notify = saved_notify
package.loaded["typst.config"] = saved_config
package.loaded["typst.snippets"] = saved_snippets
package.loaded.luasnip = saved_luasnip
vim.api.nvim_buf_delete(buf, { force = true })
vim.api.nvim_buf_delete(other, { force = true })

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
local function input(keys)
  rpc("nvim_input", keys)
end
local function expect(line)
  assert(vim.wait(500, function() return rpc("nvim_get_current_line") == line end),
    ("expected %q, got %q"):format(line, rpc("nvim_get_current_line")))
end
local function start(text)
  input("<Esc>")
  assert(vim.wait(500, function() return rpc("nvim_get_mode").mode == "n" end))
  rpc("nvim_set_current_line", text)
  input("A")
  assert(vim.wait(500, function() return rpc("nvim_get_mode").mode == "i" end))
end

local ok, failure = pcall(function()
  run([[
    vim.o.runtimepath = ...
    vim.cmd("noautocmd setlocal filetype=typst")
    vim.bo.undolevels = 100
    package.loaded["typst.config"] = {
      get = function()
        return {
          snippets = {
            enabled = true, auto = true, packs = { "math", "greek", "calculus" },
            engine = vim.g.typst_test_engine,
          },
        }
      end,
    }
    require("typst.snippets").attach(0)
  ]], vim.o.runtimepath)

  start("$ ")
  input(";a")
  expect("$ alpha")
  input("<Esc>u")
  expect("$ ;a")

  start("$ ")
  run([[
    _G.typst_test_schedule = vim.schedule
    vim.schedule = function(callback) _G.typst_test_expand = callback end
  ]])
  input(";a+<BS>")
  expect("$ ;a")
  run([[
    vim.schedule = _G.typst_test_schedule
    assert(_G.typst_test_expand, "expected a pending auto expansion")
    _G.typst_test_expand()
  ]])
  expect("$ ;a")

  start("$ w")
  input("hat")
  expect("$ what")
  start("$ x")
  input("hat")
  expect("$ hat(x)")
  start("$ (a+(b+c))")
  input("sr")
  expect("$ (a+(b+c))^2")
  start("$ 2.5")
  input("sr")
  expect("$ 2.5^2")

  for _, prefix in ipairs({
    "ordinary prose ", "// $ ", "`$ ", "#let x = \"$ ", "$ \"text ", "$ #foo(\"text ",
    "$ (a+b ", "$ \\", "$ x/y + longword", "@label",
  }) do
    start(prefix)
    input(";a")
    expect(prefix .. ";a")
    -- Let the scheduled InsertCharPre callback finish before sending more input.
    run("vim.wait(20, function() return false end)")
    assert(rpc("nvim_get_current_line") == prefix .. ";a")
  end

  start("$ a/b + ")
  input(";r")
  expect("$ a/b + sqrt(x)")
  assert(run("return vim.snippet.active()"))

  start("$ ")
  run([[
    local snippets = require("typst.snippets")
    snippets.register({ pack = "greek", trigger = ";a", enabled = false })
    snippets.register({ pack = "greek", trigger = ";z", body = "alpha", auto = true })
  ]])
  input(";a")
  expect("$ ;a")
  start("$ ")
  input(";z")
  expect("$ alpha")

  if run("local available = pcall(require, 'luasnip'); return available") then
    start("$ ")
    run([[
      vim.g.typst_test_engine = "luasnip"
      local snippets = require("typst.snippets")
      snippets.detach(0)
      snippets.attach(0)
    ]])
    input(";r")
    expect("$ sqrt(x)")
    assert(run("return require('luasnip').in_snippet()"))
  end

  start("$ ")
  run("require('typst.snippets').detach(0)")
  input(";b")
  expect("$ ;b")
  run("vim.wait(20, function() return false end)")
  assert(rpc("nvim_get_current_line") == "$ ;b")
end)
vim.fn.jobstop(child)
assert(ok, failure)
