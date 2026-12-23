local api = vim.api
local citations = require("typst.citations")
local commands = require("typst.commands")
local config = require("typst.config")
local project = require("typst.project")
local temp = assert(vim.uv.fs_realpath(assert(vim.uv.fs_mkdtemp(vim.fn.tempname() .. "-XXXXXX"))))
local root = temp .. "/project"
local main = root .. "/main.typ"
local previous = api.nvim_get_current_buf()
local buf = vim.fn.bufadd(main)
local saved = {
  get = config.get,
  get_root = project.get_root,
  options = project.options,
  entry = project.entry,
  quiet_entry = project._entry,
  select = vim.ui.select,
  input = vim.ui.input,
  open = vim.ui.open,
  notify = vim.notify,
  clients = vim.lsp.get_clients,
  io_open = io.open,
}

local cfg = vim.deepcopy(config.get())
cfg.picker = "native"
cfg.lsp.enabled = false
cfg.citations = { enabled = true, files = {} }
config.get = function()
  return cfg
end
project.get_root = function()
  return root
end
project.options = function()
  return {}
end
project.entry = function(_, callback)
  callback(main)
end
project._entry = project.entry
vim.lsp.get_clients = function()
  return {}
end

local function select_key(key, count)
  return function(items, opts, callback)
    if count then
      assert(#items == count, vim.inspect(items))
    end
    for _, item in ipairs(items) do
      if item.key == key then
        assert(opts.format_item(item):find(key, 1, true))
        return callback(item)
      end
    end
    error("Citation absent from picker: " .. key)
  end
end

local function replace(line, text)
  api.nvim_buf_set_lines(buf, line - 1, line, false, { text })
end

local function integration(binary)
  local log = vim.lsp.log
  local level = log.get_level()
  log.set_level("off")
  vim.lsp.get_clients = saved.clients
  replace(3, "See @")
  local id = vim.lsp.start({
    name = "tinymist",
    cmd = { binary },
    root_dir = root,
    settings = { exportPdf = "never" },
    init_options = { exportPdf = "never" },
  }, { bufnr = buf })
  local client = id and vim.lsp.get_client_by_id(id)
  local ok, err = xpcall(function()
    assert(client and vim.wait(10000, function()
      return client.initialized
    end), "Tinymist failed to initialize")
    local params = {
      textDocument = vim.lsp.util.make_text_document_params(buf),
      position = { line = 2, character = 5 },
      context = { triggerKind = 1 },
    }
    local labels = {}
    local deadline = vim.uv.hrtime() + 10000000000
    repeat
      local response = client:request_sync("textDocument/completion", params, 1000, buf)
      local result = response and response.result
      for _, item in ipairs(result and (result.items or result) or {}) do
        labels[item.label] = item
      end
      if not labels.knuth1984 then
        vim.wait(100, function()
          return false
        end)
      end
    until labels.knuth1984 or vim.uv.hrtime() > deadline
    assert(labels.knuth1984 and labels.knuth1984.textEdit.newText == "knuth1984", vim.inspect(labels))
    assert(labels["Literate Programming"] and labels["section-label"], vim.inspect(labels))

    -- Only the live server can supply candidates when local discovery has no project.
    project.get_root = function()
      return root .. "/unrelated"
    end
    local selected = false
    vim.ui.select = function(items, opts, callback)
      assert(#items == 3, vim.inspect(items))
      for _, item in ipairs(items) do
        assert(item.key ~= "section-label")
        if item.key == "knuth1984" then
          assert(item.title == "Literate Programming" and item.source == nil)
          callback(item)
          selected = true
          return
        end
      end
    end
    api.nvim_win_set_cursor(0, { 3, 4 })
    vim.cmd("Typst citations")
    assert(vim.wait(5000, function()
      return selected
    end), "Tinymist citations did not reach the picker")
    assert(api.nvim_get_current_line() == "See @knuth1984")
  end, debug.traceback)
  if client then
    client:stop()
    vim.wait(1000, function()
      return vim.lsp.get_client_by_id(id) == nil
    end)
  end
  log.set_level(level)
  vim.lsp.get_clients = function()
    return {}
  end
  project.get_root = function()
    return root
  end
  assert(ok, err)
end

local chapter, other, split
local ok, err = xpcall(function()
  vim.fn.mkdir(root, "p")
  -- Exercise the real libraries without reading or editing the example document.
  for _, name in ipairs({ "references.bib", "papers.bib", "ignored.bib", "local.yml", "chapter.typ", "paper sample.pdf" }) do
    assert(vim.uv.fs_copyfile("tests/fixtures/citations/" .. name, root .. "/" .. name))
  end
  assert(vim.fn.writefile({
    "= Citation prototype", "", "See @castel2019.", "",
    "An ordinary document label. <section-label>", "", '#bibliography("references.bib")',
  }, main) == 0)
  vim.cmd("noautocmd call bufload(" .. buf .. ")")
  api.nvim_set_current_buf(buf)
  commands.attach(buf, cfg)
  citations.attach(buf)
  vim.ui.input = function(_, callback)
    callback("literate programming")
  end
  vim.ui.select = function(items, opts, callback)
    assert(#items == 3, vim.inspect(items))
    assert(opts.format_item(items[1]) == "Search citations…")
    vim.ui.select = select_key("knuth1984", 1)
    callback(items[1])
  end
  api.nvim_win_set_cursor(0, { 4, 0 })
  vim.cmd("Typst citations")
  assert(api.nvim_get_current_line() == "@knuth1984")

  replace(4, "")
  if vim.env.TYPST_TEST_TINYMIST then
    integration(vim.env.TYPST_TEST_TINYMIST)
  end

  replace(3, "See @kn.")
  api.nvim_win_set_cursor(0, { 3, 6 })
  vim.ui.select = select_key("knuth1984", 3)
  citations.pick()
  assert(api.nvim_get_current_line() == "See @knuth1984.")

  assert(vim.bo[buf].completefunc:find("typst.citations", 1, true))
  replace(4, "")
  api.nvim_win_set_cursor(0, { 4, 0 })
  vim.opt_local.completeopt = "menuone,noinsert,noselect"
  local keys = api.nvim_replace_termcodes("i@kn<C-x><C-u><C-n><C-y><Esc>", true, false, true)
  api.nvim_feedkeys(keys, "xt", false)
  assert(api.nvim_get_current_line() == "@knuth1984", api.nvim_get_current_line())

  local notice
  vim.notify = function(message)
    notice = message
  end
  local bib = root .. "/references.bib"
  local original = table.concat(vim.fn.readfile(bib, "b"), "\n")
  local mtime = vim.uv.fs_stat(bib).mtime.sec - 2
  assert(vim.uv.fs_utime(bib, mtime, mtime))
  local reads = 0
  io.open = function(path, ...)
    if path == bib then reads = reads + 1 end
    return saved.io_open(path, ...)
  end
  vim.ui.select = select_key("knuth1984", 3)
  citations.info()
  citations.info()
  assert(reads == 1 and notice:find("Literate Programming", 1, true))
  local function replace_bib(title)
    local text = original:gsub("Literate Programming", title)
    assert(vim.fn.writefile(vim.split(text, "\n", { plain = true }), bib, "b") == 0)
  end
  replace_bib("Expanded title")
  assert(vim.uv.fs_utime(bib, mtime, mtime))
  citations.info()
  assert(reads == 2 and notice:find("Expanded title", 1, true))
  replace_bib("Same size edit")
  assert(vim.uv.fs_utime(bib, mtime + 2, mtime + 2))
  citations.info()
  assert(reads == 3 and notice:find("Same size edit", 1, true))
  replace_bib("Literate Programming")
  io.open = saved.io_open

  cfg.citations.files = { root .. "/papers.bib" }
  project.options = function()
    return { bibliography = { files = { root .. "/local.yml" } } }
  end
  vim.ui.select = select_key("yaml2021", 5)
  citations.info()
  assert(notice:find("Structured Bibliography Data", 1, true), notice)
  project.options = function()
    return {}
  end
  local outside = temp .. "/outside.bib"
  assert(vim.fn.writefile({ "@article{outside, title = {Outside the project}}" }, outside) == 0)
  vim.uv.fs_symlink(outside, root .. "/escape.bib")
  api.nvim_buf_set_lines(buf, 6, -1, false, {
    '/* outside // /* inner #bibliography("ignored.bib") */ comment */',
    '`#bibliography("ignored.bib")`',
    '#bibliography(("/references.bib", "local.yml", "escape.bib"))',
  })
  citations.detach(buf)
  citations.attach(buf)
  chapter = vim.fn.bufadd(root .. "/chapter.typ")
  vim.cmd("noautocmd call bufload(" .. chapter .. ")")
  api.nvim_set_current_buf(chapter)
  commands.attach(chapter, cfg)
  local complete_entry
  project._entry = function(_, callback, interactive)
    assert(interactive == false)
    complete_entry = callback
  end
  citations.attach(chapter)
  complete_entry(main)
  assert(citations.complete(0, "kn")[1].menu == "Literate Programming")
  project._entry = project.entry

  vim.ui.input = function(_, callback)
    callback("hopper, grace")
  end
  vim.ui.select = function(items, opts, callback)
    assert(#items == 5, vim.inspect(items))
    for _, item in ipairs(items) do
      if item.key == "knuth1984" then
        assert(item.title == "Literate Programming")
      end
    end
    vim.ui.select = select_key("yaml2021", 1)
    callback(items[1])
  end
  vim.cmd("Typst citations info")
  assert(notice:find("Structured Bibliography Data", 1, true), notice)
  assert(notice:find("2021", 1, true) and notice:find("https://example.com/metadata", 1, true), notice)

  vim.ui.select = select_key("shared2022", 5)
  local opened
  vim.ui.open = function(path)
    opened = path
    return true
  end
  citations.open()
  assert(opened == root .. "/paper sample.pdf", tostring(opened))

  local choose
  vim.ui.select = function(items, _, callback)
    for _, item in ipairs(items) do
      if item.key == "knuth1984" then
        choose = function() callback(item) end
        return
      end
    end
    error("Expected a candidate for the delayed picker")
  end
  local origin = api.nvim_get_current_win()
  local function delayed()
    choose = nil
    citations.pick()
    assert(choose)
  end
  local function unchanged()
    choose()
    assert(api.nvim_buf_get_lines(chapter, 0, 1, false)[1] == "= Chapter")
  end

  delayed()
  api.nvim_win_set_cursor(origin, { 1, 2 })
  unchanged()

  delayed()
  split = api.nvim_open_win(chapter, true, { split = "below", win = origin })
  unchanged()
  api.nvim_win_close(split, true)
  split = nil

  delayed()
  other = api.nvim_create_buf(false, true)
  api.nvim_set_current_buf(other)
  unchanged()
  api.nvim_set_current_buf(chapter)

  delayed()
  api.nvim_buf_set_name(chapter, root .. "/renamed.typ")
  unchanged()
  api.nvim_buf_set_name(chapter, root .. "/chapter.typ")

  delayed()
  api.nvim_buf_set_lines(chapter, 0, 1, false, { "= Chapter" })
  unchanged()

  local resume
  project.entry = function(_, callback)
    resume = callback
  end
  vim.ui.select = function()
    error("Discard a picker if the source changed while resolving the entry")
  end
  citations.pick()
  api.nvim_buf_set_lines(chapter, 0, 1, false, { "Changed" })
  resume(main)

  citations.detach(chapter)
  vim.bo[chapter].completefunc = "ExampleCompletion"
  citations.attach(chapter)
  citations.detach(chapter)
  assert(vim.bo[chapter].completefunc == "ExampleCompletion")
  api.nvim_set_current_buf(buf)
  citations.detach(buf)
  assert(vim.bo[buf].completefunc == "")
end, debug.traceback)

if split and api.nvim_win_is_valid(split) then
  api.nvim_win_close(split, true)
end
if chapter then
  citations.detach(chapter)
  commands.detach(chapter)
  api.nvim_buf_delete(chapter, { force = true })
end
if other then
  api.nvim_buf_delete(other, { force = true })
end
citations.detach(buf)
commands.detach(buf)
config.get = saved.get
project.get_root, project.options, project.entry, project._entry = saved.get_root, saved.options, saved.entry, saved.quiet_entry
vim.ui.select, vim.ui.input, vim.ui.open = saved.select, saved.input, saved.open
vim.notify = saved.notify
vim.lsp.get_clients = saved.clients
io.open = saved.io_open
api.nvim_set_current_buf(previous)
api.nvim_buf_delete(buf, { force = true })
vim.fn.delete(temp, "rf")
assert(ok, err)
