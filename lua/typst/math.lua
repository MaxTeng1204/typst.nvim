local M = {}
local api, uv = vim.api, vim.uv
local namespace = api.nvim_create_namespace("typst.nvim.math")
local popup_ns = api.nvim_create_namespace("typst.nvim.math.popup")
local attached = {}
local observed = setmetatable({}, { __mode = "k" })
local hl_group_id
local query

local symbols = {
  alpha = "α", beta = "β", gamma = "γ", delta = "δ", epsilon = "ε",
  zeta = "ζ", eta = "η", theta = "θ", iota = "ι", kappa = "κ",
  lambda = "λ", mu = "μ", nu = "ν", xi = "ξ", omicron = "ο", pi = "π",
  rho = "ρ", sigma = "σ", tau = "τ", upsilon = "υ", phi = "φ",
  chi = "χ", psi = "ψ", omega = "ω",
  Gamma = "Γ", Delta = "Δ", Theta = "Θ", Lambda = "Λ", Xi = "Ξ",
  Pi = "Π", Sigma = "Σ", Phi = "Φ", Psi = "Ψ", Omega = "Ω",
  infinity = "∞", ["in"] = "∈", forall = "∀", exists = "∃",
  ["->"] = "→", ["<-"] = "←", ["<->"] = "↔", ["=>"] = "⇒",
  ["<="] = "≤", [">="] = "≥", ["!="] = "≠", ["+-"] = "±",
}

local ext_symbols = {
  ["epsilon.alt"] = "ϵ", ["theta.alt"] = "ϑ", ["phi.alt"] = "ϕ", ["sigma.alt"] = "ς",
  ["pi.alt"] = "ϖ", ["rho.alt"] = "ϱ", ["kappa.alt"] = "ϰ",
  nabla = "∇", partial = "∂", emptyset = "∅", times = "×",
  dot = "·", ["dot.op"] = "·", ["dot.c"] = "·", dots = "…", ["dots.h"] = "⋯", ["dots.v"] = "⋮",
  ["plus.minus"] = "±", ["minus.plus"] = "∓",
  subset = "⊂", ["subset.eq"] = "⊆", supset = "⊃", ["supset.eq"] = "⊇",
  union = "∪", ["union.big"] = "⋃", inter = "∩", ["inter.big"] = "⋂",
  without = "∖", ["in.not"] = "∉", ["exists.not"] = "∄",
  equiv = "≡", approx = "≈", tilde = "∼", ["tilde.eq"] = "≃", prop = "∝",
  degree = "°", parallel = "∥", perp = "⊥", dagger = "†",
  ["plus.o"] = "⊕", ["times.o"] = "⊗",
  sum = "∑", product = "∏", integral = "∫", ["integral.cont"] = "∮",
  ["integral.double"] = "∬", ["integral.triple"] = "∭", dif = "d",
  ["arrow.r"] = "→", ["arrow.l"] = "←", ["arrow.l.r"] = "↔",
  ["arrow.r.double"] = "⇒", ["arrow.l.double"] = "⇐", ["arrow.l.r.double"] = "⇔",
  ["arrow.r.bar"] = "↦",
  ["angle.l"] = "⟨", ["angle.r"] = "⟩", ["chevron.l"] = "⟨", ["chevron.r"] = "⟩",
  ["floor.l"] = "⌊", ["floor.r"] = "⌋", ["ceil.l"] = "⌈", ["ceil.r"] = "⌉",
  ["bar.v"] = "|", ["-|"] = "∓",
}

local operators = {}
for name in ([[sin cos tan cot sec csc arcsin arccos arctan sinh cosh tanh coth sech csch
exp log ln det lim max min sup inf gcd mod Re Im]]):gmatch("%S+") do
  operators[name] = true
end

local fractions = {
  ["1/2"] = "½", ["1/3"] = "⅓", ["2/3"] = "⅔", ["1/4"] = "¼", ["3/4"] = "¾",
  ["1/5"] = "⅕", ["2/5"] = "⅖", ["3/5"] = "⅗", ["4/5"] = "⅘",
  ["1/6"] = "⅙", ["5/6"] = "⅚", ["1/7"] = "⅐",
  ["1/8"] = "⅛", ["3/8"] = "⅜", ["5/8"] = "⅝", ["7/8"] = "⅞",
  ["1/9"] = "⅑", ["1/10"] = "⅒",
}

local sup_map = {
  ["0"] = "⁰", ["1"] = "¹", ["2"] = "²", ["3"] = "³", ["4"] = "⁴",
  ["5"] = "⁵", ["6"] = "⁶", ["7"] = "⁷", ["8"] = "⁸", ["9"] = "⁹",
  ["+"] = "⁺", ["-"] = "⁻", ["−"] = "⁻", ["="] = "⁼", ["("] = "⁽", [")"] = "⁾",
  a = "ᵃ", b = "ᵇ", c = "ᶜ", d = "ᵈ", e = "ᵉ", f = "ᶠ", g = "ᵍ", h = "ʰ",
  i = "ⁱ", j = "ʲ", k = "ᵏ", l = "ˡ", m = "ᵐ", n = "ⁿ", o = "ᵒ", p = "ᵖ",
  r = "ʳ", s = "ˢ", t = "ᵗ", u = "ᵘ", v = "ᵛ", w = "ʷ", x = "ˣ", y = "ʸ", z = "ᶻ",
}

local sub_map = {
  ["0"] = "₀", ["1"] = "₁", ["2"] = "₂", ["3"] = "₃", ["4"] = "₄",
  ["5"] = "₅", ["6"] = "₆", ["7"] = "₇", ["8"] = "₈", ["9"] = "₉",
  ["+"] = "₊", ["-"] = "₋", ["−"] = "₋", ["="] = "₌", ["("] = "₍", [")"] = "₎",
  a = "ₐ", e = "ₑ", h = "ₕ", i = "ᵢ", j = "ⱼ", k = "ₖ", l = "ₗ", m = "ₘ",
  n = "ₙ", o = "ₒ", p = "ₚ", r = "ᵣ", s = "ₛ", t = "ₜ", u = "ᵤ", v = "ᵥ", x = "ₓ",
}

local accents = {
  hat = "\204\130", bar = "\204\132", dot = "\204\135",
  tilde = "\204\131", arrow = "\226\131\151", underline = "\204\178",
}

local accent_chars = {
  ["^"] = "\204\130", ["¯"] = "\204\132", ["."] = "\204\135",
  ["~"] = "\204\131", ["¨"] = "\204\136",
}

local font_maps = {
  bb = {
    A = "𝔸", B = "𝔹", C = "ℂ", D = "𝔻", E = "𝔼", F = "𝔽", G = "𝔾", H = "ℍ",
    I = "𝕀", J = "𝕁", K = "𝕂", L = "𝕃", M = "𝕄", N = "ℕ", O = "𝕆", P = "ℙ",
    Q = "ℚ", R = "ℝ", S = "𝕊", T = "𝕋", U = "𝕌", V = "𝕍", W = "𝕎", X = "𝕏",
    Y = "𝕐", Z = "ℤ", ["1"] = "𝟙",
  },
  cal = {
    A = "𝒜", B = "ℬ", C = "𝒞", D = "𝒟", E = "ℰ", F = "ℱ", G = "𝒢", H = "ℋ",
    I = "ℐ", J = "𝒥", K = "𝒦", L = "ℒ", M = "ℳ", N = "𝒩", O = "𝒪", P = "𝒫",
    Q = "𝒬", R = "ℛ", S = "𝒮", T = "𝒯", U = "𝒰", V = "𝒱", W = "𝒲", X = "𝒳",
    Y = "𝒴", Z = "𝒵",
  },
  frak = {
    A = "𝔄", B = "𝔅", C = "ℭ", D = "𝔇", E = "𝔈", F = "𝔉", G = "𝔊", H = "ℌ",
    I = "ℑ", J = "𝔍", K = "𝔎", L = "𝔏", M = "𝔐", N = "𝔑", O = "𝔒", P = "𝔓",
    Q = "𝔔", R = "ℜ", S = "𝔖", T = "𝔗", U = "𝔘", V = "𝔙", W = "𝔚", X = "𝔛",
    Y = "𝔜", Z = "ℨ",
    a = "𝔞", b = "𝔟", c = "𝔠", d = "𝔡", e = "𝔢", f = "𝔣", g = "𝔤", h = "𝔥",
    i = "𝔦", j = "𝔧", k = "𝔨", l = "𝔩", m = "𝔪", n = "𝔫", o = "𝔬", p = "𝔭",
    q = "𝔮", r = "𝔯", s = "𝔰", t = "𝔱", u = "𝔲", v = "𝔳", w = "𝔴", x = "𝔵",
    y = "𝔶", z = "𝔷",
  },
}

local delimiters = { ["("] = ")", ["["] = "]", ["{"] = "}", ["|"] = "|", ["⟨"] = "⟩", ["⌊"] = "⌋", ["⌈"] = "⌉" }
local skip_brackets = {
  string = true, comment = true, raw_span = true, raw_blck = true, raw_block = true, escape = true, ERROR = true,
}

local function define_highlights()
  api.nvim_set_hl(0, "TypstMathBracket1", { link = "Function", default = true })
  api.nvim_set_hl(0, "TypstMathBracket2", { link = "Type", default = true })
  api.nvim_set_hl(0, "TypstMathBracket3", { link = "Special", default = true })
  api.nvim_set_hl(0, "TypstMathBracket4", { link = "Constant", default = true })
  api.nvim_set_hl(0, "TypstMathBracketMatch", { link = "MatchParen", default = true })
  api.nvim_set_hl(0, "TypstMathDollar", { link = "Special", default = true })
end

local function lookup(token, opts)
  local overrides = opts.symbols
  if overrides and overrides[token] ~= nil then
    if overrides[token] == false then return nil, true end
    return overrides[token]
  end
  return symbols[token] or (opts.extended and ext_symbols[token]) or nil
end

local function map_chars(text, table_map)
  local out = {}
  local count = vim.fn.strchars(text)
  if count == 0 then return nil end
  for i = 0, count - 1 do
    local ch = vim.fn.strcharpart(text, i, 1)
    local mapped = table_map[ch]
    if not mapped then return nil end
    out[#out + 1] = mapped
  end
  return table.concat(out)
end

local function render_node(node, source, base, opts)
  local _, from, _, to = node:range()
  from, to = from - base, to - base
  local token = source:sub(from + 1, to)
  local kind = node:type()

  if kind == "ident" or kind == "shorthand" or (opts.extended and kind == "field") then
    local glyph, disabled = lookup(token, opts)
    if disabled then return nil end
    if glyph then return glyph end
    if opts.extended and kind == "ident" and operators[token] then return token end
    return nil
  elseif (kind == "letter" or kind == "number") and token:match("^[%w.]+$") then
    return token
  elseif kind == "symbol" then
    if token:match("^[+=<>,:|%-]$") then
      return token == "-" and "−" or token
    end
    if opts.extended and token:match("^[|!]$") then
      return token
    end
    return nil
  end

  if not opts.extended then return nil end

  if kind == "formula" then
    local result, edge = {}, from
    for child in node:iter_children() do
      local _, cf, _, ct = child:range()
      cf, ct = cf - base, ct - base
      local piece = render_node(child, source, base, opts)
      if not piece then return nil end
      result[#result + 1] = source:sub(edge + 1, cf) .. piece
      edge = ct
    end
    return table.concat(result)
  elseif kind == "string" then
    if #token >= 2 and token:sub(1, 1) == '"' and token:sub(-1) == '"' and not token:find("\\", 1, true) then
      return token:sub(2, -2)
    end
    return nil
  elseif kind == "group" then
    local first, last = node:child(0), node:child(node:child_count() - 1)
    if not first or not last or first == last then return nil end
    local open = source:sub(select(2, first:start()) - base + 1, select(2, first:end_()) - base)
    local close = source:sub(select(2, last:start()) - base + 1, select(2, last:end_()) - base)
    if delimiters[open] ~= close then return nil end
    local inner = node:named_child(0)
    local body = inner and render_node(inner, source, base, opts) or ""
    if inner and not body then return nil end
    return open .. body .. close
  elseif kind == "fraction" then
    local a, b = node:named_child(0), node:named_child(1)
    if not a or not b then return nil end
    local na, nb = render_node(a, source, base, opts), render_node(b, source, base, opts)
    if not na or not nb then return nil end
    local key = vim.trim(na) .. "/" .. vim.trim(nb)
    if opts.symbols and opts.symbols[key] ~= nil then
      return opts.symbols[key] or nil
    end
    return fractions[key]
  elseif kind == "attach" then
    local base_node = node:child(0)
    local sub_node = node:field("sub")[1]
    local sup_node = node:field("sup")[1]
    if not base_node then return nil end
    local out = render_node(base_node, source, base, opts)
    if not out then return nil end
    local function script_text(script_node, cmap)
      local target = script_node:type() == "group" and script_node:named_child(0) or script_node
      local rendered = target and render_node(target, source, base, opts)
      if not rendered then return nil end
      return map_chars((rendered:gsub("%s+", "")), cmap)
    end
    if sub_node then
      local s = script_text(sub_node, sub_map)
      if not s then return nil end
      out = out .. s
    end
    if sup_node then
      local s = script_text(sup_node, sup_map)
      if not s then return nil end
      out = out .. s
    end
    return out
  elseif kind == "call" then
    local callee = node:field("item")[1] or node:named_child(0)
    if not callee then return nil end
    local _, cf, _, ct = callee:range()
    local name = source:sub(cf - base + 1, ct - base)
    local args = {}
    for i = 0, node:named_child_count() - 1 do
      local child = node:named_child(i)
      if child ~= callee then args[#args + 1] = child end
    end
    if name == "frac" and #args == 2 then
      local na, nb = render_node(args[1], source, base, opts), render_node(args[2], source, base, opts)
      if not na or not nb then return nil end
      local key = vim.trim(na) .. "/" .. vim.trim(nb)
      if opts.symbols and opts.symbols[key] ~= nil then return opts.symbols[key] or nil end
      return fractions[key]
    elseif name == "op" and #args == 1 then
      return render_node(args[1], source, base, opts)
    elseif accents[name] and #args == 1 then
      local inner = render_node(args[1], source, base, opts)
      if not inner or vim.fn.strchars(inner) ~= 1 then return nil end
      return inner .. accents[name]
    elseif name == "accent" and #args == 2 then
      local inner = render_node(args[1], source, base, opts)
      local mark = render_node(args[2], source, base, opts)
      local combining = mark and accent_chars[mark]
      if not inner or not combining or vim.fn.strchars(inner) ~= 1 then return nil end
      return inner .. combining
    elseif font_maps[name] and #args == 1 then
      local inner = render_node(args[1], source, base, opts)
      return inner and map_chars(inner, font_maps[name])
    elseif name == "upright" and #args == 1 then
      return render_node(args[1], source, base, opts)
    elseif (name == "lr" or name == "mid") and #args == 1 then
      local inner = render_node(args[1], source, base, opts)
      return inner and inner:gsub("%s+", "")
    elseif name == "text" and (#args == 1 or #args == 2) then
      return render_node(args[#args], source, base, opts)
    elseif operators[name] and #args == 1 then
      local inner = render_node(args[1], source, base, opts)
      return inner and (name .. "(" .. inner .. ")")
    end
  end
end

local function display(node, buf, opts, with_spans)
  local row, start_col, end_row, end_col = node:range()
  local formula = node:named_child(0)
  if row ~= end_row or node:has_error() or not formula or formula:type() ~= "formula" then
    return
  end
  local source = vim.treesitter.get_node_text(node, buf)
  if source:find("\t", 1, true) then
    return
  end

  local result, spans = {}, with_spans and {} or nil
  local edge = select(2, formula:start()) - start_col
  local disp_pos = 0
  for child in formula:iter_children() do
    local _, from, _, to = child:range()
    from, to = from - start_col, to - start_col
    local glyph = render_node(child, source, start_col, opts)
    if not glyph then
      return
    end
    local gap = source:sub(edge + 1, from)
    if spans and #gap > 0 then
      spans[#spans + 1] = { sa = edge, sb = from, da = disp_pos, db = disp_pos + #gap }
    end
    disp_pos = disp_pos + #gap
    if spans then
      spans[#spans + 1] = { sa = from, sb = to, da = disp_pos, db = disp_pos + #glyph }
    end
    disp_pos = disp_pos + #glyph
    result[#result + 1] = gap .. glyph
    edge = to
  end
  local text = table.concat(result)
  if text ~= "" then
    if with_spans then
      return text, row, start_col, end_col, spans
    end
    -- Overlay padding leaves adjacent markup at its original screen column.
    return text .. string.rep(" ", math.max(0, vim.fn.strdisplaywidth(source) - vim.fn.strdisplaywidth(text))),
      row, start_col, end_col
  end
end

local function editing()
  local mode = api.nvim_get_mode().mode:sub(1, 1)
  return mode == "i" or mode == "R" or mode == "s" or mode == "S" or mode == "\19"
end

local function redraw(buf)
  if api.nvim_buf_is_loaded(buf) then
    api.nvim__redraw({ buf = buf, valid = false, flush = false })
  end
end

local function pos_in(r, c, sr, sc, er, ec)
  return (r > sr or (r == sr and c >= sc)) and (r < er or (r == er and c <= ec))
end

local function math_node_at(parser, row, col)
  local tree = parser and parser:trees()[1]
  if not tree then return nil end
  local node = tree:root():named_descendant_for_range(row, col, row, col)
  while node and node:type() ~= "math" do node = node:parent() end
  return node
end

local function highlight_node(buf, node, opts, cur_row, cur_col)
  local sr, sc, er, ec = node:range()
  local cursor_here = cur_row and pos_in(cur_row, cur_col, sr, sc, er, ec)

  if opts.dollars and cursor_here then
    local first, last = node:child(0), node:child(node:child_count() - 1)
    if first and last and first ~= last and first:type() == "$" and last:type() == "$" then
      for _, tok in ipairs({ first, last }) do
        local r1, c1, r2, c2 = tok:range()
        if r1 == r2 then
          api.nvim_buf_set_extmark(buf, namespace, r1, c1, {
            end_col = c2, hl_group = "TypstMathDollar", ephemeral = true, priority = 200,
          })
        end
      end
    end
  end

  if not (opts.brackets or opts.highlight) then return end

  local pairs_list = {}
  local function walk(cur, depth)
    local kind = cur:type()
    if skip_brackets[kind] then return end
    local next_depth = depth
    if kind == "group" or kind == "call" then
      local first, last
      if kind == "group" then
        first, last = cur:child(0), cur:child(cur:child_count() - 1)
      else
        first, last = cur:child(1), cur:child(cur:child_count() - 1)
      end
      if first and last and first ~= last then
        local open_text = vim.treesitter.get_node_text(first, buf)
        local close_text = vim.treesitter.get_node_text(last, buf)
        if delimiters[open_text] == close_text then
          next_depth = depth + 1
          pairs_list[#pairs_list + 1] = { open = first, close = last, depth = next_depth }
        end
      end
    end
    for child in cur:iter_children() do
      walk(child, next_depth)
    end
  end
  walk(node, 0)

  local enclosing
  if opts.highlight and cursor_here then
    for _, pair in ipairs(pairs_list) do
      local osr, osc = pair.open:start()
      local cer, cec = pair.close:end_()
      if pos_in(cur_row, cur_col, osr, osc, cer, cec) then
        enclosing = pair
      end
    end
  end

  for _, pair in ipairs(pairs_list) do
    local hl
    if opts.highlight and pair == enclosing then
      hl = "TypstMathBracketMatch"
    elseif opts.brackets then
      hl = "TypstMathBracket" .. ((pair.depth - 1) % 4 + 1)
    end
    if hl then
      for _, tok in ipairs({ pair.open, pair.close }) do
        local r1, c1, r2, c2 = tok:range()
        if r1 == r2 then
          api.nvim_buf_set_extmark(buf, namespace, r1, c1, {
            end_col = c2, hl_group = hl, ephemeral = true, priority = 200,
          })
        end
      end
    end
  end
end

local function close_popup(state)
  if state.popup_win and api.nvim_win_is_valid(state.popup_win) then
    pcall(api.nvim_win_close, state.popup_win, true)
  end
  state.popup_win = nil
  state.popup_map = nil
end

local function popup_suppressed()
  local mode = api.nvim_get_mode().mode:sub(1, 1)
  if mode == "v" or mode == "V" or mode == "\22" or mode == "s" or mode == "S" or mode == "\19" then
    return true
  end
  local cmp, blink = package.loaded.cmp, package.loaded["blink.cmp"]
  return vim.fn.pumvisible() ~= 0
    or (cmp and cmp.visible and cmp.visible())
    or (blink and blink.is_visible and blink.is_visible())
end

local ensure_parse

local function update_popup(buf, state)
  if not state.opts.popup then return end
  if api.nvim_get_current_buf() ~= buf or popup_suppressed() then
    return close_popup(state)
  end
  local win = api.nvim_get_current_win()
  local win_w = api.nvim_win_get_width(win)
  if win_w < 8 then return close_popup(state) end

  ensure_parse(buf, state)
  local cur = api.nvim_win_get_cursor(win)
  local row, col = cur[1] - 1, cur[2]
  local node = math_node_at(state.parser, row, col)
  if not node then return close_popup(state) end
  local sr, sc, er, ec = node:range()
  if sr ~= er then return close_popup(state) end

  local text, _, _, _, spans = display(node, buf, state.opts, true)
  if not text then
    local source = vim.treesitter.get_node_text(node, buf)
    text = source:gsub("^%$%s*", ""):gsub("%s*%$$", "")
    spans = { { sa = 1, sb = #source - 1, da = 0, db = #text } }
  end

  local rel = col - sc
  local insert_at = #text
  for _, sp in ipairs(spans) do
    if rel <= sp.sa then
      insert_at = sp.da
      break
    elseif rel < sp.sb then
      insert_at = sp.da
      break
    end
  end
  local marker = state.opts.popup_cursor or ""
  local shown = text:sub(1, insert_at) .. marker .. text:sub(insert_at + 1)
  local max_w = math.max(4, win_w - 2)
  if vim.fn.strdisplaywidth(shown) > max_w then
    shown = vim.fn.strcharpart(shown, 0, max_w)
  end
  local width = math.max(1, vim.fn.strdisplaywidth(shown))

  if not state.popup_buf or not api.nvim_buf_is_valid(state.popup_buf) then
    state.popup_buf = api.nvim_create_buf(false, true)
    vim.bo[state.popup_buf].bufhidden = "hide"
    vim.bo[state.popup_buf].swapfile = false
  end
  api.nvim_buf_set_lines(state.popup_buf, 0, -1, false, { shown })
  api.nvim_buf_clear_namespace(state.popup_buf, popup_ns, 0, -1)
  if state.opts.popup_highlight and #marker > 0 and insert_at + #marker <= #shown then
    api.nvim_buf_set_extmark(state.popup_buf, popup_ns, 0, insert_at, {
      end_col = insert_at + #marker, hl_group = "TypstMathBracketMatch",
    })
  end

  local win_row = vim.fn.winline() - 1
  local win_h = api.nvim_win_get_height(win)
  local above = state.opts.popup_above and win_row >= 1
  local float_row = above and (win_row - 1) or math.min(win_h - 1, win_row + 1)
  local float_col = math.max(0, math.min(sc, win_w - width))
  local cfg = {
    relative = "win", win = win, row = float_row, col = float_col,
    width = width, height = 1, style = "minimal", focusable = false, zindex = 45,
  }
  if state.popup_win and api.nvim_win_is_valid(state.popup_win) then
    api.nvim_win_set_config(state.popup_win, cfg)
  else
    state.popup_win = api.nvim_open_win(state.popup_buf, false, cfg)
  end
  state.popup_map = {
    win = win, row = sr, base_col = sc, spans = spans,
    marker_col = vim.fn.strdisplaywidth(text:sub(1, insert_at)),
    marker_w = vim.fn.strdisplaywidth(marker),
    text = text,
  }
end

function M.jump_from_popup(col)
  local buf = api.nvim_get_current_buf()
  local state = attached[buf]
  if not state or not state.opts.clickable or vim.o.mouse == "" or not state.popup_map then
    return false
  end
  if type(col) ~= "number" or col < 0 then return false end
  local map = state.popup_map
  if not api.nvim_win_is_valid(map.win) then return false end
  local target_disp = col
  if map.marker_w > 0 and target_disp >= map.marker_col then
    target_disp = math.max(map.marker_col, target_disp - map.marker_w)
  end
  -- Convert display column to byte offset in rendered text.
  local byte_pos = 0
  local width_acc = 0
  for i = 0, vim.fn.strchars(map.text) - 1 do
    local ch = vim.fn.strcharpart(map.text, i, 1)
    local w = vim.fn.strdisplaywidth(ch)
    if width_acc + w > target_disp then break end
    width_acc = width_acc + w
    byte_pos = byte_pos + #ch
  end
  local src_rel
  for _, sp in ipairs(map.spans) do
    if byte_pos <= sp.db then
      src_rel = sp.sa
      break
    end
    src_rel = sp.sb
  end
  if not src_rel then return false end
  local line = api.nvim_buf_get_lines(buf, map.row, map.row + 1, false)[1] or ""
  local dst = math.max(0, math.min(#line, map.base_col + src_rel))
  api.nvim_win_set_cursor(map.win, { map.row + 1, dst })
  update_popup(buf, state)
  return true
end

local function cancel_dwell(state)
  if state.dwell_timer then
    state.dwell_timer:stop()
    state.dwell_timer:close()
    state.dwell_timer = nil
  end
end

local function schedule_dwell(buf, state)
  cancel_dwell(state)
  local prev = state.dwell_node
  state.dwell_node = nil
  if prev then redraw(buf) end
  if (state.opts.reveal_delay or 0) <= 0 or editing() or api.nvim_get_current_buf() ~= buf then
    return
  end
  local win = api.nvim_get_current_win()
  local cur = api.nvim_win_get_cursor(win)
  local r, c = cur[1] - 1, cur[2]
  local node = math_node_at(state.parser, r, c)
  if not node then return end
  local sr, sc, er, ec = node:range()
  if sr ~= er then return end
  local timer = uv.new_timer()
  state.dwell_timer = timer
  timer:start(state.opts.reveal_delay, 0, vim.schedule_wrap(function()
    if attached[buf] ~= state or state.dwell_timer ~= timer then return end
    cancel_dwell(state)
    if editing() or api.nvim_get_current_buf() ~= buf or api.nvim_get_current_win() ~= win then return end
    local now = api.nvim_win_get_cursor(win)
    if pos_in(now[1] - 1, now[2], sr, sc, er, ec) then
      state.dwell_node = { sr, sc, ec }
      redraw(buf)
    end
  end))
end

ensure_parse = function(buf, state)
  local parser = state.parser
  local tick = api.nvim_buf_get_changedtick(buf)
  local highlighter = vim.treesitter.highlighter.active[buf]
  -- The native highlighter already drives this parser when it is active.
  if not (highlighter and highlighter.tree == parser) and not parser:is_valid(true)
    and not state.pending and state.attempted ~= tick
  then
    state.attempted = tick
    state.pending = true
    local deferred = false
    parser:parse(false, function(err)
      if attached[buf] ~= state then
        return
      end
      state.pending = false
      if deferred and not err then
        redraw(buf)
        if state.opts.popup then
          vim.schedule(function()
            if attached[buf] == state then update_popup(buf, state) end
          end)
        end
      end
    end)
    deferred = true
  end
  if parser:is_valid(true) then
    state.edited = nil
  end
end

local function on_win(_, win, buf, top, bottom)
  local state = attached[buf]
  if not state then
    return false
  end
  local opts = state.opts
  local is_current = buf == api.nvim_get_current_buf() and win == api.nvim_get_current_win()
  local cur_row, cur_col
  if is_current then
    local cur = api.nvim_win_get_cursor(win)
    cur_row, cur_col = cur[1] - 1, cur[2]
  end

  local is_editing = editing() and buf == api.nvim_get_current_buf()
  local suppress_overlays = opts.reveal == "source" or (is_editing and state.reveal == "buffer")
  local reveal_row = (is_editing and is_current and state.reveal == "line") and cur_row or nil
  local reveal_cursor = (is_editing and is_current and state.reveal == "cursor")
  local dwell = (not is_editing and is_current) and state.dwell_node or nil

  ensure_parse(buf, state)
  local parser = state.parser
  -- Tree-sitter shifts the existing tree with buffer edits while a parse is pending.
  local tree = parser:trees()[1]
  if not tree then
    return false
  end
  local want_hl = opts.brackets or opts.highlight or opts.dollars
  for _, node in query:iter_captures(tree:root(), buf, top, bottom + 1) do
    local row, sc, er, ec = node:range()
    local edited = state.edited and state.edited[row]
    local revealed = suppress_overlays
      or row == reveal_row
      or (reveal_cursor and cur_row == row and cur_col >= sc and cur_col <= ec)
      or (dwell and dwell[1] == row and dwell[2] == sc and dwell[3] == ec)
    local overlaid = false
    if not revealed and not node:has_changes() and (not edited or ec <= edited) then
      local text, line, col, end_col = display(node, buf, opts)
      if text then
        api.nvim_buf_set_extmark(buf, namespace, line, col, {
          end_col = end_col,
          ephemeral = true,
          virt_text = { { text, "Normal" } },
          virt_text_pos = "overlay",
          virt_text_hide = true,
        })
        overlaid = true
      end
    end
    if want_hl and not overlaid and not node:has_changes() then
      highlight_node(buf, node, opts, cur_row, cur_col)
    end
  end
  return false
end

function M.detach(buf)
  buf = buf and buf ~= 0 and buf or api.nvim_get_current_buf()
  local state = attached[buf]
  if state then
    attached[buf] = nil
    cancel_dwell(state)
    close_popup(state)
    if state.popup_buf and api.nvim_buf_is_valid(state.popup_buf) then
      pcall(api.nvim_buf_delete, state.popup_buf, { force = true })
    end
    if state.unsubscribe then
      state.unsubscribe()
    end
    pcall(api.nvim_del_augroup_by_id, state.group)
    redraw(buf)
    if next(attached) == nil then
      api.nvim_set_decoration_provider(namespace, {})
    end
  end
end

function M.attach(buf)
  buf = buf and buf ~= 0 and buf or api.nvim_get_current_buf()
  if attached[buf] or vim.bo[buf].filetype ~= "typst" then
    return
  end
  local options = require("typst.config").get(buf).math
  local has_extras = options.brackets or options.highlight or options.dollars or options.popup
  if not options.enabled or (options.reveal == "source" and not has_extras) then
    return
  end
  local available, parser = pcall(vim.treesitter.get_parser, buf, "typst")
  if not available or not parser then
    return
  end
  if not query then
    local ok, parsed = pcall(vim.treesitter.query.parse, "typst", "(math) @math")
    if not ok then
      return
    end
    query = parsed
  end
  define_highlights()
  if not hl_group_id then
    hl_group_id = api.nvim_create_augroup("TypstMathHighlights", {})
    api.nvim_create_autocmd("ColorScheme", { group = hl_group_id, callback = define_highlights })
  end
  if next(attached) == nil then
    api.nvim_set_decoration_provider(namespace, { on_win = on_win })
  end

  local group = api.nvim_create_augroup("TypstInlineMath" .. buf, {})
  local state = {
    group = group,
    reveal = options.reveal,
    opts = options,
    parser = parser,
  }
  attached[buf] = state
  if not observed[parser] then
    state.unsubscribe = parser:register_cbs({
      on_bytes = function(_, _, row, col, _, old_rows, old_cols, _, new_rows, new_cols)
        local current = attached[buf]
        if not current or current.parser ~= parser then
          return
        end
        local edited = current.edited or {}
        if old_rows ~= 0 or new_rows ~= 0 then
          local shifted = {}
          local old_last = row + old_rows
          for line, first in pairs(edited) do
            if line <= row then
              shifted[line] = first
            elseif line > old_last then
              shifted[line + new_rows - old_rows] = first
            end
          end
          if new_rows > 0 then
            local old_end = old_cols + (old_rows == 0 and col or 0)
            local first = edited[old_last]
            if new_cols > 0 or old_end > 0 or first then
              shifted[row + new_rows] = first and math.min(new_cols, first) or 0
            end
          end
          edited = shifted
        end
        edited[row] = math.min(edited[row] or col, col)
        current.edited = edited
      end,
      on_changedtree = function(changes)
        local current = attached[buf]
        if not current or current.parser ~= parser
          or (current.reveal == "buffer" and editing() and buf == api.nvim_get_current_buf())
        then
          return
        end
        for row in pairs(current.edited or {}) do
          api.nvim__redraw({ buf = buf, range = { row, row + 1 }, flush = false })
        end
        for _, range in ipairs(changes) do
          api.nvim__redraw({ buf = buf, range = { range[1], range[4] + 1 }, flush = false })
        end
        if current.opts.popup then
          vim.schedule(function()
            if attached[buf] == current then update_popup(buf, current) end
          end)
        end
      end,
    })
    -- Neovim 0.11 keeps the callback for the parser's lifetime.
    if not state.unsubscribe then
      observed[parser] = true
    end
  end

  local delay = options.reveal_delay or 0
  local events = { "ModeChanged", "CursorMovedI", "WinEnter", "WinLeave" }
  if delay > 0 or options.highlight or options.dollars or options.popup then
    events[#events + 1] = "CursorMoved"
  end
  if delay > 0 then
    events[#events + 1] = "FocusLost"
  end
  if options.popup then
    events[#events + 1] = "BufLeave"
    events[#events + 1] = "WinResized"
    events[#events + 1] = "TextChanged"
    events[#events + 1] = "TextChangedI"
  end

  api.nvim_create_autocmd(events, {
    group = group,
    buffer = buf,
    callback = function(event)
      if event.event == "WinLeave" or event.event == "FocusLost" or event.event == "BufLeave" then
        cancel_dwell(state)
        state.dwell_node = nil
        close_popup(state)
        state.insert_row = nil
        redraw(buf)
        return
      end
      if event.event == "CursorMoved" then
        if delay > 0 then schedule_dwell(buf, state) end
        if options.popup then update_popup(buf, state) end
        if options.highlight or options.dollars then redraw(buf) end
        return
      end
      if event.event == "TextChanged" or event.event == "TextChangedI" or event.event == "WinResized" then
        if options.popup then update_popup(buf, state) end
        return
      end
      if event.event == "CursorMovedI" then
        local cur = api.nvim_win_get_cursor(0)
        if options.popup then update_popup(buf, state) end
        if state.reveal == "cursor" or options.highlight or options.dollars then
          state.insert_row = cur[1]
          redraw(buf)
          return
        end
        if state.reveal == "buffer" or state.insert_row == cur[1] then
          return
        end
        state.insert_row = cur[1]
        redraw(buf)
        return
      end
      -- ModeChanged / WinEnter
      cancel_dwell(state)
      state.dwell_node = nil
      state.insert_row = nil
      if options.popup then update_popup(buf, state) end
      redraw(buf)
    end,
  })
  api.nvim_create_autocmd({ "BufUnload", "FileType" }, {
    group = group,
    buffer = buf,
    callback = function(event)
      if event.event == "BufUnload" or vim.bo[buf].filetype ~= "typst" then
        M.detach(buf)
      end
    end,
  })
  redraw(buf)
end

return M
