local ok_parser, parser = pcall(vim.treesitter.language.add, "typst")
if not ok_parser or not parser then
  return
end

local child = vim.fn.jobstart({
  vim.v.progpath, "--clean", "--headless", "--embed", "-n", "-i", "NONE",
}, { rpc = true })
assert(child > 0)

local function rpc(method, ...)
  return vim.rpcrequest(child, method, ...)
end

local function run(code, ...)
  return rpc("nvim_exec_lua", code, { ... })
end

local function screen_row(row, width)
  return run([[
    local row, width = ...
    vim.cmd("redraw!")
    local cells = {}
    for col = 1, width do cells[col] = vim.fn.screenstring(row, col) end
    return table.concat(cells)
  ]], row, width or 80)
end

local function screen_hl(row, col)
  return run([[
    local row, col = ...
    vim.cmd("redraw!")
    return vim.fn.screenattr(row, col)
  ]], row, col)
end

local function assert_row(row, expected)
  local text = screen_row(row)
  assert(text:find(expected, 1, true), ("row %d expected %q in %q"):format(row, expected, text))
end

local function setup_math(opts, lines, cursor)
  run([[
    local opts, lines, cursor = ...
    local m = require("typst.math")
    m.detach(0)
    vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
    vim.api.nvim_win_set_cursor(0, cursor or { 1, 0 })
    local full = vim.tbl_deep_extend("force", {
      enabled = true, reveal = "line", reveal_delay = 0, symbols = {},
      extended = false, brackets = false, highlight = false, dollars = false,
    }, opts)
    package.loaded["typst.config"] = { get = function() return { math = full } end }
    m.attach(0)
  ]], opts, lines, cursor)
end

local function floats()
  return run([[
    local out = {}
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      local cfg = vim.api.nvim_win_get_config(win)
      if cfg.relative ~= "" then
        local buf = vim.api.nvim_win_get_buf(win)
        out[#out + 1] = {
          win = win, row = cfg.row, col = cfg.col, focusable = cfg.focusable,
          lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false),
        }
      end
    end
    return out
  ]])
end

local ok, failure = xpcall(function()
  run([[
    vim.o.runtimepath = ...
    vim.opt.runtimepath:prepend(vim.fn.getcwd())
    vim.cmd("noautocmd setlocal filetype=typst noswapfile")
  ]], vim.o.runtimepath)

  -- Display math preserves indentation and reveals only the active row.
  local block = { "Title", "  $", "  alpha + beta \\", "  x^2 = 1/2", "  mat(a, b)", "  $", "Footer" }
  setup_math({ extended = true }, block, { 3, 3 })
  assert_row(3, "  α + β \\")
  assert_row(4, "  x² = ½")
  assert_row(5, block[5])
  assert(#floats() == 0)
  rpc("nvim_input", "i")
  assert(vim.wait(500, function() return rpc("nvim_get_mode").mode == "i" end))
  assert_row(3, block[3])
  assert_row(4, "  x² = ½")
  rpc("nvim_input", "<Esc>")
  assert(vim.wait(500, function() return rpc("nvim_get_mode").mode == "n" end))
  assert_row(3, "  α + β \\")
  assert(vim.deep_equal(block, rpc("nvim_buf_get_lines", 0, 0, -1, false)))

  -- V1: extended = false keeps existing conservative rendering.
  setup_math({ extended = false }, { "$ x^2 $", "$ frac(1, 2) $" })
  assert_row(1, "$ x^2 $")
  assert_row(2, "$ frac(1, 2) $")

  -- V1: extended = true renders symbols, operators, fractions, scripts, accents, fonts, lr, text & overrides.
  local v1_lines = {
    "$ epsilon.alt + subset.eq + in.not + nabla + partial $",
    '$ op("Tr") + sin(x) $',
    "$ frac(1, 2) + 3/4 $",
    "$ frac(a, b) $",
    "$ x_0^2 + x_(i+1) $",
    "$ hat(x) + bar(y) + dot(z) + hat(alpha) $",
    "$ bb(R) + cal(L) + frak(g) + upright(d) $",
    "$ lr(angle.l x mid(bar.v) y angle.r) + lr(|a|) $",
    '$ "hi" + text(red, x) $',
    "$ (x + $",
  }
  setup_math({ extended = true }, v1_lines)
  assert_row(1, "ϵ + ⊆ + ∉ + ∇ + ∂")
  assert_row(2, "Tr + sin(x)")
  assert_row(3, "½ + ¾")
  assert_row(4, "$ frac(a, b) $")
  assert_row(5, "x₀² + xᵢ₊₁")
  assert_row(6, "x\204\130 + y\204\132 + z\204\135 + α\204\130")
  assert_row(7, "ℝ + ℒ + 𝔤 + d")
  assert_row(8, "⟨x|y⟩ + |a|")
  assert_row(9, "hi + x")
  assert_row(10, "$ (x + $")
  assert(vim.deep_equal(rpc("nvim_buf_get_lines", 0, 0, -1, false), v1_lines), "V1 mutated buffer")

  -- V1: symbol overrides and explicit false disable.
  setup_math({ extended = true, symbols = { alpha = "A", beta = false } }, {
    "$ alpha $",
    "$ beta $",
    "$ alpha + beta $",
  })
  assert_row(1, "A")
  assert_row(2, "$ beta $")
  assert_row(3, "$ alpha + beta $")

  -- V2: cursor-local reveal in Insert mode (two formulas on one line).
  setup_math({ reveal = "cursor" }, { "$ alpha $ and $ beta $" }, { 1, 3 })
  assert_row(1, "α         and β")
  rpc("nvim_input", "i")
  assert(vim.wait(500, function() return rpc("nvim_get_mode").mode == "i" end))
  assert_row(1, "$ alpha $ and β")
  run([[
    vim.api.nvim_win_set_cursor(0, { 1, 17 })
    vim.api.nvim_exec_autocmds("CursorMovedI", { buffer = 0 })
  ]])
  assert_row(1, "α         and $ beta $")
  rpc("nvim_input", "<Esc>")
  assert(vim.wait(500, function() return rpc("nvim_get_mode").mode == "n" end))
  assert_row(1, "α         and β")

  -- V2: dwell delay in Normal mode, cancellation on movement, immediate reveal in Insert mode.
  setup_math({ reveal = "cursor", reveal_delay = 80 }, { "Note", "$ alpha $" }, { 1, 0 })
  assert_row(2, "α")
  -- Move onto formula and immediately away before dwell expires -> must NOT reveal.
  run([[
    vim.api.nvim_win_set_cursor(0, { 2, 3 })
    vim.api.nvim_exec_autocmds("CursorMoved", { buffer = 0 })
  ]])
  assert_row(2, "α")
  run([[
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    vim.api.nvim_exec_autocmds("CursorMoved", { buffer = 0 })
  ]])
  vim.wait(140, function() return false end)
  assert_row(2, "α")
  -- Dwell on formula -> reveals after delay.
  run([[
    vim.api.nvim_win_set_cursor(0, { 2, 3 })
    vim.api.nvim_exec_autocmds("CursorMoved", { buffer = 0 })
  ]])
  assert(vim.wait(500, function() return screen_row(2):find("$ alpha $", 1, true) ~= nil end),
    "Dwell did not reveal source: " .. screen_row(2))
  -- Move away -> restores symbol.
  run([[
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    vim.api.nvim_exec_autocmds("CursorMoved", { buffer = 0 })
  ]])
  assert_row(2, "α")
  -- Insert mode never defers reveal even when reveal_delay > 0.
  run("vim.api.nvim_win_set_cursor(0, { 2, 3 })")
  rpc("nvim_input", "i")
  assert(vim.wait(500, function() return rpc("nvim_get_mode").mode == "i" end))
  assert_row(2, "$ alpha $")
  rpc("nvim_input", "<Esc>")
  assert(vim.wait(500, function() return rpc("nvim_get_mode").mode == "n" end))

  -- V2: split-window isolation (only active window reveals Insert cursor line).
  setup_math({ reveal = "line" }, { "$ alpha $" }, { 1, 2 })
  run("vim.cmd('split')")
  rpc("nvim_input", "i")
  assert(vim.wait(500, function() return rpc("nvim_get_mode").mode == "i" end))
  local top_row = screen_row(1)
  local split_row = run([[
    vim.cmd("redraw!")
    local win = vim.api.nvim_list_wins()[2]
    local pos = vim.api.nvim_win_get_position(win)
    local cells = {}
    for col = 1, 30 do cells[col] = vim.fn.screenstring(pos[1] + 1, col) end
    return table.concat(cells)
  ]])
  assert(top_row:find("$ alpha $", 1, true), "Active split did not reveal: " .. top_row)
  assert(split_row:find("α", 1, true), "Inactive split lost rendering: " .. split_row)
  rpc("nvim_input", "<Esc>")
  assert(vim.wait(500, function() return rpc("nvim_get_mode").mode == "n" end))
  run("vim.cmd('only')")

  -- V3: depth-based bracket coloring, enclosing pair highlight, matching dollars, escapes/strings, cleanup.
  local v3_lines = {
    [=[$ (a + (b)) + (c) + \(d\) + "e(f)" $]=],
    "$$",
    "123456",
  }
  setup_math({ reveal = "source", brackets = true, highlight = true, dollars = true }, v3_lines, { 1, 8 })
  -- Verify default highlight groups exist and survive ColorScheme after hi clear.
  run([[
    for _, name in ipairs({ "TypstMathDollar", "TypstMathBracket1", "TypstMathBracket2",
      "TypstMathBracket3", "TypstMathBracket4", "TypstMathBracketMatch" }) do
      assert(next(vim.api.nvim_get_hl(0, { name = name })) ~= nil, "missing default hl " .. name)
    end
    vim.cmd("highlight clear")
    vim.api.nvim_exec_autocmds("ColorScheme", {})
    assert(next(vim.api.nvim_get_hl(0, { name = "TypstMathDollar" })) ~= nil, "ColorScheme did not restore hl")
  ]])
  -- Assign distinct colors so screenattr uniquely identifies each rendered highlight group.
  local ref = run([[
    local names = { "TypstMathDollar", "TypstMathBracket1", "TypstMathBracket2", "TypstMathBracketMatch" }
    local ns = vim.api.nvim_create_namespace("typst_test_ref")
    for i, name in ipairs(names) do
      vim.api.nvim_set_hl(0, name, { fg = 0x112200 + i * 17 })
      vim.api.nvim_buf_set_extmark(0, ns, 2, i - 1, { end_col = i, hl_group = name })
    end
    vim.cmd("redraw!")
    local map = { normal = vim.fn.screenattr(3, 6) }
    for i, name in ipairs(names) do map[name] = vim.fn.screenattr(3, i) end
    vim.api.nvim_buf_clear_namespace(0, ns, 0, -1)
    return map
  ]])
  -- Row 1 columns (1-based):
  -- 1:$ 3:( 8:( 10:) 11:) 15:( 17:) 21:\ 22:( 29:" 31:( 36:$
  assert(screen_hl(1, 1) == ref.TypstMathDollar, "opening $ hl")
  assert(screen_hl(1, 36) == ref.TypstMathDollar, "closing $ hl")
  assert(screen_hl(1, 3) == ref.TypstMathBracket1, "outer ( hl")
  assert(screen_hl(1, 11) == ref.TypstMathBracket1, "outer ) hl")
  assert(screen_hl(1, 15) == ref.TypstMathBracket1, "sibling ( hl")
  assert(screen_hl(1, 17) == ref.TypstMathBracket1, "sibling ) hl")
  -- Cursor at col 8 (0-based) is on 'b' inside inner (b), so inner pair gets TypstMathBracketMatch.
  assert(screen_hl(1, 8) == ref.TypstMathBracketMatch, "enclosing ( hl")
  assert(screen_hl(1, 10) == ref.TypstMathBracketMatch, "enclosing ) hl")
  -- Move cursor to outer (a + ...), inner (b) gets TypstMathBracket2 and outer gets TypstMathBracketMatch.
  run([[
    vim.api.nvim_win_set_cursor(0, { 1, 3 })
    vim.api.nvim_exec_autocmds("CursorMoved", { buffer = 0 })
  ]])
  assert(screen_hl(1, 3) == ref.TypstMathBracketMatch, "outer match ( hl")
  assert(screen_hl(1, 8) == ref.TypstMathBracket2, "inner depth ( hl")
  assert(screen_hl(1, 10) == ref.TypstMathBracket2, "inner depth ) hl")
  -- Escaped \( and string "(" must NOT get bracket highlight.
  assert(screen_hl(1, 22) == ref.normal, "escaped ( highlighted")
  assert(screen_hl(1, 31) == ref.normal, "string ( highlighted")
  -- Empty math pair $$ highlights both dollars when cursor is inside.
  run([[
    vim.api.nvim_win_set_cursor(0, { 2, 1 })
    vim.api.nvim_exec_autocmds("CursorMoved", { buffer = 0 })
  ]])
  assert(screen_hl(2, 1) == ref.TypstMathDollar and screen_hl(2, 2) == ref.TypstMathDollar, "empty $$ hl")
  -- Detach removes all plugin highlights cleanly.
  run("require('typst.math').detach(0)")
  assert(screen_hl(2, 1) == ref.normal, "detach left TypstMathDollar")

  -- Moving cursor over inline math must never open a floating window over neighboring lines.
  setup_math({ extended = true, brackets = true, highlight = true, dollars = true },
    { "Title", "Line 2", "Before $ alpha + beta $ after", "Footer" }, { 3, 10 })
  run("vim.api.nvim_exec_autocmds('CursorMoved', { buffer = 0 })")
  assert_row(3, "Before α + β")
  assert(#floats() == 0, "unexpected floating window over inline math")
  rpc("nvim_input", "i")
  assert(vim.wait(500, function() return rpc("nvim_get_mode").mode == "i" end))
  assert(#floats() == 0, "unexpected floating window in Insert mode")
  rpc("nvim_input", "<Esc>")
  assert(vim.wait(500, function() return rpc("nvim_get_mode").mode == "n" end))
  assert_row(3, "Before α + β")
  run("require('typst.math').detach(0)")
end, debug.traceback)

vim.fn.jobstop(child)
assert(ok, failure)
