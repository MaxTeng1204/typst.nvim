local child = vim.fn.jobstart({ vim.v.progpath, "--clean", "--headless", "--embed", "-n", "-i", "NONE" }, { rpc = true })
assert(child > 0)

local function rpc(method, ...)
  return vim.rpcrequest(child, method, ...)
end

local function run(code, ...)
  return rpc("nvim_exec_lua", code, { ... })
end

local function input(keys, condition)
  assert(rpc("nvim_input", keys) > 0)
  assert(vim.wait(1000, condition), "Unexpected result for " .. keys .. ": " .. run("return vim.api.nvim_get_current_line()"))
end

local function mode(wanted)
  return function() return rpc("nvim_get_mode").mode == wanted end
end

local function line(wanted)
  return function() return rpc("nvim_get_current_line") == wanted end
end

local ok, failure = xpcall(function()
  run([[
    vim.o.runtimepath = ...
    vim.opt.runtimepath:prepend(vim.fn.getcwd())
    keys = require("typst.snippet_keys")
    assert(keys.normalize("Ctrl-a") == "<C-A>")
    assert(keys.normalize("Ctrl-Shift-a") == "<C-S-A>")
    assert(keys.normalize("<A-r>") == "<M-r>")
    assert(keys.normalize("<C-i>") == "<Tab>")
    assert(keys.normalize("α") == "α" and keys.normalize("<") == "<lt>")
    for _, key in ipairs({ "", "gg", "<Esc>", "<C-[>", "Ctrl-c", "<C-\\>", "<C-g>", "<Cmd>", "<Nop>", "<Plug>(x)",
      "<Ignore>", "<C-frobnicate>", "<Tab>x", "<LeftMouse>", "\\n" }) do
      assert(not keys.normalize(key), key)
    end
    settings = { mappings = { enabled = true }, editing = { enabled = true, matrix = true, auto_delete = true,
      fraction = true, tabout = true, keys = {}, closers = { ")" } } }
    options = { enabled = true, visual_keys = true, tab = true }
    rules = { { triggerKey = "<F5>" }, { trigger = "U", visual = true }, { triggerKey = "<M-r>", visual = true } }
    package.loaded["typst.config"] = { get = function() return settings end }
    calls = {}
    function record(action)
      table.insert(calls, action)
      return action == success
    end
    package.loaded["typst.editing"] = { run = function(action, key) return record(key and action .. key or action) end }
    package.loaded["typst.snippets"] = {
      external_active = function() return external or vim.snippet.active() end,
      expand = function(key) return record(key and "keyed " .. key or "expand") end,
      jump = function(direction) return record(direction == 1 and "next" or "prev") end,
      visual = function(key, selection)
        if not record("wrap " .. key) then return false end
        last_selection = selection
        vim.cmd.normal({ args = { vim.keycode("<Esc>") }, bang = true })
        vim.api.nvim_buf_set_text(0, selection.srow, selection.scol, selection.erow, selection.ecol, { "wrapped" })
        return true
      end,
    }
    function attach() keys.attach(vim.api.nvim_get_current_buf(), rules, options) end
    function mapped(lhs, mode) return vim.fn.maparg(lhs, mode, false, true).buffer == 1 end
    function check_calls(expected)
      assert(vim.deep_equal(expected, calls), vim.inspect(calls))
      calls = {}
    end
    for _, action in ipairs({ "delete", "expand", "next", "prev", "fraction", "inner", "row", "cell", "exit",
      "forward", "backward", "close" }) do settings.editing.keys[action] = "<F5>" end
    attach()
  ]], vim.o.runtimepath)

  local order = { "delete", "keyed <F5>", "expand", "next", "prev", "fraction", "inner", "row", "cell",
    "exit", "forward", "backward", "close<F5>" }
  input("i", mode("i"))
  for i, action in ipairs(order) do
    run("success = ...", action)
    input("<F5>", function() return run("return #calls") == i end)
    run("check_calls(...)", vim.list_slice(order, 1, i))
  end
  run("success = nil")
  input("<F5>", function() return run("return #calls") == #order end)
  run("check_calls(...)", order)
  input("<Esc>", mode("n"))

  run([[
    settings.editing.keys = {}
    attach()
    assert(mapped("<Tab>", "i") and mapped("<Tab>", "s"))
    assert(mapped("U", "x") and not mapped("U", "s") and mapped("<M-r>", "s"))
    assert(not mapped("o", "n"))
    vim.api.nvim_set_current_line("")
    vim.bo.expandtab, vim.bo.softtabstop, vim.bo.shiftwidth = true, 2, 2
    package.loaded["blink.cmp"] = { is_visible = function() return true end }
  ]])
  input("i<Tab>", line("  "))
  run("check_calls({}); package.loaded['blink.cmp'] = nil")
  input("<Esc>", mode("n"))

  run("vim.api.nvim_set_current_line('')")
  input("i", mode("i"))
  run("vim.snippet.expand('${1:one} ${2:two}$0')")
  assert(vim.wait(1000, mode("s")))
  input("<Tab>", function() return rpc("nvim_win_get_cursor", 0)[2] >= 4 end)
  input("<S-Tab>", function() return rpc("nvim_win_get_cursor", 0)[2] < 4 end)
  run("check_calls({}); vim.snippet.stop()")
  input("<Esc>", mode("n"))

  run([[
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "xα", "βy" })
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    success = "wrap U"
  ]])
  input("vklU", line("xwrappedy"))
  run([[
    check_calls({ "wrap U" })
    assert(vim.deep_equal(last_selection, {
      srow = 0, scol = 1, erow = 1, ecol = 2, text = "α\nβ", original = "α\nβ",
    }), vim.inspect(last_selection))
    success = nil
    vim.api.nvim_set_current_line("hello")
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
  ]])
  input("vllU", line("HELlo"))
  run("check_calls({ 'wrap U' })")

  run([[
    options.visual_keys = false
    options.tab = false
    settings.editing.keys = { open_row = "o" }
    vim.keymap.set("i", "<F5>x", "<Nop>")
    vim.keymap.set("x", "<M-r>", "<Nop>", { buffer = 0 })
    attach()
    assert(not mapped("U", "x") and mapped("<Plug>(TypstSnippetVisual-U)", "x"))
    assert(not mapped("<Tab>", "i") and not mapped("<Tab>", "s"))
    assert(not mapped("<F5>", "i") and mapped("o", "n"))
    assert(#keys.status().skipped == 2, vim.inspect(keys.status()))
  ]])
  input("o", mode("i"))
  run("check_calls({ 'open_row' })")
  input("<Esc>", mode("n"))

  run([[
    vim.keymap.set("n", "o", "<Nop>", { buffer = 0 })
    settings.mappings.enabled = false
    attach()
    assert(mapped("o", "n") and vim.fn.maparg("o", "n") == "<Nop>")
    assert(mapped("<Plug>(TypstSnippetExpand)", "i") and not mapped("<CR>", "i"))
    keys.detach(vim.api.nvim_get_current_buf())
    assert(mapped("o", "n") and not mapped("<Plug>(TypstSnippetExpand)", "i"))
    assert(not mapped("<Plug>(TypstSnippetVisual-U)", "x"))
  ]])
end, debug.traceback)

vim.fn.jobstop(child)
assert(ok, failure)
