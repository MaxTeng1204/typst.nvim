local api = vim.api
local compile = require("typst.compile")
local original_project = package.loaded["typst.project"]
local original_config = package.loaded["typst.config"]
local original_command = compile._tinymist_command
local original_notify = vim.notify
local original_system = vim.system
local dir = assert(vim.uv.fs_mkdtemp(vim.fs.joinpath(vim.fn.getcwd(), ".typst-compile-XXXXXX")))
dir = vim.uv.fs_realpath(dir)
local entry = vim.fs.joinpath(dir, "paper.typ")
local chapter = vim.fs.joinpath(dir, "chapter.typ")
local build = vim.fs.joinpath(dir, "build result")
local pdf = vim.fs.joinpath(build, "paper.pdf")
local enabled = true
local messages = {}
local events = {}
local group = api.nvim_create_augroup("TypstCompileTest", { clear = true })
local initial_buf = api.nvim_get_current_buf()
local buf
local extra_buffers = {}

local function await_status(status)
  assert(vim.wait(10000, function()
    return compile.status(buf) == status
  end), vim.inspect(messages))
end

local function test_compiler(tinymist, cli)
  compile._tinymist_command = function()
    return tinymist and { tinymist } or nil
  end
  local old_path = vim.env.PATH
  if cli then
    vim.env.PATH = vim.fs.dirname(cli) .. (vim.fn.has("win32") == 1 and ";" or ":") .. old_path
  end
  local ok, err = pcall(function()
    local compiled
    compile.pdf(buf, function(path)
      compiled = path
    end)
    await_status("success")
    assert(compiled == pdf)
    assert(vim.fn.readfile(pdf, "b", 1)[1]:match("^%%PDF"))
    assert(events[#events].success and events[#events].entry == entry)

    local prefix = "🧮 αβ #"
    local invalid = { prefix .. "missing_symbol()" }
    vim.fn.writefile(invalid, chapter)
    api.nvim_buf_set_lines(buf, 0, -1, false, invalid)
    vim.bo[buf].modified = false
    local previous = table.concat(vim.fn.readfile(pdf, "b"), "\n")
    compile.pdf(buf, function()
      error("Callback ran for a failed compile")
    end)
    await_status("error")
    assert(table.concat(vim.fn.readfile(pdf, "b"), "\n") == previous)
    local diagnostic = vim.diagnostic.get(buf)[1]
    assert(diagnostic.message:find("missing_symbol", 1, true))
    assert(diagnostic.col == #prefix, vim.inspect(diagnostic))
    assert(events[#events].success == false)

    if tinymist then
      api.nvim_buf_set_lines(buf, 0, -1, false, { "Unsaved chapter", "#pagebreak()", "Second page" })
      assert(vim.bo[buf].modified)
      compile.pdf(buf)
      await_status("success")
      assert(vim.deep_equal(vim.fn.readfile(chapter), invalid))
      assert(#vim.diagnostic.get(buf) == 0)
      if vim.fn.executable("pdfinfo") == 1 then
        assert(vim.wait(5000, function()
          return compile.pages(buf) == 2
        end))
      end
    end
    assert(#vim.fn.glob(vim.fs.joinpath(build, ".typst-nvim-*"), false, true) == 0)
  end)
  vim.env.PATH = old_path
  assert(ok, err)
end

local function test_jobs()
  local requests = {}
  compile._tinymist_command = function() return { "mock-typst-compiler" } end
  vim.system = function(argv, _, callback)
    if argv[1] == "pdfinfo" then
      callback({ code = 1 })
      return {}
    end
    local request = { temp = argv[#argv], callback = callback }
    requests[#requests + 1] = request
    return { kill = function() request.killed = true end }
  end

  local function new_buffer()
    local source = api.nvim_create_buf(true, false)
    extra_buffers[#extra_buffers + 1] = source
    return source
  end
  local function source(subdir)
    local parent = vim.fs.joinpath(dir, subdir)
    vim.fn.mkdir(parent, "p")
    local path = vim.fs.joinpath(parent, "main.typ")
    vim.fn.writefile({ "Source" }, path)
    return path
  end
  local function request(source_buf, file, sequence, callback)
    return compile._pdf(source_buf, file, { sequence = sequence, unsaved = false, quiet = true }, callback)
  end
  local function complete(index, text)
    local job = requests[index]
    assert(job and not job.killed)
    vim.fn.writefile({ text }, job.temp)
    job.callback({ code = 0 })
  end

  local left, right = source("part [1]/left"), source("right")
  local first, second = new_buffer(), new_buffer()
  local old, latest = compile._sequence(), compile._sequence()
  local left_pdf, right_pdf
  request(first, left, latest, function(path) left_pdf = path end)
  request(second, right, compile._sequence(), function(path) right_pdf = path end)
  assert(#requests == 2)

  -- Wiping the owner must keep the original job live and its sequence current.
  api.nvim_buf_delete(first, { force = true })
  local observer = new_buffer()
  assert(request(observer, left, old, function() error("stale request ran") end) == nil)
  assert(compile.status(observer) == "compiling" and #requests == 2)
  complete(1, "Left PDF")
  complete(2, "Right PDF")
  assert(vim.wait(1000, function() return left_pdf and right_pdf end))
  assert(left_pdf == vim.fs.joinpath(build, "part [1]/left/main.pdf"))
  assert(right_pdf == vim.fs.joinpath(build, "right/main.pdf"))
  assert(vim.fn.readfile(left_pdf)[1] == "Left PDF")
  assert(vim.fn.readfile(right_pdf)[1] == "Right PDF")

  -- Once the last buffer is wiped, the completed job no longer owns that output.
  api.nvim_buf_delete(observer, { force = true })
  local reopened = new_buffer()
  request(reopened, left, old, function() end)
  assert(#requests == 3 and compile.status(reopened) == "compiling")
  api.nvim_buf_delete(reopened, { force = true })
  complete(3, "Reopened PDF")
  assert(vim.wait(1000, function() return vim.fn.readfile(left_pdf)[1] == "Reopened PDF" end))
  request(new_buffer(), left, old - 1, function() end)
  assert(#requests == 4)
  complete(4, "Final PDF")
  assert(vim.wait(1000, function() return vim.fn.readfile(left_pdf)[1] == "Final PDF" end))

  local outside = vim.fs.joinpath(dir, "outside-build")
  vim.fn.mkdir(outside, "p")
  local linked = source("linked")
  if vim.uv.fs_symlink(outside, vim.fs.joinpath(build, "linked"), { dir = true }) then
    local failure
    request(new_buffer(), linked, compile._sequence(), function(_, err) failure = err end)
    assert(failure and failure:find("symbolic link", 1, true) and #requests == 4)
    assert(not vim.uv.fs_stat(vim.fs.joinpath(outside, "main.pdf")))
  end
  vim.system = original_system
end

local ok, failure = pcall(function()
  vim.notify = function(message)
    table.insert(messages, message)
  end
  package.loaded["typst.project"] = {
    entry = function(_, callback) callback(entry) end,
    get_root = function() return dir end,
    options = function() return { project = { output = build } } end,
  }
  package.loaded["typst.config"] = {
    get = function() return { compile = { enabled = enabled } } end,
  }
  api.nvim_create_autocmd("User", {
    group = group,
    pattern = "TypstCompileFinished",
    callback = function(args) table.insert(events, args.data) end,
  })

  vim.fn.writefile({ "= Paper", '#include "chapter.typ"' }, entry)
  vim.fn.writefile({ "Saved chapter" }, chapter)
  buf = vim.fn.bufadd(chapter)
  vim.cmd("noautocmd call bufload(" .. buf .. ")")
  assert(compile.status(buf) == "idle" and compile.pages(buf) == nil)

  enabled = false
  compile.pdf(buf)
  assert(compile.status(buf) == "error" and messages[#messages]:find("disabled", 1, true))
  assert(vim.fn.isdirectory(build) == 0)
  enabled = true

  local tinymist = vim.env.TYPST_TEST_TINYMIST
  local typst = vim.env.TYPST_TEST_TYPST
  if typst and vim.fn.executable(typst) == 1 then
    test_compiler(nil, typst)
    vim.fn.writefile({ "Saved chapter" }, chapter)
    api.nvim_buf_set_lines(buf, 0, -1, false, { "Saved chapter" })
    vim.bo[buf].modified = false
  end
  if tinymist and vim.fn.executable(tinymist) == 1 then
    test_compiler(tinymist)
  end
  test_jobs()
end)

api.nvim_del_augroup_by_id(group)
vim.system = original_system
for _, extra in ipairs(extra_buffers) do
  if api.nvim_buf_is_valid(extra) then api.nvim_buf_delete(extra, { force = true }) end
end
if buf and api.nvim_buf_is_valid(buf) then
  api.nvim_buf_delete(buf, { force = true })
end
if api.nvim_buf_is_valid(initial_buf) then
  api.nvim_set_current_buf(initial_buf)
end
vim.fn.delete(dir, "rf")
package.loaded["typst.project"] = original_project
package.loaded["typst.config"] = original_config
compile._tinymist_command = original_command
vim.notify = original_notify
assert(ok, failure)
