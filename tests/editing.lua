local api = vim.api
local editing = require("typst.editing")
local context = require("typst.context")
local config = require("typst.config")
local original_config, original_root = config.get, context.root
local original_buf = api.nvim_get_current_buf()
local original_virtualedit = vim.wo.virtualedit
local buf = api.nvim_create_buf(false, false)
api.nvim_set_current_buf(buf)
vim.cmd("noautocmd setlocal filetype=typst noswapfile")
vim.wo.virtualedit = "onemore"
local options = {
  enabled = true, fraction = true, matrix = true, tabout = true, auto_delete = true,
  enlarge = true, enlarge_space = false, exit_at_edge = true, fraction_symbol = "frac",
  fraction_breaks = "+-=,;&<>", fraction_excluded = { "op" }, fraction_spaces = { "dot" },
  matrix_names = { "mat", "vec", "cases" }, closers = { ")", "]", "}", "|", "‖", "⌋", "⟩" },
  enlarge_triggers = { "sum", "integral", "frac", "product", "union.big", "sect.big" },
}
config.get = function(target)
  if target == buf then return { editing = options, snippets = {} } end
  return original_config(target)
end

local function place(marked)
  vim.snippet.stop()
  local lines = vim.split(marked, "\n", { plain = true })
  local row, col
  for i, line in ipairs(lines) do
    local at = line:find("¦", 1, true)
    if at then
      lines[i] = line:sub(1, at - 1) .. line:sub(at + #"¦")
      row, col = i, at - 1
      break
    end
  end
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  api.nvim_win_set_cursor(0, { row, col })
  vim.cmd("let &l:undolevels = &l:undolevels")
end

local function current()
  return table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
end

local function marked()
  local row, col = unpack(api.nvim_win_get_cursor(0))
  local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
  lines[row] = lines[row]:sub(1, col) .. "¦" .. lines[row]:sub(col + 1)
  return table.concat(lines, "\n")
end

local function check(before, action, after, char)
  place(before)
  assert(editing.run(action, char), action .. " declined " .. before)
  assert(marked() == after, action .. " on " .. before .. " got " .. marked() .. ", expected " .. after)
end

local function decline(before, action, char)
  place(before)
  assert(not editing.run(action, char), action .. " consumed " .. before)
  assert(marked() == before, action .. " changed " .. before)
end

local compile_examples = {}
local function save_example()
  compile_examples[#compile_examples + 1] = current()
end

local ok, failure = pcall(function()
  place("$x¦$")
  context.root = function() return nil end
  assert(not editing.run("fraction"))
  context.root = original_root
  if not context.root(buf) then return end

  -- Backspace removes only the empty math pair.
  check("note $¦$ here", "delete", "note ¦ here")
  check("  $¦$ tail", "delete", "  ¦ tail")
  check("  $ ¦ $ tail", "delete", "  ¦ tail")
  decline("note $x¦$ here", "delete")
  decline("// $¦$ here", "delete")
  decline("note \\$¦$ here", "delete")
  decline("`$¦$` here", "delete")
  options.auto_delete = false
  decline("note $¦$ here", "delete")
  options.auto_delete = true

  -- A nested enclosing closer wins before the matrix's next cell.
  check("$ mat(a, (b + ¦c); x, y) $.", "inner", "$ mat(a, (b + c)¦; x, y) $.")
  check("$ mat(a¦, b; x, y) $.", "cell", "$ mat(a, ¦b; x, y) $.")
  check("$ mat(a, b¦; x, y) $.", "row", "$ mat(a, b; ¦x, y) $.")
  check("$ mat(a, b¦) $.", "row", "$ mat(a, b; ¦) $.")
  check("$ cases(a¦) $.", "row", "$ cases(a, ¦) $.")
  check("$ vec(a¦) $.", "cell", "$ vec(a, ¦) $.")
  check("$ mat(a¦, b; x, y) $.", "exit", "$ mat(a, b; x, y)¦ $.")
  check("$ mat(\n  a¦, b;\n  x, y\n) $.", "exit", "$ mat(\n  a, b;\n  ¦x, y\n) $.")
  check("$\n  & x = a¦ \\ \n  & y = b\n$ suffix", "row", "$\n  & x = a \\ \n  ¦& y = b\n$ suffix")
  check("$\n  & x = a\n  & y = b¦\n$ suffix", "row",
    "$\n  & x = a\n  & y = b \\\n  & ¦\n$ suffix")
  decline('$ mat(delim: "¦[", a, b) $.', "cell")
  decline("$ foo(a¦) $.", "row")
  place("$ mat(a¦, b) $.")
  assert(editing.run("open_row"))
  assert(current() == "$ mat(a, b;\n) $.", current())
  vim.cmd("stopinsert")

  -- Tab and Shift-Tab follow verified nesting and UTF-8 byte columns.
  check("$ (α + (β¦ + γ)) $.", "forward", "$ (α + (β + γ)¦) $.")
  check("$ (α + (β¦ + γ)) $.", "backward", "$ (α + ¦(β + γ)) $.")
  check("$ (α + β¦) $.", "close", "$ (α + β)¦ $.", ")")
  check("$ ⌊ α¦ ⌋ $.", "forward", "$ ⌊ α ⌋¦ $.")
  check("$ lr(|α¦) $.", "close", "$ lr(|α)¦ $.", ")")
  check("$ lr(α¦|) $.", "forward", "$ lr(α|)¦ $.")
  check("$ x ¦ $.", "forward", "$ x  $¦.")
  check("$ ¦ x $.", "backward", "¦$  x $.")
  decline("$ x¦ + y $.", "forward")
  decline("$ (α¦] $.", "forward")
  decline('$ "a¦b" $.', "forward")
  options.exit_at_edge = false
  check("$ x¦ + y $.", "forward", "$ x + y $¦.")
  options.exit_at_edge = true

  -- The slash result is a native fraction with a real denominator stop.
  local function fill_denominator()
    local row, col = unpack(api.nvim_win_get_cursor(0))
    api.nvim_buf_set_text(buf, row - 1, col, row - 1, col, { "2" })
    vim.snippet.stop()
  end
  place("$ -α¦ $.")
  assert(editing.run("fraction"))
  assert(vim.snippet.active() and current() == "$ frac(-α, ) $.", current())
  fill_denominator()
  save_example()

  place("$ (a + f(b + c))¦ $.")
  assert(editing.run("fraction"))
  assert(current() == "$ frac((a + f(b + c)), ) $.", current())
  fill_denominator()
  save_example()

  place("$ a dot b¦ $.")
  assert(editing.run("fraction"))
  assert(current() == "$ frac(a dot b, ) $.", current())
  vim.snippet.stop()
  vim.cmd("silent undo")
  assert(current() == "$ a dot b/ $.", current())

  place("$ ¦α + β $.")
  vim.cmd("normal! v")
  assert(editing.run("fraction"))
  assert(current() == "$ frac(α, ) + β $.", current())
  fill_denominator()
  save_example()
  decline("$ +¦ $.", "fraction")
  decline("$ op(x¦) $.", "fraction")
  decline('$ 3 "k¦g" $.', "fraction")
  decline("prose α¦.", "fraction")

  -- Native parentheses already scale. Bare bars need an explicit lr wrapper.
  place("$ (frac(a, b¦)) $.")
  assert(not editing.enlarge())
  place("$ |frac(a, b¦)| $.")
  assert(editing.enlarge())
  assert(current() == "$ lr(|frac(a, b)|) $.", current())
  save_example()
  place("$ lr(|frac(a, b¦)|) $.")
  assert(not editing.enlarge())
  place("$ |frac(a, b) + x¦| $.")
  assert(not editing.enlarge())
  options.enlarge_space = true
  place("$ |sum_(i=1)^n¦ i| $.")
  assert(editing.enlarge())
  assert(current() == "$ lr( |sum_(i=1)^n i| ) $.", current())
  save_example()

  place("  $\n    α + ¦β\n  $ <eq>")
  assert(editing.select())
  assert(vim.fn.mode() == "v")
  assert(vim.deep_equal(vim.fn.getpos("v"), { 0, 2, 5, 0 }))
  assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 2, 9 }))
  vim.cmd("normal! \027")
  assert(editing.box())
  assert(current() == "  $\n    #box(stroke: .5pt, inset: 3pt)[$ α + β $]\n  $ <eq>", current())
  save_example()

  place("The $α¦+β$ equation.")
  assert(editing.box())
  assert(current() == "The $#box(stroke: .5pt, inset: 3pt)[$α+β$]$ equation.", current())
  save_example()

  local typst = vim.env.TYPST_TEST_TYPST
  if typst and vim.fn.executable(typst) == 1 then
    -- Greek letter syntax is exercised above. Use known Typst names so these examples also compile.
    local body = table.concat(compile_examples, "\n\n"):gsub("α", "alpha"):gsub("β", "beta")
    local result = vim.system({ typst, "compile", "--format", "pdf", "-", "-" },
      { stdin = body }):wait()
    assert(result.code == 0, result.stderr)
    assert(result.stdout:sub(1, 4) == "%PDF")
  end
end)

context.root = original_root
config.get = original_config
vim.snippet.stop()
if vim.fn.mode() == "v" then vim.cmd("normal! \027") end
vim.wo.virtualedit = original_virtualedit
api.nvim_set_current_buf(original_buf)
api.nvim_buf_delete(buf, { force = true })
assert(ok, failure)
