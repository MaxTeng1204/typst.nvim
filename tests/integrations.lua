local api = vim.api
local typst = require("typst")
local dir = vim.fn.tempname()
vim.fn.mkdir(dir .. "/img", "p")
vim.fn.writefile({ "" }, dir .. "/main.typ")
vim.fn.writefile({ "<svg/>" }, dir .. "/img/a b.svg")
typst.setup({ lsp = { enabled = false } })
vim.cmd.edit(vim.fn.fnameescape(dir .. "/main.typ"))
vim.cmd("Typst figure img/a b.svg")
assert(api.nvim_get_current_line() == '#figure(image("img/a b.svg"))', api.nvim_get_current_line())
local link = dir .. "/outside"
if vim.uv.fs_symlink(vim.fs.dirname(dir), link, { dir = true }) then
  local notify, warning = vim.notify
  vim.notify = function(message) warning = message end
  typst.integrations.register("draw", function() error("image escaped project") end)
  typst.integrations.draw("outside/new.svg")
  vim.notify = notify
  assert(warning == "Select an image inside the Typst project")
  assert(vim.uv.fs_unlink(link))
end
api.nvim_set_current_line("")
vim.cmd("Typst package @preview/codly:1.3.0")
assert(api.nvim_get_current_line() == '#import "@preview/codly:1.3.0": *')
for _, name in ipairs({ "paste", "draw" }) do
  typst.integrations.register(name, function(path, done)
    assert(vim.fn.writefile({ "<svg/>" }, path) == 0)
    done()
  end)
  api.nvim_set_current_line("")
  typst.integrations[name]("img/" .. name .. ".svg")
  assert(api.nvim_get_current_line() == '#figure(image("img/' .. name .. '.svg"))')
end
api.nvim_buf_delete(0, { force = true })
vim.fn.delete(dir, "rf")
typst.setup({})
