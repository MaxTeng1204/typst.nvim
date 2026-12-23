local M = {}
local api = vim.api
local context = require("typst.context")
local rules = require("typst.snippet_rules")
local scopes = require("typst.snippet_context")
local grammar = require("vim.lsp._snippet_grammar")

M.text_node, M.tabstop_node, M.capture_node = rules.text_node, rules.tabstop_node, rules.capture_node
M.variables = vim.deepcopy(rules.variables)

local definitions = {
  { pack = "document", trigger = "heading", body = "= ${1:Heading}$0" },
  { pack = "figures", trigger = "figure", body = [[#figure(image("${1:path}"), caption: [${2:Caption}])$0]] },
  { pack = "tables", trigger = "table", body = [[#table(columns: 2, [${1:A}], [${2:B}], [${3:C}], [${4:D}])$0]] },
  { pack = "references", trigger = "reference", body = "@${1:key}$0" },
  { pack = "references", trigger = "label", body = "<${1:key}>$0" },
  { pack = "theorems", trigger = "theorem", body = "#block[*Theorem.* ${1:Statement}]$0" },
  { pack = "proofs", trigger = "proof", body = "#block[_Proof._ ${1:Argument} #sym.square.filled]$0" },
  { pack = "definitions", trigger = "definition", body = "#block[*Definition.* ${1:Term}: ${2:Meaning}]$0" },
}
local attached = {}

local function math_snippet(pack, trigger, body, automatic, postfix)
  definitions[#definitions + 1] = {
    pack = pack,
    trigger = trigger,
    body = [[\$ ]] .. body .. [[ \$$0]],
    math_body = body .. "$0",
    auto = automatic,
    postfix = postfix,
  }
end

math_snippet("math", "equation", "${1:x} = ${2:y}")
math_snippet("math", "fraction", "${1:a} / ${2:b}")
math_snippet("math", ";r", "sqrt(${1:x})", true)
math_snippet("math", "hat", "hat({{operand}})", true, true)
math_snippet("math", "sr", "{{operand}}^2", true, true)
math_snippet("math", "sp", "{{operand}}^(${1:n})", true, true)
math_snippet("math", "sb", "{{operand}}_(${1:i})", true, true)
math_snippet("greek", "greek", "${1:alpha}")
for _, letter in ipairs({
  { ";a", "alpha" },
  { ";b", "beta" },
  { ";g", "gamma" },
  { ";d", "delta" },
  { ";e", "epsilon" },
  { ";l", "lambda" },
  { ";m", "mu" },
  { ";p", "pi" },
  { ";s", "sigma" },
  { ";t", "theta" },
  { ";w", "omega" },
}) do
  math_snippet("greek", letter[1], letter[2], true)
end
math_snippet("symbols", ";oo", "infinity", true)
math_snippet("symbols", ";->", "arrow.r", true)
math_snippet("symbols", ";+-", "plus.minus", true)
math_snippet("algebra", "abs", "abs(${1:x})")
math_snippet("algebra", "polynomial", "${1:a} x^2 + ${2:b} x + ${3:c}")
math_snippet("calculus", "integral", "integral_${1:a}^${2:b} ${3:f(x)} dif x")
math_snippet("calculus", ";i", "integral_${1:a}^${2:b} ${3:f(x)} dif x", true)
math_snippet("calculus", ";j", "sum_${1:i=0}^${2:n} ${3:a_i}", true)
math_snippet("calculus", "limit", "lim_(${1:x} -> ${2:a}) ${3:f(x)}")
math_snippet("linear-algebra", "matrix", "mat(${1:a}, ${2:b}; ${3:c}, ${4:d})")
math_snippet("linear-algebra", "vector", "vec(${1:x}, ${2:y})")
math_snippet("logic", "forall", "forall ${1:x}, ${2:P(x)}")
math_snippet("sets", "set", "lr({ ${1:x} | ${2:P(x)} })")
math_snippet("probability", "conditional", "P(${1:A} | ${2:B})")
math_snippet("statistics", "expectation", "E[${1:X}]")
math_snippet("physics", "units", "${1:v} thin \"${2:m/s}\"")

local function operand_start(line, finish)
  if line:sub(finish, finish):match("[%)%]]") then
    local stack = {}
    local close = { [")"] = "(", ["]"] = "[" }
    for index = finish, 1, -1 do
      local char = line:sub(index, index)
      if close[char] then
        stack[#stack + 1] = close[char]
      elseif char == "(" or char == "[" then
        if stack[#stack] ~= char then
          return nil
        end
        stack[#stack] = nil
        if #stack == 0 then
          if not line:sub(index - 1, index - 1):match("[%w_.\128-\255]") then
            return index
          end
          return nil
        end
      elseif char:match('[#"@$`\\]') then
        return nil
      end
    end
    return nil
  end
  local prefix = line:sub(1, finish)
  local atom = prefix:match("(%d+%.%d+)$") or prefix:match("([%w_]+)$")
  if atom and (atom:match("^%a$") or atom:match("^%d+%.?%d*$")) then
    return finish - #atom + 1
  end
end

local registered = {}
local owned = setmetatable({}, { __mode = "k" })
local MAX_BYTES = 4096
local scope_fields = { "options", "language", "includedMacros", "excludedMacros", "excludedEnvironments", "includedPaths", "context" }
local suite_fields = {
  trigger = true, replacement = true, pack = true, options = true, enabled = true, priority = true,
  description = true, flags = true, triggerKey = true, triggerAfter = true, language = true,
  excludedMacros = true, includedMacros = true, excludedEnvironments = true, includedPaths = true, context = true,
}
local legacy_fields = {
  trigger = true, body = true, pack = true, enabled = true, auto = true, postfix = true, math_body = true,
}
local syntax_key = '[@/#"`$%(%[%{]'

local function options(buf)
  return require("typst.config").get(buf).snippets
end

local function report(message, severity)
  vim.notify("Typst snippets: " .. tostring(message), severity or vim.log.levels.ERROR)
end

local function trace(opts, message, verbose)
  if opts.debug == "verbose" or (opts.debug == "info" and not verbose) then
    report(message, vim.log.levels.INFO)
  end
end

local function legacy(def)
  return def.body ~= nil or (def.replacement == nil and not def.options and not def.triggerKey and def.pack)
end

local function prepare(def, variables)
  vim.validate("definition", def, "table")
  if not legacy(def) then
    for key in pairs(def) do
      assert(suite_fields[key], "unknown Suite rule field: " .. tostring(key))
    end
    if def.enabled == false and def.replacement == nil then
      def = vim.tbl_extend("force", def, { replacement = "" })
    end
    return rules.prepare(def, variables)
  end
  for key in pairs(def) do
    assert(legacy_fields[key], "unknown legacy snippet field: " .. tostring(key))
  end
  for _, field in ipairs({ "trigger", "pack" }) do
    vim.validate(field, def[field], function(value)
      return type(value) == "string" and value ~= "" and not value:find("%s")
    end, "non-blank string without whitespace")
  end
  for _, field in ipairs({ "auto", "postfix", "enabled" }) do
    vim.validate(field, def[field], "boolean", true)
  end
  if def.body ~= nil or def.enabled ~= false then
    assert(type(def.body) == "string" and def.body:find("%S"), "body must be a non-blank string")
  end
  assert(def.enabled == false or not def.postfix or def.body:find("{{operand}}", 1, true), "postfix body needs {{operand}}")
  local rule = vim.deepcopy(def)
  rule.legacy = true
  return rule
end

M._prepare = prepare

local function same(a, b)
  if a.pack ~= b.pack or a.trigger ~= b.trigger or a.triggerKey ~= b.triggerKey then
    return false
  end
  if a.legacy or b.legacy then
    return a.legacy == b.legacy
  end
  if a.auto ~= b.auto and a.enabled ~= false and b.enabled ~= false then
    return false
  end
  for _, field in ipairs(scope_fields) do
    local left, right = a[field], b[field]
    if field == "options" then
      left, right = left:gsub("[AUw]", ""), right:gsub("[AUw]", "")
    end
    if not vim.deep_equal(left, right) then
      return false
    end
  end
  return true
end

local function keycode(key, driver)
  if not key or key == "" then return end
  local normalized = driver.normalize(key)
  return normalized and vim.keycode(normalized)
end

local function compile(buf, opts, extra)
  local files, file_vars = {}, {}
  if #(opts.files or {}) + #(opts.variable_files or {}) > 0 then
    files, file_vars = require("typst.snippet_files").load(opts)
  end
  local variables = vim.tbl_extend("force", M.variables, file_vars or {}, opts.variables or {})
  local driver = require("typst.snippet_keys")
  local all = {}
  local function add(source, builtin)
    for _, def in ipairs(source) do
      local item = prepare(def, variables)
      item.builtin = builtin
      local position = #all + 1
      for i = #all, 1, -1 do
        if same(all[i], item) then
          table.remove(all, i)
          position = i
        end
      end
      table.insert(all, position, item)
    end
  end
  add(definitions, true)
  if vim.tbl_contains(opts.packs, "suite") then add(require("typst.suite"), true) end
  add(files or {})
  add(opts.definitions or {})
  add(extra or registered)
  local state = {
    options = opts, driver = driver, list = {}, auto = {}, regex = {}, prefixes = {}, manual = {}, keys = {}, visual = {},
    syntax_manual = {}, manual_regex = {},
  }
  for _, rule in ipairs(all) do
    if rule.enabled ~= false and (rule.pack == "custom" or vim.tbl_contains(opts.packs, rule.pack))
      and scopes.prepare(buf, rule)
    then
      rule.order = #state.list + 1
      state.list[rule.order] = rule
      local function index(group, key)
        assert(key, "invalid snippet key: " .. tostring(rule.triggerKey or rule.trigger))
        group[key] = group[key] or {}
        table.insert(group[key], rule)
      end
      if rule.visual then
        index(state.visual, keycode(rule.triggerKey or rule.trigger, driver))
      else
        if rule.triggerKey then index(state.keys, keycode(rule.triggerKey, driver)) end
        if not rule.auto and rule.trigger ~= "" then
          if rule.regex then
            table.insert(state.manual_regex, rule)
          elseif rule.trigger:sub(-1):match(syntax_key) then
            index(state.syntax_manual, rule.trigger:sub(-1))
          end
        end
        if rule.auto and rule.trigger ~= "" then
          if rule.regex then
            table.insert(state.regex, rule)
          else
            index(state.auto, rule.trigger:sub(-1))
          end
        elseif not rule.triggerKey then
          table.insert(state.manual, rule)
        end
        if not rule.regex and (not rule.auto or opts.auto) then
          local indexed = {}
          for char in rule.trigger:sub(1, -2):gmatch(syntax_key) do
            if not indexed[char] then index(state.prefixes, char) end
            indexed[char] = true
          end
        end
      end
    end
  end
  return state
end

local function update_keys(buf, state)
  state.driver.attach(buf, state.list, state.options)
end

function M.refresh_keys(buf)
  buf = buf and buf ~= 0 and buf or api.nvim_get_current_buf()
  local state = attached[buf]
  if state then update_keys(buf, state.data) end
end

function M.register(def)
  local rule = prepare(def, M.variables)
  local extra = vim.list_slice(registered)
  for i = #extra, 1, -1 do
    if same(prepare(extra[i], M.variables), rule) then table.remove(extra, i) end
  end
  extra[#extra + 1] = vim.deepcopy(def)
  local staged = {}
  for buf, state in pairs(attached) do
    staged[buf] = compile(buf, state.data.options, extra)
  end
  registered = extra
  for buf, data in pairs(staged) do
    attached[buf].data, attached[buf].probes, attached[buf].prekey = data, nil, nil
    update_keys(buf, data)
  end
end

local function get_data(buf)
  local opts = options(buf)
  if not opts.enabled or not vim.bo[buf].modifiable or vim.bo[buf].filetype ~= "typst" then return end
  if attached[buf] then return attached[buf].data end
  local ok, data = pcall(compile, buf, opts)
  if ok then return data end
  report(data)
end

local function get_engine(opts)
  if opts.engine == "luasnip" then
    local ok, ls = pcall(require, "luasnip")
    if not ok then return end
    return ls.lsp_expand, ls.get_active_snip, ls.jump, ls.locally_jumpable or ls.jumpable, true
  end
  local native = vim.snippet
  return native.expand, function() return native._session end, native.jump,
    function(dir) return native.active({ direction = dir }) end, native._sessions ~= nil
end

local function active_luasnip()
  local ls = package.loaded.luasnip
  return ls and ls.get_active_snip and ls.in_snippet and ls.in_snippet() and ls.get_active_snip() or nil
end

function M.external_active()
  local buf = api.nvim_get_current_buf()
  local native = vim.snippet.active() and vim.snippet._session
  local ls = active_luasnip()
  return (native and owned[native] ~= buf or ls and owned[ls] ~= buf) or false
end

function M.jump(direction)
  local buf = api.nvim_get_current_buf()
  local data = get_data(buf)
  if not data or vim.fn.pumvisible() ~= 0 or M.external_active() then return false end
  local expand, active, jump, jumpable = get_engine(data.options)
  local session = active and active()
  if not expand or not session or owned[session] ~= buf or not jumpable or not jumpable(direction) then return false end
  jump(direction)
  return true
end

-- Neovim 0.11 has one native snippet session. Render nested defaults in place there.
local function parse_body(body)
  local types = grammar.NodeType
  local nodes = grammar.parse(body).data.children
  local defaults, stops, dynamic = {}, false, false
  for _, node in ipairs(nodes) do
    local kind, data = node.type, node.data
    if kind == types.Placeholder or kind == types.Choice then
      local text = kind == types.Choice and data.values[1] or tostring(data.value)
      assert(defaults[data.tabstop] == nil or defaults[data.tabstop] == text, "conflicting snippet placeholder defaults")
      defaults[data.tabstop] = text
    elseif kind == types.Variable then
      dynamic = true
    end
    if data.tabstop and data.tabstop ~= 0 then stops = true end
  end
  local text = {}
  for _, node in ipairs(nodes) do
    text[#text + 1] = node.data.tabstop and (defaults[node.data.tabstop] or "") or tostring(node)
  end
  return table.concat(text), stops, dynamic
end

local function legacy_body(rule, in_math, operand)
  local body = in_math and rule.math_body or rule.body
  if not rule.postfix then return body end
  local text = operand and operand:gsub("[\\$}]", "\\%0") or "${1:x}"
  return (body:gsub("{{operand}}", function() return text end))
end

local function split_undo()
  vim.cmd("let &l:undolevels = &l:undolevels")
end

local function set_cursor(row, col)
  local win = api.nvim_get_current_win()
  if col == #api.nvim_get_current_line() and vim.fn.mode() == "n" then
    local ve = api.nvim_get_option_value("virtualedit", { win = win, scope = "local" })
    vim.wo[win].virtualedit = "onemore"
    api.nvim_win_set_cursor(win, { row + 1, col })
    return function() vim.wo[win].virtualedit = ve end
  end
  api.nvim_win_set_cursor(win, { row + 1, col })
end

local function apply(buf, data, range, body, join, info)
  local ok, text, stops, dynamic = pcall(parse_body, body)
  if not ok then report(text); return false end
  local expand, active, _, _, nested = get_engine(data.options)
  if not expand or M.external_active() then return false end
  local session = active and active()
  if (data.options.engine == "luasnip" and vim.snippet.active())
    or (data.options.engine ~= "luasnip" and active_luasnip())
  then
    return false
  end
  if session and owned[session] ~= buf then
    trace(data.options, "external snippet session has precedence", true)
    return false
  end
  local in_place = session and (not (stops or dynamic) or not nested)
  if in_place and dynamic then return false end
  local sr, sc, er, ec = range.srow, range.scol, range.erow, range.ecol
  if not join then split_undo() else vim.cmd("silent! undojoin") end
  if in_place then
    local lines = vim.split(text, "\n", { plain = true })
    api.nvim_buf_set_text(buf, sr, sc, er, ec, lines)
    local restore = set_cursor(sr + #lines - 1, #lines[#lines] + (#lines == 1 and sc or 0))
    if restore then restore() end
  else
    local original = api.nvim_buf_get_text(buf, sr, sc, er, ec, {})
    if sr ~= er or sc ~= ec then
      api.nvim_buf_set_text(buf, sr, sc, er, ec, {})
      vim.cmd("silent! undojoin")
    end
    local restore = set_cursor(sr, sc)
    local before = api.nvim_buf_get_changedtick(buf)
    local success, err = pcall(expand, body)
    if restore then restore() end
    if not success then
      if api.nvim_buf_get_changedtick(buf) == before and (sr ~= er or sc ~= ec) then
        api.nvim_buf_set_text(buf, sr, sc, sr, sc, original)
        api.nvim_win_set_cursor(0, { er + 1, ec })
      end
      report(err)
      return false
    end
    local child = active and active()
    if child then owned[child] = buf end
  end
  if info and info.ctx and vim.tbl_contains({ "m", "M", "n" }, info.ctx.mode) then
    local config = require("typst.config").get(buf).editing
    if config and config.enabled and config.enlarge then
      vim.cmd("silent! undojoin")
      local enlarged, err = pcall(require("typst.editing").enlarge)
      if not enlarged then trace(data.options, tostring(err), true) end
    end
  end
  split_undo()
  return true, not (stops or dynamic) or in_place
end

local function match_legacy(rule, prefix, suffix)
  if prefix:sub(-#rule.trigger) ~= rule.trigger or suffix:match("^[%w_\128-\255]") then return end
  local finish = #prefix - #rule.trigger
  local start = rule.postfix and operand_start(prefix, finish) or (not rule.postfix and finish + 1)
  if not start or prefix:sub(1, start - 1):match("[%w_.\\\128-\255]$") then return end
  return { [0] = prefix:sub(start), operand = rule.postfix and prefix:sub(start, finish) or nil }
end

-- These words also match a single variable followed by a postfix trigger.
local literal_words = {
  what = true, that = true, chat = true, fund = true, ord = true, ard = true,
  asp = true, esp = true, isp = true, osp = true,
}

local function candidates(data, list, prefix, suffix, offset, keyed, point)
  local out = {}
  for _, rule in ipairs(list) do
    local match
    if point or (keyed and (rule.auto or rule.trigger == "")) then
      match = { [0] = rule.trigger }
    elseif rule.legacy then
      match = match_legacy(rule, prefix, suffix)
    else
      match = rules.match(rule, prefix, suffix, data.options.word_delimiters)
    end
    if match and rule.builtin and rule.auto and literal_words[match[0]:lower()] then match = nil end
    if match and (point or offset == 0 or #prefix > #match[0] or (keyed and (rule.auto or rule.trigger == ""))) then
      local count = (point or (keyed and (rule.auto or rule.trigger == ""))) and 0 or #match[0]
      out[#out + 1] = { rule = rule, match = match, col = offset + #prefix - count,
        finish = offset + #prefix + #(match.after or ""), length = count }
    end
  end
  table.sort(out, function(a, b)
    if keyed and (a.rule.auto == true) ~= (b.rule.auto == true) then return a.rule.auto == true end
    local ap, bp = a.rule.priority or 0, b.rule.priority or 0
    if ap ~= bp then return ap > bp end
    if a.length ~= b.length then return a.length > b.length end
    return a.rule.order < b.rule.order
  end)
  return out
end

local function scope(rule, buf, row, col, erow, finish, cache, manual, selection)
  local scoped = rule.legacy and { options = "m" } or rule
  cache.selection = selection
  local info = scopes.check(scoped, buf, row, col, erow, finish, cache, manual)
  if info then return info end
  if rule.legacy and manual then
    return scopes.check({}, buf, row, col, erow, finish, cache, true)
  end
end

local function render(item, info, opts, right)
  local rule = item.rule
  if rule.legacy then return legacy_body(rule, info.ctx and (info.ctx.mode == "M" or info.ctx.mode == "n"), item.match.operand) end
  local ok, body = pcall(rules.render, rule, item.match, info)
  if not ok then report(body); return end
  if body and opts.trim ~= false and info.ctx and info.ctx.mode == "n" and right:match("^%s*%$") then
    local edge = #body
    while edge > 0 do
      local head = body:sub(1, edge)
      local start = head:match("()%$%d+$") or head:match("()%${%d+}$")
      if not start or #head:sub(1, start - 1):match("\\*$") % 2 ~= 0 then break end
      edge = start - 1
    end
    local head = body:sub(1, edge)
    if head:match("[ \t]+$") then
      body = head:gsub("[ \t]+$", "") .. body:sub(edge + 1)
    end
  end
  return body
end

local function perform(buf, data, list, row, line, manual, selection, joined, seen)
  local cache = { options = data.options }
  local tick = api.nvim_buf_get_changedtick(buf)
  local win = api.nvim_get_current_win()
  for _, item in ipairs(list) do
    local erow, finish = selection and selection.erow or row, selection and selection.ecol or item.finish
    local info = scope(item.rule, buf, row, item.col, erow, finish, cache, manual, selection)
      or item.before
    if info then
      info.range = { srow = row, scol = item.col, erow = erow, ecol = finish }
      info.selection = selection and selection.text
      info.original = selection and (selection.original or selection.text)
        or line:sub(item.col + 1, finish)
      local body = render(item, info, data.options, line:sub(finish + 1))
      if api.nvim_get_current_buf() ~= buf or api.nvim_get_current_win() ~= win
        or api.nvim_buf_get_changedtick(buf) ~= tick
      then
        return false
      end
      if body and (not seen or not seen[body]) and (not item.tick or item.tick == tick) then
        if selection and vim.fn.mode():match("^[vV\22sS\19]") then
          vim.cmd.normal({ args = { vim.keycode("<Esc>") }, bang = true })
        end
        local ok, plain = apply(buf, data, info.range, body, joined or item.rule.skip_undo, info)
        if ok then
          trace(data.options, "expanded " .. (item.rule.description or item.rule.trigger))
          return true, plain, body
        end
      end
    end
  end
  return false
end

local function line_parts(line, col)
  local offset = math.max(0, col - MAX_BYTES)
  while offset > 0 and line:byte(offset + 1) >= 128 and line:byte(offset + 1) < 192 do
    offset = offset - 1
  end
  local right = math.min(#line, col + MAX_BYTES)
  while right < #line and line:byte(right + 1) >= 128 and line:byte(right + 1) < 192 do
    right = right + 1
  end
  return line:sub(offset + 1, col), line:sub(col + 1, right), offset
end

local function auto_candidates(data, prefix, suffix, offset)
  local list = vim.list_extend({}, data.auto[prefix:sub(-1)] or {})
  vim.list_extend(list, data.regex)
  return candidates(data, list, prefix, suffix, offset)
end

function M.expand(key)
  local buf = api.nvim_get_current_buf()
  local data = get_data(buf)
  if not data or vim.fn.pumvisible() ~= 0 then return false end
  local list = key and data.keys[keycode(key, data.driver)] or (not key and data.manual)
  if not list then return false end
  local cursor = api.nvim_win_get_cursor(0)
  local line = api.nvim_get_current_line()
  local col = cursor[2]
  if not key and vim.fn.mode() == "n" then
    local char = line:match("^.[\128-\191]*", col + 1)
    col = col + #(char or "")
  end
  local prefix, suffix, offset = line_parts(line, col)
  local items = candidates(data, list, prefix, suffix, offset, key ~= nil)
  local state = attached[buf]
  local prekey = state and state.prekey
  if prekey and prekey.tick == api.nvim_buf_get_changedtick(buf) and prekey.win == api.nvim_get_current_win()
    and prekey.row == cursor[1] - 1 and prekey.col == col
  then
    for _, item in ipairs(items) do
      local proof = prekey.rules[item.rule]
      if proof and proof.col == item.col and proof.finish == item.finish then item.before = proof.before end
    end
  end
  local expanded = perform(buf, data, items, cursor[1] - 1, line, true)
  return expanded
end

local function valid_range(buf, range)
  local sr, sc, er, ec = range.srow, range.scol, range.erow, range.ecol
  for _, value in ipairs({ sr, sc, er, ec }) do
    if type(value) ~= "number" or value < 0 or value % 1 ~= 0 then return false end
  end
  if sr == nil or sc == nil or er == nil or ec == nil or sr > er or (sr == er and sc > ec)
    or er >= api.nvim_buf_line_count(buf)
  then
    return false
  end
  local function boundary(row, col)
    local line = api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
    local byte = line:byte(col + 1)
    return col <= #line and (not byte or byte < 128 or byte >= 192)
  end
  return boundary(sr, sc) and boundary(er, ec)
end

function M.visual(key, selection)
  local buf = api.nvim_get_current_buf()
  local data = get_data(buf)
  if not data or type(selection) ~= "table" or not valid_range(buf, selection)
    or (selection.srow == selection.erow and selection.scol == selection.ecol)
  then
    return false
  end
  local list = data.visual[keycode(key, data.driver)]
  if not list then return false end
  local original = table.concat(api.nvim_buf_get_text(buf, selection.srow, selection.scol, selection.erow, selection.ecol, {}), "\n")
  if selection.original and selection.original ~= original then return false end
  selection = vim.tbl_extend("keep", selection, { text = original, original = original })
  local items = candidates(data, list, "", "", selection.scol, true, true)
  return perform(buf, data, items, selection.srow, "", true, selection)
end

function M.insert(spec)
  local buf = api.nvim_get_current_buf()
  local data = get_data(buf)
  if not data or type(spec) ~= "table" then return false end
  local cur = api.nvim_win_get_cursor(0)
  local sr, sc = spec.srow or cur[1] - 1, spec.scol or cur[2]
  local range = { srow = sr, scol = sc, erow = spec.erow or sr, ecol = spec.ecol or sc }
  if not valid_range(buf, range) then return false end
  local ok, body = pcall(function()
    return rules.render(rules.prepare({ trigger = "_", replacement = spec.replacement }, M.variables))
  end)
  if not ok then report(body); return false end
  return body ~= nil and apply(buf, data, range, body)
end

function M.pick()
  local buf = api.nvim_get_current_buf()
  if not options(buf).enabled then
    return vim.notify("Typst snippets are disabled", vim.log.levels.INFO)
  end
  if not vim.bo[buf].modifiable or vim.bo[buf].filetype ~= "typst" then
    return vim.notify("Typst snippets require a modifiable Typst buffer", vim.log.levels.INFO)
  end
  local data = get_data(buf)
  if not data then return end
  if not get_engine(data.options) then return report("LuaSnip is unavailable", vim.log.levels.WARN) end
  local items = vim.tbl_filter(function(rule) return not rule.visual end, data.list)
  if #items == 0 then return report("No snippets in the enabled Typst packs", vim.log.levels.INFO) end
  local win, cursor, tick = api.nvim_get_current_win(), api.nvim_win_get_cursor(0), api.nvim_buf_get_changedtick(buf)
  require("typst.picker").select(items, {
    prompt = "Typst snippets",
    format_item = function(rule)
      return ("%s (%s)"):format(rule.description or (rule.trigger ~= "" and rule.trigger or rule.triggerKey), rule.pack)
    end,
  }, function(rule)
    if not rule or api.nvim_get_current_win() ~= win or api.nvim_get_current_buf() ~= buf
      or api.nvim_buf_get_changedtick(buf) ~= tick or not vim.deep_equal(api.nvim_win_get_cursor(win), cursor)
    then
      return
    end
    local current = get_data(buf)
    if not current or current.options.engine ~= data.options.engine then return end
    local row, col = cursor[1] - 1, cursor[2]
    local item = { rule = rule, match = { [0] = rule.trigger }, col = col, finish = col }
    for _, candidate in ipairs(current.list) do
      if same(rule, candidate) then
        item.rule = candidate
        if candidate.legacy then
          local success, body = pcall(legacy_body, candidate, context.in_math(buf))
          if success then apply(buf, current, { srow = row, scol = col, erow = row, ecol = col }, body) end
        else
          perform(buf, current, { item }, row, api.nvim_get_current_line(), true)
        end
        return
      end
    end
  end)
end

local function on_char(buf, state)
  local data = state.data
  local char = vim.v.char
  state.prekey = nil
  local replay = state.undo_input
  state.undo_input = nil
  if not vim.bo[buf].modifiable or vim.o.paste or vim.fn.pumvisible() ~= 0
    or char == "" or (#char > 1 and (not data.options.ime or vim.fn.strchars(char, false) ~= 1
      or vim.fn.strchars(char, true) ~= 1 or vim.fn.strdisplaywidth(char) == 0))
  then
    state.probes = nil
    return
  end
  local probes = state.probes
  state.probes = nil
  local special = char:match("^" .. syntax_key .. "$")
  local automatic = data.options.auto and (#data.regex > 0 or data.auto[char:sub(-1)] ~= nil)
  if not probes and not automatic
    and not (special and (data.prefixes[char] or data.syntax_manual[char] or #data.manual_regex > 0))
  then return end
  local win, cursor = api.nvim_get_current_win(), api.nvim_win_get_cursor(0)
  local row, col = cursor[1] - 1, cursor[2]
  local tick, line = api.nvim_buf_get_changedtick(buf), api.nvim_get_current_line()
  local prefix, suffix, offset = line_parts(line, col)
  local head = prefix .. char
  local list = automatic and auto_candidates(data, head, suffix, offset) or {}
  local manual = vim.list_extend({}, data.syntax_manual[char] or {})
  if special then vim.list_extend(manual, data.manual_regex) end
  local cache = { options = data.options }
  local next_probes, proofs = {}, {}
  for rule, probe in pairs(probes or {}) do
    if probe.tick == tick and probe.win == win and probe.row == row and probe.col == col then
      local part = line:sub(probe.start + 1, col) .. char
      if rule.trigger:sub(1, #part) == part then
        if #part < #rule.trigger then
          next_probes[rule] = vim.tbl_extend("force", probe, { col = col + #char, tick = tick + 1 })
        else
          if rule.auto then
            for _, item in ipairs(list) do
              if item.rule == rule and item.col == probe.start and not item.match.after then
                item.before = probe.info
              end
            end
          else
            table.insert(manual, rule)
            proofs[rule] = { col = probe.start, finish = col + #char, before = probe.info }
          end
        end
      end
    end
  end
  if special then
    -- Establish scope before punctuation can be parsed as a reference, string or comment.
    for _, rule in ipairs(data.prefixes[char] or {}) do
      local size = #rule.trigger - 1
      while size > 0 and head:sub(-size) ~= rule.trigger:sub(1, size) do size = size - 1 end
      if size > 0 and size <= #prefix + #char then
        local start = col + #char - size
        local info = scope(rule, buf, row, start, row, col, cache, false)
        if info then next_probes[rule] = { start = start, row = row, col = col + #char, tick = tick + 1, win = win, info = info } end
      end
    end
    for _, item in ipairs(list) do
      item.before = item.before or scope(item.rule, buf, row, item.col, row, item.finish - #char, cache, false)
    end
  end
  local accepted = {}
  for _, item in ipairs(candidates(data, manual, head, suffix, offset)) do
    local proof = proofs[item.rule]
    item.before = proof and proof.col == item.col and proof.finish == item.finish and proof.before
      or (special and scope(item.rule, buf, row, item.col, row, item.finish - #char, cache, false))
    if item.before then accepted[item.rule] = item end
  end
  if next(accepted) then
    state.prekey = { tick = tick + 1, win = win, row = row, col = col + #char, rules = accepted }
  end
  state.probes = next(next_probes) and next_probes or nil
  if #list == 0 then return end
  for _, item in ipairs(list) do
    item.tick = tick + 1
    if item.rule.skip_undo and not replay
      and (item.before or scope(item.rule, buf, row, item.col, row, item.finish - #char, cache, false))
    then
      -- Insert mode needs an undo break before the final key of a U trigger.
      state.undo_input, state.probes = true, probes
      vim.v.char = ""
      api.nvim_feedkeys(vim.keycode("<C-G>u") .. char, "int", false)
      return
    end
  end
  local expect = line:sub(1, col) .. char .. line:sub(col + 1)
  vim.schedule(function()
    if attached[buf] ~= state or state.data ~= data or api.nvim_get_current_win() ~= win
      or api.nvim_get_current_buf() ~= buf or api.nvim_get_mode().mode ~= "i" or not vim.bo[buf].modifiable
      or vim.fn.pumvisible() ~= 0 or api.nvim_buf_get_changedtick(buf) ~= tick + 1
      or api.nvim_get_current_line() ~= expect or not vim.deep_equal(api.nvim_win_get_cursor(win), { row + 1, col + #char })
    then
      return
    end
    local success, plain, body = perform(buf, data, list, row, expect, false)
    local seen = body and { [body] = true } or {}
    for _ = 1, math.min(data.options.recursion or 0, 16) do
      if not success or not plain or vim.fn.mode() ~= "i" then break end
      local current = api.nvim_win_get_cursor(win)
      local edited = api.nvim_get_current_line()
      if current[1] ~= row + 1 or edited == expect then break end
      expect = edited
      local head, tail, start = line_parts(edited, current[2])
      success, plain, body = perform(buf, data, auto_candidates(data, head, tail, start), row, edited, false, nil, true, seen)
      if body then seen[body] = true end
    end
  end)
end

function M.reload(buf)
  buf = buf and buf ~= 0 and buf or api.nvim_get_current_buf()
  local opts = options(buf)
  if not opts.enabled or vim.bo[buf].filetype ~= "typst" then return false end
  local ok, data = pcall(compile, buf, opts)
  if not ok then report(data); return false end
  if attached[buf] then
    attached[buf].data, attached[buf].probes, attached[buf].prekey = data, nil, nil
    update_keys(buf, data)
  else
    M.attach(buf, data)
  end
  return true
end

function M.detach(buf)
  buf = buf and buf ~= 0 and buf or api.nvim_get_current_buf()
  local state = attached[buf]
  if not state then return end
  attached[buf] = nil
  pcall(api.nvim_del_augroup_by_id, state.group)
  state.data.driver.detach(buf)
  if state.watching then require("typst.snippet_files").detach(buf) end
end

function M.attach(buf, data)
  buf = buf and buf ~= 0 and buf or api.nvim_get_current_buf()
  if attached[buf] or vim.bo[buf].filetype ~= "typst" then return end
  local opts = options(buf)
  if not opts.enabled then return end
  if not data then
    local ok, result = pcall(compile, buf, opts)
    if not ok then report(result); return end
    data = result
  end
  local group = api.nvim_create_augroup("TypstSnippets" .. buf, {})
  local state = { group = group, data = data }
  attached[buf] = state
  api.nvim_create_autocmd("InsertCharPre", {
    group = group, buffer = buf, callback = function() on_char(buf, state) end,
  })
  api.nvim_create_autocmd("BufFilePost", {
    group = group, buffer = buf, callback = function() M.reload(buf) end,
  })
  api.nvim_create_autocmd({ "BufUnload", "FileType" }, {
    group = group, buffer = buf, callback = function(event)
      if event.event == "BufUnload" or vim.bo[buf].filetype ~= "typst" then M.detach(buf) end
    end,
  })
  update_keys(buf, data)
  if #(opts.files or {}) + #(opts.variable_files or {}) > 0 then
    local files = require("typst.snippet_files")
    if files.watch then
      files.watch(buf, opts, function()
        if attached[buf] == state then M.reload(buf) end
      end)
      state.watching = true
    end
  end
end

return M
