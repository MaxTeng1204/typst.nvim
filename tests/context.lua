local api = vim.api
local context = require("typst.context")
local buf = api.nvim_create_buf(true, false)
api.nvim_set_current_buf(buf)
vim.cmd("noautocmd setlocal filetype=typst noswapfile")

local get_parser = vim.treesitter.get_parser
vim.treesitter.get_parser = function() error("parser unavailable") end
assert(context.at(buf, 0, 0) == "unknown")
assert(not context.in_math())
vim.treesitter.get_parser = get_parser

if not pcall(vim.treesitter.language.add, "typst") or not context.root(buf) then
  api.nvim_buf_delete(buf, { force = true })
  return
end

local cases = {
  { "A note with $ alpha $.", "alpha", "math" },
  { "A note with $ alpha $.", "note", "prose" },
  { "See @figure.", "figure", "reference" },
  { "= Heading <topic>", "topic", "reference" },
  { "// $ alpha $", "alpha", "comment" },
  { "/* $ alpha $ */", "alpha", "comment" },
  { "`$ alpha $`", "alpha", "raw" },
  { "```typst\n$ alpha $\n```", "alpha", "raw" },
  { "#let count = 2", "count", "code" },
  { "#let x = \"alpha\"", "alpha", "string" },
  { "$ x + #foo(\"alpha\") $", "alpha", "string" },
  { "$ x + #foo(y) $", "foo", "code" },
  { "$ x + #foo[alpha] $", "alpha", "code" },
  { "$ x + \"alpha\" $", "alpha", "string" },
  { "A new note $ alpha", "alpha", "math" },
  { "A new note \\$ alpha", "alpha", "prose" },
  { "$ a + (alpha", "alpha", "unknown" },
  { "$ x #foo(\"alpha", "alpha", "unknown" },
}

for _, case in ipairs(cases) do
  local source, target, expected = unpack(case)
  local lines = vim.split(source, "\n", { plain = true })
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  for index, line in ipairs(lines) do
    local pos = line:find(target, 1, true)
    if pos then
      local actual = context.at(buf, index - 1, pos - 1)
      assert(actual == expected, ("%q at %q: expected %s, got %s"):format(source, target, expected, actual))
      break
    end
  end
end

api.nvim_set_current_line("$ alpha $")
api.nvim_win_set_cursor(0, { 1, 2 })
assert(context.in_math())
assert(not context.in_math(buf, 0, #"$ alpha $"))
api.nvim_set_current_line("$ alpha")
assert(context.in_math(buf, 0, #"$ alpha"))
assert(not context.in_math(buf, 0, 0))
api.nvim_buf_delete(buf, { force = true })
