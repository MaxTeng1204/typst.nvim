local api = vim.api
local typst = require("typst")
local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
local previous = vim.ui.select
local selected, event
local autocmd = api.nvim_create_autocmd("User", {
  pattern = "TypstProfileChanged", callback = function(e) event = e.data.profile end,
})
local function setup(opts)
  opts.lsp = { enabled = false }
  typst.setup(opts)
end
setup({})
vim.cmd.enew()
local buf = api.nvim_get_current_buf()
api.nvim_buf_set_name(buf, dir .. "/quick note.typ")
vim.keymap.set("n", "<localleader>tc", "<Nop>", { buffer = buf })
vim.keymap.set("i", "<Tab>", "abc", { buffer = buf })
vim.bo.filetype = "typst"
assert(vim.fn.exists(":Typst") == 2)
assert(vim.fn.maparg("<localleader>tc", "n") == "<Nop>")
assert(vim.fn.maparg("<localleader>ts", "n") == "<Plug>(TypstSnippets)")
assert(vim.fn.maparg("<Tab>", "i") == "abc")
assert(vim.tbl_contains(vim.fn.getcompletion("Typst profile l", "cmdline"), "lecture"))
assert(typst.statusline.get().profile == "default")
vim.cmd("Typst profile lecture")
assert(event == "lecture" and typst.profile() == "lecture")
assert(typst.config.get().snippets.auto)
vim.cmd("Typst snippets toggle")
assert(not typst.config.get().snippets.auto)
vim.cmd("Typst profile default")

typst.snippets.register({ trigger = "testsum", body = "sum", pack = "math" })
vim.ui.select = function(items, _, callback)
  for _, item in ipairs(items) do
    if item.trigger == "testsum" then selected = true; callback(item); return end
  end
end
vim.cmd("Typst snippets")
assert(selected and api.nvim_get_current_line() == "sum")
vim.cmd.stopinsert()
assert(vim.fn.filereadable(api.nvim_buf_get_name(buf)) == 0)
vim.ui.select = previous
setup({ mappings = { enabled = false } })
assert(vim.fn.maparg("<localleader>ts", "n") == "")
vim.bo.filetype = "text"
assert(vim.fn.exists(":Typst") == 0)
assert(vim.fn.maparg("<Plug>(TypstSnippets)", "n") == "")
assert(vim.fn.maparg("<localleader>tc", "n") == "<Nop>")
assert(vim.fn.maparg("<Tab>", "i") == "abc")
assert(not next(typst.statusline.get()))
api.nvim_del_autocmd(autocmd)
api.nvim_buf_delete(buf, { force = true })
vim.fn.delete(dir, "d")
typst.setup({})
