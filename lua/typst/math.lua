local M = {}
local api = vim.api
local context = require("typst.context")
local namespace = api.nvim_create_namespace("typst.nvim.math")
local attached = {}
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

local function display(node, buf)
  local row, start_col, end_row, end_col = node:range()
  local formula = node:named_child(0)
  if row ~= end_row or node:has_error() or not formula or formula:type() ~= "formula" then
    return
  end
  local source = vim.treesitter.get_node_text(node, buf)
  if source:find("\t", 1, true) then
    return
  end

  local result = {}
  local edge = select(2, formula:start()) - start_col
  for child in formula:iter_children() do
    local _, from, _, to = child:range()
    from, to = from - start_col, to - start_col
    local token = source:sub(from + 1, to)
    local kind = child:type()
    local glyph
    if kind == "ident" or kind == "shorthand" then
      glyph = symbols[token]
    elseif (kind == "letter" or kind == "number") and token:match("^[%w.]+$") then
      glyph = token
    elseif kind == "symbol" and token:match("^[+=<>,:|%-]$") then
      glyph = token == "-" and "−" or token
    end
    if not glyph then
      return
    end
    result[#result + 1] = source:sub(edge + 1, from) .. glyph
    edge = to
  end
  local text = table.concat(result)
  if text ~= "" then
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
    api.nvim__redraw({ buf = buf, valid = false })
  end
end

local function on_win(_, win, buf, top, bottom)
  local state = attached[buf]
  if not state or not state.root or state.tick ~= api.nvim_buf_get_changedtick(buf) then
    return false
  end
  local reveal_row
  if editing() and buf == api.nvim_get_current_buf() then
    if state.reveal == "buffer" then
      return false
    end
    if win == api.nvim_get_current_win() then
      reveal_row = api.nvim_win_get_cursor(win)[1] - 1
    end
  end
  for _, node in query:iter_captures(state.root, buf, top, bottom) do
    local row = node:start()
    if row ~= reveal_row then
      local text, line, col, end_col = display(node, buf)
      if text then
        api.nvim_buf_set_extmark(buf, namespace, line, col, {
          end_col = end_col,
          ephemeral = true,
          virt_text = { { text, "Normal" } },
          virt_text_pos = "overlay",
          virt_text_hide = true,
        })
      end
    end
  end
  return false
end

local function refresh(buf, state)
  state.tick = api.nvim_buf_get_changedtick(buf)
  state.root = context.root(buf)
  redraw(buf)
end

function M.detach(buf)
  buf = buf and buf ~= 0 and buf or api.nvim_get_current_buf()
  local state = attached[buf]
  if state then
    attached[buf] = nil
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
  if not options.enabled or options.reveal == "source" then
    return
  end
  local root = context.root(buf)
  if not root then
    return
  end
  if not query then
    local ok, parsed = pcall(vim.treesitter.query.parse, "typst", "(math) @math")
    if not ok then
      return
    end
    query = parsed
  end
  if next(attached) == nil then
    api.nvim_set_decoration_provider(namespace, { on_win = on_win })
  end

  local group = api.nvim_create_augroup("TypstInlineMath" .. buf, {})
  local state = { group = group, reveal = options.reveal, root = root, tick = api.nvim_buf_get_changedtick(buf) }
  attached[buf] = state
  api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "TextChangedP" }, {
    group = group,
    buffer = buf,
    callback = function()
      if state.pending or (state.reveal == "buffer" and editing()) then
        return
      end
      state.pending = true
      vim.defer_fn(function()
        state.pending = false
        if attached[buf] == state and api.nvim_buf_is_loaded(buf)
          and state.tick ~= api.nvim_buf_get_changedtick(buf)
        then
          refresh(buf, state)
        end
      end, 75)
    end,
  })
  api.nvim_create_autocmd({ "ModeChanged", "CursorMovedI", "WinEnter", "WinLeave" }, {
    group = group,
    buffer = buf,
    callback = function(event)
      if event.event == "CursorMovedI" then
        local row = api.nvim_win_get_cursor(0)[1]
        if state.reveal == "buffer" or state.insert_row == row then
          return
        end
        state.insert_row = row
      else
        state.insert_row = nil
      end
      if event.event == "ModeChanged" and not editing() and state.tick ~= api.nvim_buf_get_changedtick(buf) then
        refresh(buf, state)
      else
        redraw(buf)
      end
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
