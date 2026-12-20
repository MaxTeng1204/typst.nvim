local M = {}
local context = require("typst.context")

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

--- Register a native snippet body. Registering the same pack and trigger replaces it.
function M.register(definition)
  vim.validate("definition", definition, "table")
  for _, field in ipairs({ "trigger", "pack" }) do
    vim.validate(field, definition[field], function(value)
      return type(value) == "string" and value ~= "" and not value:find("%s")
    end, "non-blank string without whitespace")
  end
  for _, field in ipairs({ "auto", "postfix", "enabled" }) do
    vim.validate(field, definition[field], "boolean", true)
  end
  if definition.body ~= nil or definition.enabled ~= false then
    vim.validate("body", definition.body, function(value)
      return type(value) == "string" and value:find("%S") ~= nil
    end, "non-blank string")
  end
  assert(definition.enabled == false or not definition.postfix or definition.body:find("{{operand}}", 1, true),
    "postfix body needs {{operand}}")

  local snippet = vim.deepcopy(definition)
  for index, existing in ipairs(definitions) do
    if existing.pack == snippet.pack and existing.trigger == snippet.trigger then
      definitions[index] = snippet
      return
    end
  end
  definitions[#definitions + 1] = snippet
end

local function enabled(options, snippet)
  return snippet.enabled ~= false and vim.tbl_contains(options.packs, snippet.pack)
end

local function engine(options)
  if options.engine == "luasnip" then
    local ok, luasnip = pcall(require, "luasnip")
    if ok then
      return luasnip.lsp_expand, luasnip.in_snippet
    end
    return nil
  end
  return vim.snippet.expand, vim.snippet.active
end

local function snippet_body(snippet, in_math, operand)
  local body = in_math and snippet.math_body or snippet.body
  if snippet.postfix then
    local text = operand and operand:gsub("[\\$}]", "\\%0") or "${1:x}"
    return (body:gsub("{{operand}}", function() return text end))
  end
  return body
end

local function notify_error(err)
  vim.notify("Could not expand Typst snippet: " .. tostring(err), vim.log.levels.ERROR)
end

--- Pick a snippet for the current writable Typst buffer.
function M.pick()
  local buf = vim.api.nvim_get_current_buf()
  local options = require("typst.config").get(buf).snippets
  if not options.enabled then
    vim.notify("Typst snippets are disabled", vim.log.levels.INFO)
    return
  end
  if vim.bo[buf].filetype ~= "typst" or not vim.bo[buf].modifiable then
    vim.notify("Typst snippets require a modifiable Typst buffer", vim.log.levels.INFO)
    return
  end

  local expand = engine(options)
  if not expand then
    vim.notify("LuaSnip is unavailable for Typst snippets", vim.log.levels.WARN)
    return
  end
  local items = {}
  for _, snippet in ipairs(definitions) do
    if enabled(options, snippet) then
      items[#items + 1] = snippet
    end
  end
  if #items == 0 then
    vim.notify("No snippets in the enabled Typst packs", vim.log.levels.INFO)
    return
  end

  local win = vim.api.nvim_get_current_win()
  local cursor = vim.api.nvim_win_get_cursor(win)
  local changedtick = vim.api.nvim_buf_get_changedtick(buf)
  require("typst.picker").select(items, {
    prompt = "Typst snippets",
    format_item = function(snippet)
      return ("%s (%s)"):format(snippet.trigger, snippet.pack)
    end,
  }, function(snippet)
    if not snippet or vim.api.nvim_get_current_win() ~= win or vim.api.nvim_get_current_buf() ~= buf then
      return
    end
    if vim.api.nvim_buf_get_changedtick(buf) ~= changedtick
      or not vim.bo[buf].modifiable
      or vim.bo[buf].filetype ~= "typst"
      or not vim.deep_equal(vim.api.nvim_win_get_cursor(win), cursor)
    then
      return
    end

    local current = require("typst.config").get(buf).snippets
    if not current.enabled or current.engine ~= options.engine or not enabled(current, snippet) then
      return
    end
    local ok, err = pcall(expand, snippet_body(snippet, context.in_math(buf)))
    if not ok then
      notify_error(err)
    end
  end)
end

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

local function match_trigger(options, prefix)
  local best, best_start, operand
  for _, snippet in ipairs(definitions) do
    local trigger = snippet.trigger
    if snippet.auto and enabled(options, snippet) and prefix:sub(-#trigger) == trigger
      and (not best or #trigger > #best.trigger)
    then
      local finish = #prefix - #trigger
      local start = snippet.postfix and operand_start(prefix, finish) or (not snippet.postfix and finish + 1)
      if start then
        local before = prefix:sub(1, start - 1)
        if not before:match("[%w_.\\\128-\255]$") then
          best, best_start = snippet, start
          operand = snippet.postfix and prefix:sub(start, finish) or nil
        end
      end
    end
  end
  return best, best_start, operand
end

local function on_char(buf, options, attachment)
  if not vim.bo[buf].modifiable or vim.fn.pumvisible() ~= 0 then
    return
  end
  local char = vim.v.char
  local win = vim.api.nvim_get_current_win()
  local cursor = vim.api.nvim_win_get_cursor(win)
  local row, col = cursor[1] - 1, cursor[2]
  local line = vim.api.nvim_get_current_line()
  local suffix = line:sub(col + 1)
  if suffix:match("^[%w_\128-\255]") then
    return
  end
  local prefix = line:sub(1, col) .. char
  local snippet, start, operand = match_trigger(options, prefix)
  if not snippet then
    return
  end

  local expected_tick = vim.api.nvim_buf_get_changedtick(buf) + 1
  vim.schedule(function()
    if attached[buf] ~= attachment or vim.api.nvim_get_current_win() ~= win
      or vim.api.nvim_get_current_buf() ~= buf or vim.api.nvim_get_mode().mode ~= "i"
      or not vim.bo[buf].modifiable or vim.fn.pumvisible() ~= 0
      or vim.api.nvim_buf_get_changedtick(buf) ~= expected_tick
      or vim.api.nvim_get_current_line() ~= prefix .. suffix
      or not vim.deep_equal(vim.api.nvim_win_get_cursor(win), { row + 1, #prefix })
    then
      return
    end
    local root = context.root(buf)
    if not root then
      return
    end
    local first, first_node = context.at(buf, row, start - 1, root)
    local last, last_node = context.at(buf, row, #prefix - 1, root)
    if first ~= "math" or last ~= "math" or first_node ~= last_node then
      return
    end

    local expand, active = engine(options)
    if not expand or (active and active()) then
      return
    end
    local original = prefix:sub(start)
    local body = snippet_body(snippet, true, operand)
    -- One undo restores the trigger without undoing the typing that preceded it.
    vim.cmd("let &l:undolevels = &l:undolevels")
    vim.api.nvim_buf_set_text(buf, row, start - 1, row, #prefix, {})
    vim.api.nvim_win_set_cursor(win, { row + 1, start - 1 })
    vim.cmd("silent! undojoin")
    local ok, err = pcall(expand, body)
    if not ok then
      if vim.api.nvim_get_current_line() == prefix:sub(1, start - 1) .. suffix then
        vim.api.nvim_buf_set_text(buf, row, start - 1, row, start - 1, { original })
        vim.api.nvim_win_set_cursor(win, { row + 1, #prefix })
      end
      notify_error(err)
    end
    vim.cmd("let &l:undolevels = &l:undolevels")
  end)
end

function M.detach(buf)
  buf = buf and buf ~= 0 and buf or vim.api.nvim_get_current_buf()
  if attached[buf] then
    pcall(vim.api.nvim_del_augroup_by_id, attached[buf])
    attached[buf] = nil
  end
end

function M.attach(buf)
  buf = buf and buf ~= 0 and buf or vim.api.nvim_get_current_buf()
  if attached[buf] or vim.bo[buf].filetype ~= "typst" then
    return
  end
  local options = require("typst.config").get(buf).snippets
  if not options.enabled or not options.auto then
    return
  end
  local group = vim.api.nvim_create_augroup("TypstSnippets" .. buf, {})
  attached[buf] = group
  vim.api.nvim_create_autocmd("InsertCharPre", {
    group = group,
    buffer = buf,
    callback = function() on_char(buf, options, group) end,
  })
  vim.api.nvim_create_autocmd({ "BufUnload", "FileType" }, {
    group = group,
    buffer = buf,
    callback = function(event)
      if event.event == "BufUnload" or vim.bo[buf].filetype ~= "typst" then
        M.detach(buf)
      end
    end,
  })
end

return M
