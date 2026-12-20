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
local user_callback = function() end
local function normal(lhs)
  return vim.fn.maparg(lhs, "n", false, true)
end
vim.keymap.set("n", "<localleader>tc", "<Nop>", { buffer = buf })
vim.keymap.set("n", "<localleader>tp", user_callback)
vim.keymap.set("n", "<localleader>tbx", user_callback, { buffer = buf })
vim.keymap.set("n", "<localleader>t", user_callback, { buffer = buf })
vim.keymap.set("i", "<Tab>", "abc", { buffer = buf })
vim.bo.filetype = "typst"
assert(vim.fn.exists(":Typst") == 2)
assert(normal("<localleader>t").callback == user_callback)
assert(next(normal("<localleader>ts")) == nil)
vim.keymap.del("n", "<localleader>t", { buffer = buf })
setup({})
assert(vim.fn.maparg("<localleader>tc", "n") == "<Nop>")
assert(vim.fn.maparg("<localleader>ts", "n") == "<Plug>(TypstSnippets)")
assert(normal("<localleader>tp").buffer == 0 and normal("<localleader>tp").callback == user_callback)
assert(next(normal("<localleader>tb")) == nil and normal("<localleader>tbx").callback == user_callback)
assert(vim.fn.maparg("<Tab>", "i") == "abc")
assert(vim.tbl_contains(vim.fn.getcompletion("Typst profile l", "cmdline"), "lecture"))
assert(vim.deep_equal(vim.fn.getcompletion("silent Ty preview start b", "cmdline"), { "browser" }))
assert(#vim.fn.getcompletion("Typst preview stop ", "cmdline") == 0)
assert(#vim.fn.getcompletion("Typst preview start browser ", "cmdline") == 0)
assert(#vim.fn.getcompletion("Typst profile lecture ", "cmdline") == 0)
assert(typst.statusline.get().profile == "default")
vim.keymap.set("n", "<localleader>to", "<Plug>(TypstOutline)", {
  buffer = buf, silent = true, nowait = true, desc = "Typst Outline",
})
vim.keymap.set("n", "<localleader>tr", user_callback, { buffer = buf })
vim.keymap.set("n", "gZ", "<Plug>(TypstOutline)", { buffer = buf, desc = "Typst Outline" })
vim.cmd("Typst profile lecture")
assert(event == "lecture" and typst.profile() == "lecture")
assert(normal("<localleader>to").nowait == 1 and normal("gZ").rhs == "<Plug>(TypstOutline)")
assert(normal("<localleader>tr").callback == user_callback)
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
assert(normal("<localleader>to").nowait == 1 and normal("gZ").rhs == "<Plug>(TypstOutline)")
assert(normal("<localleader>tp").callback == user_callback and normal("<localleader>tbx").callback == user_callback)
assert(normal("<localleader>tr").callback == user_callback)
assert(vim.fn.maparg("<Tab>", "i") == "abc")
assert(not next(typst.statusline.get()))
api.nvim_del_autocmd(autocmd)
vim.keymap.del("n", "<localleader>tp")
api.nvim_buf_delete(buf, { force = true })
vim.fn.delete(dir, "d")
typst.setup({})
