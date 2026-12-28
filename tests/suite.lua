local root = vim.fn.getcwd()
local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
local child = vim.fn.jobstart({ vim.v.progpath, "--clean", "--headless", "--embed", "-n", "-i", "NONE" },
  { rpc = true, cwd = dir })
assert(child > 0)

local function rpc(method, ...)
  return vim.rpcrequest(child, method, ...)
end

local function run(code, ...)
  return rpc("nvim_exec_lua", code, { ... })
end

local function input(keys, expected, mode)
  local function lines()
    return rpc("nvim_buf_get_lines", 0, 0, -1, false)
  end
  if type(expected) == "string" then expected = { expected } end
  assert(rpc("nvim_input", keys) > 0)
  assert(vim.wait(1000, function()
    return vim.deep_equal(lines(), expected) and (not mode or rpc("nvim_get_mode").mode == mode)
  end), ("%q expected %s, got %s (%s)"):format(keys, vim.inspect(expected), vim.inspect(lines()),
    rpc("nvim_get_mode").mode))
end

local function reset(lines, row, col)
  run([[
    local lines, row, col = ...
    vim.cmd("enew!")
    vim.bo.bufhidden = "wipe"
    vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
    vim.bo.filetype = "typst"
    vim.bo.expandtab = false
    vim.bo.softtabstop = 0
    vim.bo.shiftwidth = 0
    vim.wo.virtualedit = "onemore"
    vim.api.nvim_win_set_cursor(0, { row, col })
  ]], type(lines) == "table" and lines or { lines }, row or 1, col or 0)
end

local function math()
  reset("$  $", 1, 2)
end

local function screen(row, expected)
  local text = run([[
    local row = ...
    vim.cmd("redraw")
    local cells = {}
    for col = 1, 40 do cells[col] = vim.fn.screenstring(row, col) end
    return table.concat(cells)
  ]], row)
  assert(text:find(expected, 1, true), ("screen %d expected %q, got %q"):format(row, expected, text))
end

local failures = {}
local function check(name, fn)
  print("Suite " .. name)
  local ok, err = pcall(fn)
  if not ok then failures[#failures + 1] = name .. " " .. err end
end

local ok, failure = xpcall(function()
  local parser = run([[
    local root, rtp = ...
    vim.o.runtimepath = rtp
    vim.opt.runtimepath:prepend(root)
    require("typst").setup({ lsp = { enabled = false }, snippets = { definitions = {
      { trigger = "zz", replacement = "done", options = "mAwU" },
      { trigger = "plain", replacement = "accepted" },
      { triggerKey = "<F6>", replacement = "sqrt(${VISUAL})", options = "mv" },
    } } })
    vim.cmd("edit notes.typ")
    return vim.treesitter.language.add("typst") == true
  ]], root, vim.o.runtimepath)
  input(":Typst profile suite<CR>", "", "n")
  assert(vim.wait(1000, function()
    return run([[
      local cfg = require("typst").config.get()
      return cfg.profile == "suite" and cfg.snippets.auto and cfg.snippets.tab and cfg.editing.enabled
        and not cfg.preview.autostart and vim.fn.filereadable("notes.typ") == 0
    ]])
  end), "Suite profile did not activate in an unsaved note")
  if not parser then
    check("no-parser fallback", function()
      input("imk<Esc>", "mk", "n")
      reset("")
      input("iplain<Tab><Esc>", "accepted", "n")
    end)
    assert(#failures == 0, table.concat(failures, "\n"))
    return
  end

  check("inline and display (S1/S2)", function()
    input("imk", "$x$", "s")
    input("@a", "$alpha$")
    input("<Esc>", "$alpha$", "n")
    reset("")
    input("idm", { "$", "x", "$" }, "s")
    input("@b", { "$", "beta", "$" })
    input("<Esc>", { "$", "beta", "$" }, "n")
    screen(2, "β")
  end)

  check("ordinary words and intentional postfixes", function()
    for _, word in ipairs({ "what", "that", "chat", "fund", "ord", "asp", "and", "set", "inn", "pu", "ox", "iso", "outer", "trace" }) do
      math()
      input("i" .. word, "$ " .. word .. " $", "i")
      input("<Esc>", "$ " .. word .. " $", "n")
    end
    math()
    input("ixhat", "$ hat(x) $")
    input("<Esc>", "$ hat(x) $", "n")
    math()
    input("iw hat", "$ hat(w) $")
    input("<Esc>", "$ hat(w) $", "n")
    math()
    input("iand", "$ and $", "i")
    input("<Tab>", "$ inter $")
    input("<Esc>", "$ inter $", "n")
  end)

  check("native slash and fraction (E1/S3)", function()
    math()
    input("ix/y<Esc>", "$ x/y $", "n")
    math()
    input("i//", "$ frac(a, b) $", "s")
    input("x<Tab>", "$ frac(x, b) $", "s")
    input("y<Tab><Esc>", "$ frac(x, y) $", "n")
  end)

  check("derivative and integral stops (S6)", function()
    math()
    input("ipar", "$ par $", "i")
    input("<Tab>", "$ frac(partial y, partial x) $", "s")
    input("f<Tab>", "$ frac(partial f, partial x) $", "s")
    input("t<Tab><Esc>", "$ frac(partial f, partial t) $", "n")
    math()
    input("idint", "$ integral_0^1 f(x) thin dif x $", "s")
    input("a<Tab>", "$ integral_a^1 f(x) thin dif x $", "s")
    input("b<Tab>", "$ integral_a^b f(x) thin dif x $", "s")
    input("y<Tab>", "$ integral_a^b y thin dif x $", "s")
    input("t<Tab><Esc>", "$ integral_a^b y thin dif t $", "n")
    math()
    input("ioint", "$ integral.cont_C f thin dif s $", "s")
    input("G<Tab>", "$ integral.cont_G f thin dif s $", "s")
    input("F<Tab>", "$ integral.cont_G F thin dif s $", "s")
    input("r<Tab><Esc>", "$ integral.cont_G F thin dif r $", "n")
    math()
    input("iiint", "$ integral.double_D f(x, y) thin dif A $", "s")
    input("R<Tab>", "$ integral.double_R f(x, y) thin dif A $", "s")
    input("g<Tab>", "$ integral.double_R g thin dif A $", "s")
    input("S<Tab><Esc>", "$ integral.double_R g thin dif S $", "n")
    math()
    input("iiiint", "$ integral.triple_V f(x, y, z) thin dif V $", "s")
    input("B<Tab>", "$ integral.triple_B f(x, y, z) thin dif V $", "s")
    input("rho<Tab>", "$ integral.triple_B rho thin dif V $", "s")
    input("V<Tab><Esc>", "$ integral.triple_B rho thin dif V $", "n")
  end)

  check("scripts, linked stops and identity (S4/S6/S11)", function()
    math()
    input("ix3", "$ x_3 $")
    input("4", "$ x_(34) $")
    input("<Esc>", "$ x_(34) $", "n")
    math()
    input("iparn", "$ frac(partial^n y, partial x^n) $", "s")
    input("3", "$ frac(partial^3 y, partial x^3) $", "i")
    input("<Tab>", "$ frac(partial^3 y, partial x^3) $", "s")
    input("f<Tab>", "$ frac(partial^3 f, partial x^3) $", "s")
    input("t<Tab><Esc>", "$ frac(partial^3 f, partial t^3) $", "n")
    math()
    input("iiden4", "$ mat(1, 0, 0, 0; 0, 1, 0, 0; 0, 0, 1, 0; 0, 0, 0, 1) $")
    input("<Esc>", "$ mat(1, 0, 0, 0; 0, 1, 0, 0; 0, 0, 1, 0; 0, 0, 0, 1) $", "n")
    math()
    input("iiden0<Esc>", "$ iden0 $", "n")
  end)

  check("visual Unicode and multiline wrapping (R9/S7)", function()
    reset("$ é + β $")
    input("2lv4lS<Esc>", "$ sqrt(é + β) $", "n")
    input("u", "$ é + β $", "n")
    reset({ "$ é + β", "  + γ $" })
    input("2lvj04l<F6><Esc>", { "$ sqrt(é + β", "  + γ) $" }, "n")
  end)

  check("undo and skip-undo (R8)", function()
    math()
    input("i@", "$ @ $", "i")
    input("a", "$ alpha $")
    input("<Esc>u", "$ @a $", "n")
    math()
    input("iz", "$ z $", "i")
    input("z", "$ done $")
    input("<Esc>u", "$ z $", "n")
  end)

  check("scope protections (R2/R5)", function()
    for _, template in ipairs({ "See |", "// $ | $", "/* $ | $ */", "`$ | $`", '$ "|"$', "$ op(\"|\") $" }) do
      local at = template:find("|", 1, true)
      reset(template:gsub("|", ""), 1, at - 1)
      input("i@a<Esc>", (template:gsub("|", "@a")), "n")
    end
    reset("$ \\ $", 1, 3)
    input("i@a<Esc>", "$ \\@a $", "n")
  end)

  check("switches, fallback and collisions (P1/P4/P5/E2)", function()
    reset("")
    input(":Typst suite disable<CR>imk<Esc>", "mk", "n")
    input(":Typst suite enable<CR>o<Tab><Esc>", { "mk", "\t" }, "n")
    reset("$$", 1, 1)
    input("i<BS><Esc>", "", "n")
    reset("")
    run([[vim.keymap.set("i", "<Tab>", "owned", { buffer = true })]])
    input(":Typst profile lecture<CR>:Typst profile suite<CR>i<Tab><Esc>", "owned", "n")
    assert(run([[return vim.fn.maparg("<Tab>", "i") == "owned"]]))
    run([[require("typst").setup({ lsp = { enabled = false }, snippets = { tab = false } })]])
    reset("")
    input(":Typst profile suite<CR>i<Tab><Esc>", "\t", "n")
    assert(run([[return not require("typst").config.get().snippets.tab]]))
  end)

  check("batched input and reveal (P3/V1)", function()
    reset({ "$ alpha + beta = gamma $", "" }, 2, 0)
    local text = ("ordinary words "):rep(40)
    input("i" .. text, { "$ alpha + beta = gamma $", text }, "i")
    screen(1, "α + β = γ")
    input("<Up>", { "$ alpha + beta = gamma $", text }, "i")
    assert(vim.wait(500, function() return rpc("nvim_win_get_cursor", 0)[1] == 1 end))
    screen(1, "$ alpha + beta = gamma $")
    input("<Esc>", { "$ alpha + beta = gamma $", text }, "n")
    screen(1, "α + β = γ")
    math()
    input("i", "$  $", "i")
    assert(rpc("nvim_paste", "@a", false, -1))
    input("<Esc>", "$ @a $", "n")
  end)

  check("JSON settings reload (R10)", function()
    run([[
      local path = vim.fn.getcwd() .. "/rules.json"
      vim.fn.writefile({ '[{"trigger":"qq","replacement":"first","options":"mA"}]' }, path)
      require("typst").setup({ profile = "suite", lsp = { enabled = false }, snippets = { files = { path } } })
    ]])
    math()
    input("iqq", "$ first $")
    input("<Esc>", "$ first $", "n")
    run([[vim.fn.writefile({ '[{"trigger":"qq","replacement":"second","options":"mA"}]' }, "rules.json")]])
    input(":Typst snippets reload<CR>02lce", "$  $", "i")
    input("qq", "$ second $")
    input("<Esc>", "$ second $", "n")
    run([[vim.fn.writefile({ "{" }, "rules.json")]])
    input(":Typst snippets reload<CR>02lce", "$  $", "i")
    input("qq", "$ second $")
    input("<Esc>", "$ second $", "n")
  end)

  assert(#failures == 0, table.concat(failures, "\n"))
end, debug.traceback)
vim.fn.jobstop(child)
vim.fn.delete(dir, "rf")
assert(ok, failure)
