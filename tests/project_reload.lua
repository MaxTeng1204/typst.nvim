local typst = require("typst")
local api = vim.api
local root = vim.fn.tempname()
local project_file = root .. "/book/.typst.nvim.toml"
local buffers = {}

local function buffer(path)
  local buf = api.nvim_create_buf(false, false)
  buffers[#buffers + 1] = buf
  api.nvim_buf_set_name(buf, path)
  return buf
end

local function note(path)
  local buf = buffer(path)
  api.nvim_buf_call(buf, function()
    vim.cmd("noautocmd setlocal filetype=typst")
    typst.attach(buf)
  end)
  return buf
end

local function citation_mapping(buf)
  return api.nvim_buf_call(buf, function()
    return vim.fn.maparg("<Plug>(TypstCitations)", "n")
  end)
end

local ok, err = pcall(function()
  vim.fn.mkdir(root .. "/book/chapters", "p")
  vim.fn.mkdir(root .. "/other", "p")
  vim.fn.writefile({ "[editing]", 'profile = "default"' }, project_file)
  vim.fn.writefile({ "[editing]", 'profile = "default"' }, root .. "/other/.typst.nvim.toml")
  typst.setup({
    profiles = {
      draft = { citations = { enabled = false }, snippets = { enabled = false } },
    },
    lsp = { enabled = false },
    snippets = { enabled = true },
  })
  local chapter = note(root .. "/book/chapters/chapter.typ")
  local book = note(root .. "/book/book.typ")
  local other = note(root .. "/other/notes.typ")
  assert(citation_mapping(chapter) ~= "" and citation_mapping(book) ~= "" and citation_mapping(other) ~= "")
  vim.keymap.del("n", "<Plug>(TypstCitations)", { buffer = other })

  local toml = vim.fn.bufadd(project_file)
  buffers[#buffers + 1] = toml
  vim.fn.bufload(toml)
  api.nvim_buf_set_lines(toml, 0, -1, false, { "[editing]", 'profile = "draft"' })
  api.nvim_buf_call(toml, function()
    vim.cmd("silent write")
  end)

  assert(vim.wait(1000, function()
    return citation_mapping(chapter) == "" and citation_mapping(book) == ""
  end), "saving the project file did not refresh attached buffers")
  assert(typst.config.get(chapter).profile == "draft")
  assert(typst.config.get(book).snippets.enabled)
  assert(typst.config.get(other).profile == "default" and citation_mapping(other) == "")
end)

for _, buf in ipairs(buffers) do
  api.nvim_buf_delete(buf, { force = true })
end
vim.fn.delete(root, "rf")
typst.config.setup()
assert(ok, err)
