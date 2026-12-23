local tinymist = vim.env.TYPST_TEST_TINYMIST
local cli = vim.env.TYPST_TEST_TYPST
if not tinymist and not cli then
  return
end
for _, binary in pairs({ tinymist = tinymist, cli = cli }) do
  assert(vim.fn.executable(binary) == 1, "Workflow executable unavailable: " .. binary)
end

local api = vim.api
local typst = require("typst")
local health = require("typst.health")
local root = assert(vim.uv.fs_realpath(assert(vim.uv.fs_mkdtemp(vim.fn.tempname() .. "-XXXXXX"))))
local initial_buf = api.nvim_get_current_buf()
local saved_path = vim.env.PATH
local saved_package_path = vim.env.TYPST_PACKAGE_PATH
local saved_cache_path = vim.env.TYPST_PACKAGE_CACHE_PATH
local saved_select, saved_input = vim.ui.select, vim.ui.input
local saved_executable = health._tinymist_executable
local saved_log = vim.lsp.log.get_level()
local saved_hidden = vim.o.hidden

local function write(file, lines)
  vim.fn.mkdir(vim.fs.dirname(file), "p")
  assert(vim.fn.writefile(lines, file) == 0)
end

local function edit(file)
  vim.cmd.edit(vim.fn.fnameescape(file))
  assert(vim.bo.filetype == "typst" and vim.fn.exists(":Typst") == 2)
end

local function await(message, condition, milliseconds)
  assert(vim.wait(milliseconds or 10000, condition), message)
end

local function compile(expected)
  vim.cmd("Typst compile")
  await("Compile did not reach " .. expected, function()
    return typst.compile.status() == expected
  end, 30000)
end

local function pdf(file)
  local bytes = vim.fn.readfile(file, "b")
  assert(bytes[1] and bytes[1]:match("^%%PDF%-"), "Invalid PDF: " .. file)
  return bytes
end

local function live_preview()
  local dir = root .. "/preview project"
  local chapter = dir .. "/chapters/a.typ"
  local output = dir .. "/build/paper.pdf"
  write(dir .. "/.typst.nvim.toml", { "[project]", 'main = "paper.typ"', 'output = "build"' })
  write(dir .. "/paper.typ", { "= Title", '#include "chapters/a.typ"' })
  write(chapter, { "Original $ alpha + beta = gamma $" })
  local opens, updates = 0, 0
  local initial_pdf, opened_path, updated_path, updated_handle
  typst.preview.register("workflow-test", {
    open = function(path)
      opens = opens + 1
      opened_path = path
      initial_pdf = pdf(path)
      return path
    end,
    update = function(handle, path)
      updates = updates + 1
      updated_handle, updated_path = handle, path
    end,
  })
  local opts = { profile = "lecture", preview = { backend = "workflow-test", update = "on_type", delay = 100 } }
  typst.setup(opts)
  edit(chapter)
  local function client_id()
    local clients = vim.lsp.get_clients({ bufnr = 0, name = "tinymist" })
    return #clients == 1 and clients[1].initialized and clients[1].id
  end
  await("Tinymist failed to attach", client_id)
  local id = client_id()
  typst.setup(opts)
  assert(client_id() == id, "Setup did not reuse the attached Tinymist client")
  assert(typst.project.get_root() == dir)
  compile("success")
  pdf(output)

  vim.cmd("Typst preview")
  await("Preview did not open a PDF", function() return initial_pdf ~= nil end, 30000)
  api.nvim_buf_set_lines(0, 0, -1, false, { "Unsaved chapter", "#pagebreak()", "Second page" })
  api.nvim_exec_autocmds("TextChanged", { buffer = 0 })
  await("Preview did not refresh unsaved source", function() return updates > 0 end, 30000)
  assert(opens == 1 and updated_path == output and updated_handle == output)
  assert(not vim.deep_equal(pdf(output), initial_pdf))
  assert(vim.bo.modified and vim.fn.readfile(chapter)[1] == "Original $ alpha + beta = gamma $")
  vim.cmd("Typst pin")
  await("Pin did not retarget preview", function() return opened_path == dir .. "/build/chapters/a.pdf" end)
  vim.cmd("Typst unpin")
  await("Unpin did not restore the configured entry", function() return opened_path == output end)
  assert(opens == 3 and client_id() == id and vim.bo.modified)
  vim.cmd("Typst preview stop")
  assert(typst.preview.status() == "stopped")
end

local function local_template()
  local template = root .. "/packages/local/demo/1.0.0"
  local target = root .. "/output test"
  write(template .. "/typst.toml", {
    "[package]", 'name = "demo"', 'version = "1.0.0"', 'entrypoint = "lib.typ"',
    "[template]", 'path = "template"', 'entrypoint = "main.typ"',
  })
  write(template .. "/template/main.typ", { "= $ alpha $" })
  write(template .. "/lib.typ", {})
  typst.setup({ lsp = { enabled = false }, picker = "native" })
  edit(root .. "/template-picker.typ")
  vim.ui.select = function(items, _, callback)
    assert(vim.tbl_contains(items, "@local/demo:1.0.0"), vim.inspect(items))
    callback("@local/demo:1.0.0")
  end
  vim.ui.input = function(_, callback) callback(target) end
  vim.cmd("Typst template")
  await("Local template did not initialize", function() return vim.uv.fs_stat(target .. "/main.typ") ~= nil end)
  edit(target .. "/main.typ")
  assert(api.nvim_get_current_line() == "= $ alpha $")
  compile("success")
  local original = pdf(target .. "/main.pdf")
  api.nvim_set_current_line("#missing_symbol()")
  vim.cmd.write()
  compile("error")
  assert(vim.deep_equal(original, pdf(target .. "/main.pdf")), "A failed compile replaced the last good PDF")
end

local function thesis()
  local dir = root .. "/thesis"
  local includes = { '#set heading(numbering: "1.")' }
  for chapter = 1, 35 do
    local path = ("chapters/%d.typ"):format(chapter)
    local lines = { ("= Title %d <ch%d>"):format(chapter, chapter) }
    vim.list_extend(lines, vim.fn["repeat"]({ "One line with $ alpha + beta = gamma $. See @ch1." }, 250))
    write(dir .. "/" .. path, lines)
    includes[#includes + 1] = '#include "' .. path .. '"'
  end
  write(dir .. "/main.typ", includes)
  typst.setup({ profile = "lecture", lsp = { enabled = false }, picker = "native" })
  edit(dir .. "/chapters/2.typ")
  local count
  vim.ui.select = function(items, _, callback)
    count = #items
    callback(nil)
  end
  vim.cmd("Typst outline heading")
  await("Thesis outline did not open", function() return count ~= nil end)
  assert(count == 35, "Expected 35 headings, got " .. count)
  compile("success")
  pdf(dir .. "/main.pdf")
end

local ok, failure = xpcall(function()
  vim.lsp.log.set_level("off")
  vim.o.hidden = true
  api.nvim_set_current_buf(api.nvim_create_buf(true, false))
  vim.env.TYPST_PACKAGE_PATH = root .. "/packages"
  vim.env.TYPST_PACKAGE_CACHE_PATH = root .. "/cache"
  if cli then
    vim.env.PATH = vim.fs.dirname(cli) .. (vim.fn.has("win32") == 1 and ";" or ":") .. saved_path
    assert(vim.uv.fs_realpath(vim.fn.exepath("typst")) == vim.uv.fs_realpath(cli), "Typst CLI must be named typst")
  end
  health._tinymist_executable = function() return tinymist end
  if tinymist then
    live_preview()
  end
  if cli then
    health._tinymist_executable = function() end
    local_template()
  end
  thesis()
end, debug.traceback)

for _, buf in ipairs(api.nvim_list_bufs()) do
  if vim.startswith(api.nvim_buf_get_name(buf), root .. "/") then
    typst.detach(buf)
    api.nvim_buf_delete(buf, { force = true })
  end
end
if api.nvim_buf_is_valid(initial_buf) then
  api.nvim_set_current_buf(initial_buf)
end
typst.setup({})
health._tinymist_executable = saved_executable
vim.lsp.log.set_level(saved_log)
vim.env.PATH = saved_path
vim.env.TYPST_PACKAGE_PATH = saved_package_path
vim.env.TYPST_PACKAGE_CACHE_PATH = saved_cache_path
vim.ui.select, vim.ui.input = saved_select, saved_input
vim.o.hidden = saved_hidden
vim.fn.delete(root, "rf")
assert(ok, failure)
