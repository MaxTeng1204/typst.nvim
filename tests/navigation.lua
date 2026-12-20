local api = vim.api
local typst = require("typst")
local root = vim.fn.tempname()
vim.fn.mkdir(root .. "/chapters", "p")
vim.fn.writefile({ '= Thesis', '#include "chapters/a b.typ"' }, root .. "/main.typ")
vim.fn.writefile({
  "= Theory <theory>", "$ alpha = 2 $ <eq>", '#include "../main.typ"',
  '#figure(table(columns: 1, [test]))',
}, root .. "/chapters/a b.typ")
typst.setup({ lsp = { enabled = false } })
vim.cmd.edit(vim.fn.fnameescape(root .. "/main.typ"))
local main = api.nvim_get_current_buf()
local prev = vim.ui.select
local found = {}
vim.ui.select = function(items, opts, callback)
  for _, item in ipairs(items) do
    found[item.kind] = (found[item.kind] or 0) + 1
    assert(opts.format_item(item):find(item.kind, 1, true))
    if item.text == "theory" then callback(item) end
  end
end
typst.navigation.outline()
assert(found.heading == 2 and found.file == 2 and found.label == 2, vim.inspect(found))
assert(api.nvim_buf_get_name(0):match("a b.typ$"))
local child = api.nvim_get_current_buf()
if vim.treesitter.language.add("typst") then
  assert(found.figure == 1 and found.table == 1 and found.equation == 1)
  api.nvim_win_set_cursor(0, { 2, 4 })
  vim.cmd("Typst select")
  assert(vim.fn.mode() == "v")
  vim.cmd("normal! y")
  assert(vim.fn.getreg('"') == "$ alpha = 2 $")
end
vim.cmd("Typst reference")
assert(api.nvim_get_current_line():find("@theory", 1, true))
vim.ui.select = prev
api.nvim_buf_delete(child, { force = true })
api.nvim_buf_delete(main, { force = true })
vim.fn.delete(root, "rf")
typst.setup({})
