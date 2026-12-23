local config = require("typst.config")
local project = require("typst.project")
local uv, fs, api = vim.uv, vim.fs, vim.api
local original = {
  stat = uv.fs_stat,
  realpath = uv.fs_realpath,
  dir = fs.dir,
  open = io.open,
  clients = vim.lsp.get_clients,
  picker = package.loaded["typst.picker"],
  notify = vim.notify,
}

local root = "/typst-project-test"
local toml = [[
[project]
main = "thesis.typ"
output = 'build'
[preview]
backend = "skim"
[editing]
profile = "thesis"
[bibliography]
files = [
  "references # selected.bib", # a comment
  "extra.bib",
]
]]
local tree = {
  [root .. "/book/.typst.nvim.toml"] = toml,
  [root .. "/book/thesis.typ"] = "",
  [root .. "/book/alternative.typ"] = "",
  [root .. "/book/main.typ"] = "",
  [root .. "/book/chapters"] = true,
  [root .. "/repo/.git"] = true,
  [root .. "/repo/one"] = true,
  [root .. "/repo/two"] = true,
  [root .. "/repo/nested"] = true,
  [root .. "/repo/nested/typst.toml"] = "",
  [root .. "/repo/nested/main.typ"] = "",
  [root .. "/repo/one/main.typ"] = "",
  [root .. "/repo/two/main.typ"] = "",
  [root .. "/repo/tinymist.typ"] = "",
  [root .. "/branches/.git"] = true,
  [root .. "/branches/main.typ"] = "",
  [root .. "/branches/one"] = true,
  [root .. "/branches/one/main.typ"] = "",
  [root .. "/branches/two"] = true,
  [root .. "/branches/two/main.typ"] = "",
  [root .. "/other/typst.toml"] = "",
  [root .. "/other/examples"] = true,
  [root .. "/other/examples/main.typ"] = "",
  [root .. "/bad/.typst.nvim.toml"] = '[project]\nmain = "../escape.typ"\n',
}
local scans, selection_calls, warnings = 0, 0, 0
local picker_choice
local clients = {}
local buffers = {}
local previous_buffer = api.nvim_get_current_buf()
local function buffer(path)
  local buf = api.nvim_create_buf(false, false)
  buffers[#buffers + 1] = buf
  api.nvim_buf_set_name(buf, root .. path)
  return buf
end

uv.fs_stat = function(path)
  local value = tree[path]
  if value ~= nil then
    return { type = value == true and "directory" or "file" }
  end
  if path:sub(1, #root) ~= root then
    return original.stat(path)
  end
end
uv.fs_realpath = function(path)
  if path:sub(1, #root) == root then
    return path
  end
  return original.realpath(path)
end
fs.dir = function(path)
  scans = scans + 1
  local entries = {}
  for child, value in pairs(tree) do
    if fs.dirname(child) == path then
      entries[#entries + 1] = { fs.basename(child), value == true and "directory" or "file" }
    end
  end
  local index = 0
  return function()
    index = index + 1
    if entries[index] then
      return unpack(entries[index])
    end
  end
end
io.open = function(path, ...)
  if type(tree[path]) == "string" then
    return { read = function() return tree[path] end, close = function() end }
  end
  return original.open(path, ...)
end
vim.lsp.get_clients = function(filter)
  return clients[filter.bufnr] or {}
end
vim.notify = function()
  warnings = warnings + 1
end
package.loaded["typst.picker"] = {
  select = function(items, opts, callback)
    selection_calls = selection_calls + 1
    assert(picker_choice, "Unexpected entry picker")
    picker_choice(items, opts, callback)
  end,
}

local ok, err = pcall(function()
  config.setup({ profiles = { thesis = { math = { enabled = true } } } })
  local chapter = buffer("/book/chapters/unsaved.typ")
  local repo = buffer("/repo/notes.typ")
  local other = buffer("/other/draft.typ")
  local bad = buffer("/bad/bad.typ")
  local function entry(buf)
    local result, source
    project.entry(buf, function(path, kind) result, source = path, kind end)
    return result, source
  end

  assert(project.get_root(chapter) == root .. "/book")
  assert(project.options(chapter).project.output == root .. "/book/build")
  assert(project.options(chapter).bibliography.files[1] == root .. "/book/references # selected.bib")
  assert(config.get(chapter).profile == "thesis" and config.get(chapter).math.enabled)
  assert(config.get(chapter).preview.backend == "skim")
  assert(config.get(chapter).citations.files[2] == root .. "/book/extra.bib")
  assert(config.get(other).profile == "default")
  assert(config.toggle(chapter) and config.get(chapter).snippets.auto and not config.get(other).snippets.auto)
  config.switch("lecture")
  assert(config.get(chapter).profile == "lecture" and config.get(chapter).snippets.auto)
  config.setup({ profile = "default", preview = { backend = "custom" }, citations = { files = {} } })
  assert(config.get(chapter).profile == "default" and config.get(chapter).preview.backend == "custom")
  assert(#config.get(chapter).citations.files == 0)

  assert(entry(chapter) == root .. "/book/thesis.typ")
  api.nvim_set_current_buf(chapter)
  assert(project.pin("alternative.typ") == root .. "/book/alternative.typ")
  assert(entry(chapter) == root .. "/book/alternative.typ")
  assert(entry(other) == root .. "/other/draft.typ")
  assert(entry(buffer("/other/examples/chapters/intro.typ")) == root .. "/other/examples/main.typ")
  project.unpin()
  assert(entry(chapter) == root .. "/book/thesis.typ")

  clients[repo] = { { root_dir = root .. "/repo", config = { init_options = { entryPath = "tinymist.typ" } } } }
  assert(entry(repo) == root .. "/repo/tinymist.typ")
  clients[repo] = nil
  assert(entry(repo) == root .. "/repo/notes.typ" and selection_calls == 0)
  assert(entry(buffer("/repo/one/chapter.typ")) == root .. "/repo/one/main.typ" and selection_calls == 0)
  local previous_scans = scans
  assert(entry(repo) == root .. "/repo/notes.typ" and scans == previous_scans)

  local one = buffer("/branches/one/chapter.typ")
  picker_choice = function(items, opts, callback)
    assert(vim.deep_equal(items, {
      root .. "/branches/main.typ", root .. "/branches/one/main.typ", root .. "/branches/one/chapter.typ",
    }))
    assert(opts.format_item(items[3]) == "one/chapter.typ (current file)")
    callback(items[1])
  end
  assert(entry(one) == root .. "/branches/main.typ" and selection_calls == 1)
  assert(entry(buffer("/branches/one/chapters/other.typ")) == root .. "/branches/main.typ" and selection_calls == 1)

  local two = buffer("/branches/two/notes.typ")
  picker_choice = function(items, opts, callback)
    assert(items[2] == root .. "/branches/two/main.typ")
    assert(opts.format_item(items[3]) == "two/notes.typ (current file)")
    callback(items[3])
  end
  local path, source = entry(two)
  assert(path == root .. "/branches/two/notes.typ" and source == "standalone" and selection_calls == 2)
  assert(entry(two) == path and selection_calls == 2)

  picker_choice = function(items, _, callback) callback(items[2]) end
  assert(entry(buffer("/branches/two/other.typ")) == root .. "/branches/two/main.typ" and selection_calls == 3)
  assert(entry(two) == path and selection_calls == 3)
  api.nvim_set_current_buf(two)
  assert(project.pin("one/main.typ") == root .. "/branches/one/main.typ")
  assert(entry(two) == root .. "/branches/one/main.typ" and selection_calls == 3)
  project.unpin()

  assert(entry(bad) == root .. "/bad/bad.typ" and warnings == 1)

  config.setup({ project = { enabled = false } })
  assert(project.get_root(chapter) == root .. "/book/chapters")
  assert(next(project.options(chapter)) == nil and entry(chapter) == root .. "/book/chapters/unsaved.typ")
end)

uv.fs_stat, uv.fs_realpath, fs.dir, io.open = original.stat, original.realpath, original.dir, original.open
vim.lsp.get_clients, package.loaded["typst.picker"], vim.notify = original.clients, original.picker, original.notify
api.nvim_set_current_buf(previous_buffer)
for _, buf in ipairs(buffers) do
  api.nvim_buf_delete(buf, { force = true })
end
config.setup()
assert(ok, err)
