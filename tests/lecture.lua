if not vim.treesitter.language.add("typst") then return end

local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
local child = vim.fn.jobstart({ vim.v.progpath, "--clean", "--headless", "--embed", "-n", "-i", "NONE" },
  { rpc = true, cwd = dir })
assert(child > 0)

local function run(code, ...)
  return vim.rpcrequest(child, "nvim_exec_lua", code, { ... })
end
local function type_line(keys, expected)
  assert(vim.rpcrequest(child, "nvim_input", keys) > 0)
  assert(vim.wait(3000, function()
    return vim.rpcrequest(child, "nvim_get_current_line") == expected
  end), "Input stalled or changed unexpectedly")
end

local ok, failure = xpcall(function()
  run([[
    local root, rtp = ...
    vim.o.runtimepath = rtp
    vim.opt.runtimepath:prepend(root)
    assert(not package.loaded.typst)
    vim.cmd("edit notes.typ")
    assert(vim.fn.exists(":Typst") == 2)
    vim.cmd("Typst profile lecture")
  ]], vim.fn.getcwd(), vim.o.runtimepath)
  type_line("i$ ;a", "$ alpha")
  type_line(" + ;b", "$ alpha + beta")
  type_line(" $<Esc>", "$ alpha + beta $")
  assert(vim.wait(1000, function() return run("return vim.fn.mode()") == "n" end))
  run([[
    assert(not vim.uv.fs_stat("notes.typ") and vim.bo.modified)
    local s = require("typst").statusline.get()
    assert(s.profile == "lecture" and s.words > 0)
    local lines = {}
    for i = 1, 10000 do lines[i] = "= Heading " .. i .. " with $ alpha $" end
    vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
    vim.api.nvim_win_set_cursor(0, { 10000, 0 })
  ]])
  type_line("o", "")
  local text = string.rep("words ", 100)
  local start = vim.uv.hrtime()
  type_line(text, text)
  print(("600 input characters after 10,000 lines in %.1f ms"):format((vim.uv.hrtime() - start) / 1e6))
  assert(run('return vim.fn.filereadable("notes.typ")') == 0)
end, debug.traceback)
vim.fn.jobstop(child)
vim.fn.delete(dir, "rf")
assert(ok, failure)
