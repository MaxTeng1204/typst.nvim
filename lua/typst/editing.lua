local M = {}
local api, ts = vim.api, vim.treesitter
local context = require("typst.context")

local opener = {
  ["("] = ")", ["["] = "]", ["{"] = "}",
  ["|"] = "|", ["||"] = "||", ["‖"] = "‖", ["⟨"] = "⟩", ["⌊"] = "⌋", ["⌈"] = "⌉",
  ["angle.l"] = "angle.r", ["floor.l"] = "floor.r", ["ceil.l"] = "ceil.r",
  ["abs.l"] = "abs.r", ["norm.l"] = "norm.r",
}
local closer = {}
for _, text in pairs(opener) do closer[text] = true end
local protected = { code = true, string = true, comment = true, raw_span = true, raw_blck = true,
  raw_block = true, label = true, ref = true, escape = true, ERROR = true }
local basic = { ["("] = true, ["["] = true, ["{"] = true }
local symbols = { ident = true, field = true, symbol = true, align = true, linebreak = true }
local stop_keys = { ["("] = true, ["["] = true, ["{"] = true, [","] = true, [";"] = true }
local fraction_scope = { options = "m" }

local function setup()
  local buf = api.nvim_get_current_buf()
  local config = require("typst.config").get(buf)
  if not (config.editing and config.editing.enabled) or vim.bo[buf].filetype ~= "typst" then return end
  local root = context.root(buf)
  if not root then return end
  local cur = api.nvim_win_get_cursor(0)
  local r, c = cur[1] - 1, cur[2]
  local info = require("typst.snippet_context").check(fraction_scope, buf, r, c, r, c, {
    root = root, options = config.snippets,
  })
  if not info or info.ctx.language then return end
  local seed = info.node
  local node = seed
  while node and node:type() ~= "math" and node:type() ~= "ERROR" do node = node:parent() end
  if not node then return end
  local first = node:child(0)
  local last = node:child(node:child_count() - 1)
  if not first or first:type() ~= "$" then return end
  local sr, sc, er, ec = node:range()
  local base = api.nvim_buf_get_offset(buf, sr) + sc
  local function offset(row, col)
    return api.nvim_buf_get_offset(buf, row) + col - base
  end
  -- shortcut: bound work to one small equation, use ranged tree walks for very long equations.
  if offset(er, ec) > 32768 then return end
  local lines = api.nvim_buf_get_text(buf, sr, sc, er, ec, {})
  local starts, size = {}, 0
  for i, line in ipairs(lines) do
    starts[i] = size
    size = size + #line + 1
  end
  local state = {
    buf = buf, options = config.editing, root = root, snippets = config.snippets, node = node,
    leaf = seed, offset = offset, at = offset(r, c), src = table.concat(lines, "\n"),
    start = offset(first:end_()), finish = offset(node:end_()), row = r, col = c,
    mode = vim.fn.mode(1):sub(1, 1),
  }
  function state.position(pos)
    local i = #starts
    while starts[i] > pos do i = i - 1 end
    return sr + i - 1, pos - starts[i] + (i == 1 and sc or 0)
  end
  if last ~= first and last:type() == "$" then
    state.finish = offset(last:start())
    state.edge = offset(last:end_())
  else
    -- The parser omits trailing spaces from a recoverable open inline equation.
    state.finish = math.max(state.finish, state.at)
  end
  return state
end

local function text(s, from, to)
  return s.src:sub(from + 1, to)
end

local function trivia(s, from, to)
  return not text(s, from, to):find("%S")
end

local function jump(s, pos)
  local row, col = s.position(pos)
  api.nvim_win_set_cursor(0, { row + 1, col })
  return true
end

local function replace(s, from, to, replacement)
  local sr, sc = s.position(from)
  local er, ec = s.position(to)
  api.nvim_buf_set_text(s.buf, sr, sc, er, ec, vim.split(replacement, "\n", { plain = true }))
end

local function insert_at(s, pos, str)
  local row, col = s.position(pos)
  replace(s, pos, pos, str)
  local lines = vim.split(str, "\n", { plain = true })
  api.nvim_win_set_cursor(0, { row + #lines, #lines[#lines] + (#lines == 1 and col or 0) })
  return true
end

local function call_name(node, buf)
  local callee = node:named_child(0)
  if callee and (callee:type() == "ident" or callee:type() == "field") then
    return ts.get_node_text(callee, buf)
  end
end

local function view(s)
  if s.tokens then return end
  local tokens, pairs = {}, {}
  local function visit(node)
    local kind = node:type()
    if kind == "$" or node:missing() then return end
    if protected[kind] or symbols[kind] or node:child_count() == 0 or kind == "(" or kind == ")" then
      local a, b = s.offset(node:start()), s.offset(node:end_())
      if a < b then
        tokens[#tokens + 1] = { a = a, b = b, str = text(s, a, b), node = node, protected = protected[kind] }
      end
      return
    end
    for child in node:iter_children() do visit(child) end
  end
  for child in s.node:iter_children() do visit(child) end
  local function lr_call(node)
    while node and node:type() == "formula" do node = node:parent() end
    return node and node:type() == "call" and call_name(node, s.buf) == "lr" and node or nil
  end
  local stack = {}
  for i, token in ipairs(tokens) do
    local str = token.str
    if not token.protected and (opener[str] or closer[str]) then
      local owner = token.node:parent()
      local symmetric = opener[str] == str
      -- Drop an unmatched one-sided symmetric bar inside lr(...) when closing lr(...).
      if not symmetric and closer[str] and #stack >= 2 then
        local top = stack[#stack]
        if opener[top.str] == top.str and lr_call(top.node:parent()) == owner and opener[stack[#stack - 1].str] == str then
          stack[#stack] = nil
        end
      end
      local top = stack[#stack]
      if top and opener[top.str] == str and (not symmetric or top.node:parent() == owner) then
        stack[#stack] = nil
        local pair = { open = top, close = token, owner = owner }
        top.pair, token.pair = pair, pair
        pairs[#pairs + 1] = pair
      elseif symmetric then
        local before = tokens[i - 1]
        if not before or opener[before.str] or (not before.protected and before.str:match("^[+%=%,;:%-*/&]$")) then
          stack[#stack + 1] = token
        end
      elseif top and closer[str] and top.node:parent() == owner and owner:type() == "group"
          and owner:parent() and owner:parent():parent()
          and owner:parent():parent():type() == "call" and call_name(owner:parent():parent(), s.buf) == "lr" then
        stack[#stack] = nil
        local pair = { open = top, close = token, owner = owner }
        top.pair, token.pair = pair, pair
        pairs[#pairs + 1] = pair
      elseif opener[str] then
        stack[#stack + 1] = token
      else
        s.ambiguous = true
      end
    end
  end
  for _, token in ipairs(stack) do
    if not (opener[token.str] == token.str and lr_call(token.node:parent())) then
      s.ambiguous = true
    end
  end
  s.tokens, s.pairs = tokens, pairs
end

local function selected(mode)
  return mode == "v" or mode == "s" or mode == "V" or mode == "S" or mode == "\22" or mode == "\19"
end

local function selection(s)
  if s.mode ~= "v" and s.mode ~= "s" then return end
  local anchor = vim.fn.getpos("v")
  local a, b = s.offset(anchor[2] - 1, anchor[3] - 1), s.at
  if a > b then
    if vim.o.selection == "exclusive" then b = b + #vim.fn.strcharpart(s.src:sub(b + 1), 0, 1) end
    a, b = b, a
    if vim.o.selection == "exclusive" then return a, b end
  end
  if vim.o.selection ~= "exclusive" then b = b + #vim.fn.strcharpart(s.src:sub(b + 1), 0, 1) end
  return a, b
end

local function enabled_pair(s, pair)
  return vim.tbl_contains(s.options.closers, pair.close.str)
end

local function tabout(s, direction, structure)
  view(s)
  if s.ambiguous then return false end
  local enclosing, nearest
  for _, pair in ipairs(s.pairs) do
    local a, b = pair.open, pair.close
    if enabled_pair(s, pair) and (not structure or (a.a >= structure.a and b.b <= structure.b)) then
      if a.b <= s.at and s.at <= b.a and (not enclosing or a.a > enclosing.open.a) then
        enclosing = pair
      end
      local pos = direction == 1 and b.b or a.a
      if (direction == 1 and b.a >= s.at and (not nearest or pos < nearest))
          or (direction == -1 and a.b <= s.at and (not nearest or pos > nearest)) then
        nearest = pos
      end
    end
  end
  if enclosing then
    return jump(s, direction == 1 and enclosing.close.b or enclosing.open.a)
  end
  if structure then return false end
  if nearest then return jump(s, nearest) end
  if direction == 1 and s.edge and (not s.options.exit_at_edge or trivia(s, s.at, s.finish)) then
    return jump(s, s.edge)
  elseif direction == -1 and s.at > (s.options.exit_at_edge and 0 or s.start) then
    if not s.options.exit_at_edge then return jump(s, s.start) end
    if trivia(s, s.start, s.at) then return jump(s, 0) end
  end
  return false
end

local function structure_at(s)
  local node = s.leaf
  while node and node ~= s.node do
    if node:type() == "tagged" then return end
    if node:type() == "call" then
      local name = call_name(node, s.buf)
      if vim.tbl_contains(s.options.matrix_names, name) then
        local first, last = node:child(1), node:child(node:child_count() - 1)
        if first and first:type() == "(" and last:type() == ")" then
          local a, b = s.offset(first:end_()), s.offset(last:start())
          if a <= s.at and s.at <= b then
            return { node = node, a = a, b = b, edge = s.offset(last:end_()),
              cell = ",", row = (name == "vec" or name == "cases") and "," or ";" }
          end
        end
      end
    end
    node = node:parent()
  end
  local formula = s.node:named_child(0)
  if formula and formula:type() == "formula" and s.edge then
    for child in formula:iter_children() do
      if child:type() == "align" or child:type() == "linebreak" then
        return { node = formula, a = s.start, b = s.finish, edge = s.edge, cell = "&", row = "\\", align = true }
      end
    end
  end
end

local function next_separator(s, structure, separator)
  for token in structure.node:iter_children() do
    local a = s.offset(token:start())
    if a >= s.at and a < structure.b and text(s, a, s.offset(token:end_())) == separator then
      return a, s.offset(token:end_())
    end
  end
end

local function structure_action(s, action, structure)
  if action == "inner" then return tabout(s, 1, structure) end
  view(s)
  if s.ambiguous then return false end
  local split = action == "cell" and structure.cell or structure.row
  local a, b = next_separator(s, structure, split)
  local _, following = s.src:find("^%s*", b and b + 1 or 1)
  local multiline = text(s, structure.a, structure.b):find("\n", 1, true)
  if action == "exit" then
    return jump(s, multiline and b and following < structure.b and following or structure.edge)
  end
  if action == "cell" and structure.align then
    local has_align = false
    for child in structure.node:iter_children() do
      if child:type() == "align" then has_align = true; break end
    end
    if not has_align then return false end
  end
  if action ~= "open_row" and a and trivia(s, s.at, a) then
    return jump(s, math.min(following, structure.b))
  end
  local insertion = s.at
  if action == "open_row" then
    insertion = a or structure.b
    while insertion > s.at and text(s, insertion - 1, insertion):match("%s") do insertion = insertion - 1 end
  else
    for _, token in ipairs(s.tokens) do
      if token.a < s.at and s.at < token.b then return false end
    end
  end
  local lead = structure.align and " " or ""
  local tail = " "
  if action == "open_row" or (action == "row" and multiline) then
    local line = api.nvim_buf_get_lines(s.buf, s.row, s.row + 1, false)[1]
    local indent = line:match("^%s*")
    local prefix = structure.align and line:match("^%s*(&+%s*[%+%=<>%-]?%s*)") or ""
    tail = "\n" .. indent .. prefix
  end
  insert_at(s, insertion, lead .. split .. tail)
  if action == "open_row" then
    local row = api.nvim_win_get_cursor(0)[1]
    local actual = api.nvim_get_current_line()
    vim.cmd(api.nvim_win_get_cursor(0)[2] >= #actual - 1 and "startinsert!" or "startinsert")
    return row > 0
  end
  return true
end

local function numerator_start(s)
  view(s)
  if s.ambiguous then return end
  local tokens, i = s.tokens, #s.tokens
  while i > 0 and tokens[i].b > s.at do
    if tokens[i].a < s.at then return end
    i = i - 1
  end
  local last = tokens[i]
  if not last or not trivia(s, last.b, s.at) or text(s, last.b, s.at):find("\n", 1, true) then return end
  local breaks = s.options.fraction_breaks
  local function stopped(token)
    return token.protected or token.str == "/" or token.str == "\\" or
      (#token.str == 1 and breaks:find(token.str, 1, true))
  end
  local a, allow_operand = last.b, true
  while i > 0 do
    local token = tokens[i]
    if text(s, token.b, a):find("\n", 1, true) then break end
    if stopped(token) then
      if (token.str == "-" or token.str == "+") and a < last.b and a == token.b
          and (i == 1 or stopped(tokens[i - 1]) or stop_keys[tokens[i - 1].str]) then
        a = token.a
      end
      break
    end
    local glue = vim.tbl_contains(s.options.fraction_spaces, token.str)
    if not (allow_operand or glue or token.b == a) then break end
    if token.pair and token == token.pair.close then
      local pair = token.pair
      local start = pair.open.a
      if pair.owner:type() == "call" or pair.owner:type() == "apply" then
        start = s.offset(pair.owner:start())
      end
      if text(s, start, token.b):find("\n", 1, true) then break end
      a = start
      while i > 0 and tokens[i].a >= start do i = i - 1 end
      allow_operand = false
    elseif opener[token.str] or closer[token.str] or stop_keys[token.str] then
      break
    else
      a = token.a
      i = i - 1
      allow_operand = glue
    end
  end
  return a < last.b and a or nil, last.b
end

local function fraction(s)
  if vim.snippet.active() then return false end
  local a, b
  local visual = selected(s.mode)
  if visual then a, b = selection(s) else a, b = numerator_start(s) end
  if not a or a < s.start or b > s.finish or a >= b then return false end
  local num = vim.trim(text(s, a, b))
  if num == "" or num:find("\n", 1, true) then return false end
  local ar, ac = s.position(a)
  local br, bc = s.position(b)
  if not require("typst.snippet_context").check(fraction_scope, s.buf, ar, ac, br, bc, {
    root = s.root, options = s.snippets,
  }) then return false end
  view(s)
  for _, token in ipairs(s.tokens) do
    if token.a < b and token.b > a and (token.protected or
        vim.tbl_contains(s.options.fraction_excluded, token.str)) then return false end
  end
  local formatter = s.options.fraction_symbol
  if formatter ~= "/" and not formatter:match("^[%a][%w_%.%-]*$") then return false end
  local numerator = num:gsub("[\\$}]", "\\%0")
  local snippet = formatter == "/" and "(" .. numerator .. ")/($1)$0"
    or formatter .. "(" .. numerator .. ", $1)$0"
  if visual then
    vim.cmd("normal! \027")
  else
    replace(s, s.at, s.at, "/")
    b = s.at + 1
  end
  vim.cmd("let &l:undolevels = &l:undolevels")
  replace(s, a, b, "")
  jump(s, a)
  vim.cmd("silent! undojoin")
  vim.snippet.expand(snippet)
  return true
end

function M.run(action, char)
  local s = setup()
  if not s or (selected(s.mode) and action ~= "fraction") then return false end
  local opts = s.options
  if action == "delete" then
    if not opts.auto_delete or not vim.bo[s.buf].modifiable or not s.edge or s.node:named_child_count() ~= 0
        or not trivia(s, s.start, s.finish) or text(s, s.start, s.finish):find("\n", 1, true) then return false end
    replace(s, 0, s.edge, "")
    return jump(s, 0)
  elseif action == "fraction" then
    return opts.fraction and vim.bo[s.buf].modifiable and fraction(s) or false
  elseif action == "forward" or action == "backward" then
    return opts.tabout and tabout(s, action == "forward" and 1 or -1) or false
  elseif action == "close" then
    if not opts.tabout or not vim.tbl_contains(opts.closers, char) then return false end
    view(s)
    if s.ambiguous then return false end
    for _, pair in ipairs(s.pairs) do
      if pair.close.a == s.at and pair.close.str == char then return jump(s, pair.close.b) end
    end
    return false
  elseif action == "inner" or action == "cell" or action == "row" or action == "exit" or action == "open_row" then
    if not opts.matrix or (action ~= "inner" and action ~= "exit" and not vim.bo[s.buf].modifiable) then return false end
    local structure = structure_at(s)
    return structure and structure_action(s, action, structure) or false
  end
  return false
end

local function inner(s)
  if not s or not s.edge then return end
  local a = s.src:find("%S", s.start + 1)
  if not a or a - 1 >= s.finish then return end
  local b = s.src:sub(1, s.finish):find("%s*$") - 1
  return a - 1, b
end

function M.select()
  local s = setup()
  local a, b = inner(s)
  if not a then return false end
  if selected(s.mode) then vim.cmd("normal! \027") end
  jump(s, a)
  vim.cmd("normal! v")
  if vim.o.selection ~= "exclusive" then
    b = b - 1 + vim.str_utf_start(s.src, b)
  end
  return jump(s, b)
end

function M.box()
  local s = setup()
  local a, b = inner(s)
  if not a or not vim.bo[s.buf].modifiable then return false end
  local display = a > s.start and b < s.finish
  local space = display and " " or ""
  local prefix = "#box(stroke: .5pt, inset: 3pt)[$" .. space
  local suffix = space .. "$]"
  local target = math.max(a, math.min(s.at, b))
  local tr, tc = s.position(target)
  local ar = s.position(a)
  local sa, sb = selection(s)
  if selected(s.mode) then vim.cmd("normal! \027") end
  replace(s, a, b, prefix .. text(s, a, b) .. suffix)
  if sa and sa >= a and sb <= b then
    jump(s, sa)
    local at = api.nvim_win_get_cursor(0)
    if at[1] == ar + 1 then api.nvim_win_set_cursor(0, { at[1], at[2] + #prefix }) end
    vim.cmd("normal! v")
    local last = vim.o.selection == "exclusive" and sb or (sb - 1 + vim.str_utf_start(s.src, sb))
    local row, col = s.position(last)
    api.nvim_win_set_cursor(0, { row + 1, col + (row == ar and #prefix or 0) })
  else
    api.nvim_win_set_cursor(0, { tr + 1, tc + (tr == ar and #prefix or 0) })
  end
  return true
end

local function tall_at(s)
  local triggers = s.options.enlarge_triggers
  for _, token in ipairs(s.tokens) do
    if token.a <= s.at and s.at <= token.b and not token.protected then
      local node = token.node
      while node and node ~= s.node do
        local kind = node:type()
        local name
        if kind == "call" or kind == "attach" then name = call_name(node, s.buf)
        elseif kind == "fraction" then name = "frac"
        elseif kind == "ident" or kind == "field" then name = ts.get_node_text(node, s.buf) end
        if name and vim.tbl_contains(triggers, name) then
          return s.offset(node:start()), s.offset(node:end_())
        end
        node = node:parent()
      end
    end
  end
end

function M.enlarge()
  local s = setup()
  if not s or not s.options.enlarge or not vim.bo[s.buf].modifiable then return false end
  view(s)
  if s.ambiguous then return false end
  local a, b = tall_at(s)
  if not a then return false end
  local target
  for _, pair in ipairs(s.pairs) do
    if pair.open.b <= a and b <= pair.close.a and (not target or pair.open.a > target.open.a) then
      target = pair
    end
  end
  if not target or basic[target.open.str] then return false end
  local node = target.owner
  while node and node ~= s.node do
    if node:type() == "call" and call_name(node, s.buf) == "lr" then return false end
    node = node:parent()
  end
  local space = s.options.enlarge_space and " " or ""
  local r, c = s.position(s.at)
  local start = s.position(target.open.a)
  replace(s, target.close.b, target.close.b, space .. ")")
  vim.cmd("silent! undojoin")
  replace(s, target.open.a, target.open.a, "lr(" .. space)
  api.nvim_win_set_cursor(0, { r + 1, c + (r == start and 3 + #space or 0) })
  return true
end

return M
