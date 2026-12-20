if vim.env.TYPST_TEST_MARKVIEW ~= "1" then return end

local api, typst = vim.api, require("typst")
require("markview").setup({ preview = { filetypes = { "typst" } } })
typst.setup({ lsp = { enabled = false }, math = { enabled = false } })
vim.cmd.enew()
local buf = api.nvim_get_current_buf()
api.nvim_buf_set_lines(buf, 0, -1, false, { "= Notes", "$ alpha + beta $" })
vim.bo.filetype = "typst"
vim.cmd("Markview attach")
vim.cmd("Markview render")
local function marks()
  local ns = api.nvim_get_namespaces()["markview/typst"]
  return ns and api.nvim_buf_get_extmarks(buf, ns, 0, -1, {}) or {}
end
assert(vim.wait(1000, function() return #marks() > 0 end), "Markview did not decorate the note")
local before, conceal = marks(), vim.wo.conceallevel
vim.cmd("Typst profile lecture")
assert(not typst.config.get().math.enabled)
vim.cmd("Typst profile default")
typst.detach(buf)
assert(vim.deep_equal(before, marks()) and vim.wo.conceallevel == conceal)
api.nvim_buf_delete(buf, { force = true })
typst.setup({})
