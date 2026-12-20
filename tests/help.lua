local api = vim.api
local typst = require("typst")
local doc = vim.fn.tempname()
vim.fn.mkdir(doc, "p")
local lines = vim.fn.readfile("doc/typst.txt")
vim.fn.writefile(lines, doc .. "/typst.txt")
vim.cmd.helptags(vim.fn.fnameescape(doc))
local tags = table.concat(vim.fn.readfile(doc .. "/tags"), "\n")
for _, tag in ipairs({ "typst.nvim", ":Typst", "typst-api", "typst-setup", "typst-events" }) do
  assert(tags:find(tag .. "\t", 1, true), tag)
end
vim.fn.delete(doc, "rf")

typst.setup({ lsp = { enabled = false } })
vim.cmd.enew()
local buf = api.nvim_get_current_buf()
vim.bo.filetype = "typst"
local documented = {}
for _, line in ipairs(lines) do
  local module, method = line:match("^t%.(%w+)%.(%w+)%(")
  if module then assert(type(typst[module][method]) == "function", line) end
  local action = line:match("^:Typst (%w+)")
  if action then documented[action] = true end
  local suffix, plug = line:match("^    (%l)%s+(<Plug>%(Typst%w+%))")
  if plug then assert(vim.fn.maparg("<localleader>t" .. suffix, "n") == plug, line) end
end
for _, action in ipairs(vim.fn.getcompletion("Typst ", "cmdline")) do
  assert(documented[action], action .. " missing from help")
  documented[action] = nil
end
assert(not next(documented), vim.inspect(documented))
api.nvim_buf_delete(buf, { force = true })
typst.setup({})
