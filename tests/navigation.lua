local api = vim.api
local typst = require("typst")
local root = vim.fn.tempname() .. " project"
local chapter = root .. "/chapters/é  #.typ"
vim.fn.mkdir(root .. "/chapters", "p")
vim.fn.writefile({ '= Thesis', '#include "/chapters/é  #.typ"' }, root .. "/main.typ")
local lines = {
  "= Theory <theory>", "$ alpha = 2 $ <eq>", '#include "../main.typ"',
  '#figure(table(columns: 1, [test]))',
  "Some text // <inline-comment>", "/*", "<block-label>", "*/", "```", "<raw-label>", "```",
  "#let stored_label = <stored>", '#let text = "<quoted>"', "= CAFÉ", "See @café",
  "A label <repeat>", "Another label <repeat>", "Word <café>",
  '#let multiline = "', "<inside-string>", '"',
}
vim.fn.writefile(lines, chapter)
typst.setup({ lsp = { enabled = false }, picker = "native" })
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
assert(found.heading == 3 and found.file == 2 and found.label == 5, vim.inspect(found))
assert(api.nvim_buf_get_name(0) == vim.uv.fs_realpath(chapter), api.nvim_buf_get_name(0))
local child = api.nvim_get_current_buf()
if vim.treesitter.language.add("typst") then
  assert(found.figure == 1 and found.table == 1 and found.equation == 1)
  api.nvim_win_set_cursor(0, { 2, 4 })
  vim.cmd("Typst select")
  assert(vim.fn.mode() == "v")
  vim.cmd("normal! y")
  assert(vim.fn.getreg('"') == "$ alpha = 2 $")
  local selection = vim.o.selection
  for _, mode in ipairs({ "inclusive", "exclusive", "old" }) do
    vim.o.selection = mode
    api.nvim_win_set_cursor(0, { 15, 5 })
    vim.cmd("Typst select")
    vim.cmd("normal! y")
    assert(vim.fn.getreg('"') == "@café", mode .. ": " .. vim.fn.getreg('"'))
  end
  vim.o.selection = selection
end
vim.cmd("Typst reference")
assert(api.nvim_get_current_line():find("@theory", 1, true))
api.nvim_buf_set_lines(child, 0, -1, false, lines)

vim.ui.select = function(items, _, callback)
  assert(#items == 1 and items[1].text == "= CAFÉ")
  callback(items[1])
end
typst.navigation.outline("heading", "café")
assert(api.nvim_win_get_cursor(0)[1] == 14)

if vim.treesitter.language.add("typst") then
  vim.ui.select = function(items, _, callback)
    assert(#items == 1 and items[1].text == "café")
    callback(items[1])
  end
  typst.navigation.outline("reference", "CAFÉ")
  assert(api.nvim_get_current_line():find("@café", 1, true))
  api.nvim_buf_set_lines(child, 0, -1, false, lines)
  api.nvim_win_set_cursor(0, { 14, 0 })
end

local message
local notify = vim.notify
vim.notify = function(text) message = text end
vim.ui.select = function(items, _, callback)
  assert(#items == 2)
  callback(items[1])
end
typst.navigation.outline("reference", "repeat")
assert(message and message:find("unambiguous", 1, true))
assert(api.nvim_get_current_line() == "= CAFÉ")

local choose, item
vim.ui.select = function(items, _, callback) item, choose = items[1], callback end
typst.navigation.outline("reference", "theory")
api.nvim_win_set_cursor(0, { 1, 0 })
choose(item)
assert(api.nvim_get_current_line() == lines[1], "Moved cursor received a stale reference")

api.nvim_set_current_buf(main)
typst.navigation.outline("heading", "theory")
api.nvim_buf_set_lines(child, 0, 1, false, { "Changed" })
choose(item)
assert(api.nvim_get_current_buf() == main and message:find("target changed", 1, true))

typst.navigation.outline("file", "main.typ")
local previous_choice, previous_item = choose, item
typst.navigation.outline("file", "é")
previous_choice(previous_item)
choose(item)
assert(api.nvim_get_current_buf() == child, "An older callback invalidated the current picker")

vim.notify = notify
vim.ui.select = prev
api.nvim_buf_delete(child, { force = true })
api.nvim_buf_delete(main, { force = true })
vim.fn.delete(root, "rf")
typst.setup({})
