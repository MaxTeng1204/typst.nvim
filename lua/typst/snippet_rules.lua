local M = {}

-- Regex triggers use Vim very-magic syntax. JavaScript-style (?:...) and
-- (?<name>...) are also accepted. matchlist exposes up to nine captures.
-- Triggers match a single line. i controls case, u uses native UTF-8, and
-- m/s have no effect. JavaScript Unicode sets (v) and named backreferences
-- are unsupported. Use Vim lookaround syntax and numeric backreferences.
M.variables = {
  GREEK = [[%(alpha|beta|gamma|delta|epsilon|zeta|eta|theta|iota|kappa|lambda|mu|nu|xi|omicron|pi|rho|sigma|tau|upsilon|phi|chi|psi|omega|Gamma|Delta|Theta|Lambda|Xi|Pi|Sigma|Phi|Psi|Omega)]],
  SYMBOL = [[%(infinity|nabla|diff|emptyset|forall|exists|subset|supset|union|sect|times|dot)]],
  MORE_SYMBOLS = [[%(arrow\.[lr]|lt\.eq|gt\.eq|plus\.minus|sum|product|integral|lim|log|sin|cos|tan)]],
  ACCENT = [[%(hat|bar|tilde|dot|dot\.double|vec|underline|overline)]],
}

local option_fields = { A = "auto", r = "regex", v = "visual", w = "word", U = "skip_undo" }
local visual_keys = { VISUAL = true, VISUAL_ORIGINAL = true }

local function index(value)
  return type(value) == "number" and value >= 0 and value <= 2147483646 and value % 1 == 0
end

function M.text_node(text)
  vim.validate("text", text, "string")
  return { kind = "text", text = text }
end

function M.tabstop_node(number, default)
  assert(index(number), "tabstop index must be a non-negative integer")
  vim.validate("tabstop default", default, "string", true)
  return { kind = "tabstop", index = number, default = default }
end

function M.capture_node(key, default)
  assert(index(key) or type(key) == "string" and key ~= "", "capture key must be an index or name")
  vim.validate("capture default", default, "string", true)
  return { kind = "capture", key = key, default = default }
end

local function validate_list(name, values, item)
  assert(vim.islist(values), name .. " must be a list")
  for _, value in ipairs(values) do
    assert(item(value), "invalid " .. name .. " entry")
  end
end

local function string_value(value)
  return type(value) == "string" and value ~= ""
end

local function macro(value)
  if string_value(value) then
    return true
  end
  if type(value) ~= "table" or not string_value(value.name) then
    return false
  end
  if value.arguments ~= nil then
    validate_list("macro arguments", value.arguments, index)
  end
  return true
end

local function nodes(value)
  validate_list("replacement nodes", value, function(node)
    if type(node) ~= "table" then
      return false
    end
    if node.kind == "text" then
      return type(node.text) == "string"
    elseif node.kind == "tabstop" then
      return M.tabstop_node(node.index, node.default) ~= nil
    elseif node.kind == "capture" then
      return M.capture_node(node.key, node.default) ~= nil
    end
    return false
  end)
  return value
end

local function compile_regex(trigger, flags, after)
  local parts = { flags:find("i", 1, true) and [[\c\v]] or [[\C\v]], after and "^%(" or "%(" }
  local names, groups, pos = {}, 0, 1
  while pos <= #trigger do
    local char = trigger:sub(pos, pos)
    local pair = trigger:sub(pos, pos + 1)
    if char == "\\" then
      assert(#pair == 2, "trailing backslash in regex trigger")
      assert(not pair:match("^\\[mMvVcC]$") and not trigger:sub(pos, pos + 2):match("^\\z[se]$"),
        "inline regex mode and match-boundary overrides are unsupported")
      parts[#parts + 1], pos = pair, pos + 2
    elseif char == "[" then
      local last = pos + 1
      if trigger:sub(last, last) == "^" then last = last + 1 end
      if trigger:sub(last, last) == "]" then last = last + 1 end
      while last <= #trigger and trigger:sub(last, last) ~= "]" do
        local atom = trigger:match("^%[([:.=])", last)
        if atom then
          local _, ending = trigger:find(atom .. "]", last + 2, true)
          assert(ending, "unclosed regex character class")
          last = ending + 1
        else
          last = last + (trigger:sub(last, last) == "\\" and 2 or 1)
        end
      end
      assert(last <= #trigger, "unclosed regex character class")
      parts[#parts + 1], pos = trigger:sub(pos, last), last + 1
    elseif pair == "%(" or trigger:sub(pos, pos + 2) == "(?:" then
      parts[#parts + 1], pos = "%(", pos + (pair == "%(" and 2 or 3)
    elseif char == "(" then
      groups = groups + 1
      assert(groups <= 9, "regex triggers support at most nine capturing groups")
      if pair == "(?" then
        local name, after = trigger:match("^%(%?<([%a_][%w_]*)>()", pos)
        assert(name, "unsupported regex group; use Vim very-magic syntax")
        assert(not names[name], "duplicate regex capture name " .. name)
        names[name], pos = groups, after
      else
        pos = pos + 1
      end
      parts[#parts + 1] = "("
    else
      parts[#parts + 1], pos = char, pos + 1
    end
  end
  parts[#parts + 1] = after and ")" or ")$"
  local pattern = table.concat(parts)
  local ok, err = pcall(vim.regex, pattern)
  assert(ok, "invalid snippet regex: " .. tostring(err))
  return pattern, groups, names
end

local function escape_lsp(text)
  return (text:gsub("([\\$}])", "\\%1"))
end

local function template(text)
  local function parse(pos, in_default)
    local tokens, literal, braces = {}, {}, 0
    local function flush()
      if #literal > 0 then
        tokens[#tokens + 1] = M.text_node(table.concat(literal))
        literal = {}
      end
    end
    while pos <= #text do
      local char, next_char = text:sub(pos, pos), text:sub(pos + 1, pos + 1)
      if char == "\\" and next_char ~= "" and ("\\${}[]"):find(next_char, 1, true) then
        literal[#literal + 1], pos = next_char, pos + 2
      elseif char == "}" and in_default and braces == 0 then
        flush()
        return tokens, pos + 1
      else
        local number, ending, after = text:match("^%${(%d+)([:}])()", pos)
        if not number then
          number, after = text:match("^%$(%d+)()", pos)
        end
        local capture, capture_after = text:match("^%[%[([%w_]+)%]%]()", pos)
        local variable, variable_after = text:match("^%${([%a_][%w_]*)}()", pos)
        if number then
          assert(not in_default, "nested Suite tabstops are unsupported")
          number = tonumber(number)
          assert(index(number), "tabstop index is out of range")
          flush()
          local default
          if ending == ":" then
            default, after = parse(after, true)
          end
          tokens[#tokens + 1] = { kind = "tabstop", index = number, default = default }
          pos = after
        elseif capture or visual_keys[variable] then
          flush()
          tokens[#tokens + 1] = M.capture_node(tonumber(capture) or capture or variable)
          pos = capture_after or variable_after
        else
          if in_default then
            if char == "{" then braces = braces + 1 end
            if char == "}" then braces = braces - 1 end
          end
          literal[#literal + 1], pos = char, pos + 1
        end
      end
    end
    assert(not in_default, "unclosed Suite placeholder")
    flush()
    return tokens
  end
  return parse(1, false)
end

function M.prepare(definition, variables)
  vim.validate("Suite rule", definition, "table")
  local rule = vim.deepcopy(definition)
  for _, field in ipairs({ "trigger", "triggerAfter", "triggerKey", "flags", "options", "description", "language", "pack" }) do
    vim.validate(field, rule[field], "string", true)
  end
  vim.validate("enabled", rule.enabled, "boolean", true)
  vim.validate("priority", rule.priority, "number", true)
  rule.priority = rule.priority or 0
  assert(rule.priority > -math.huge and rule.priority < math.huge, "priority must be finite")
  rule.pack = rule.pack or "custom"
  assert(rule.pack ~= "" and not rule.pack:find("%s"), "pack must be a non-blank name without whitespace")
  rule.options = rule.options or ""
  rule.flags = rule.flags or ""
  assert(not rule.options:find("[^tmMnArvwcUCT]"), "unknown Suite rule option")
  for option, field in pairs(option_fields) do
    rule[field] = rule.options:find(option, 1, true) ~= nil
  end
  assert(not (rule.regex and rule.visual), "regex and visual options are mutually exclusive")
  assert(not rule.flags:find("[^imsu]"), "unsupported regex flag; supported flags are i, m, s and u")
  for flag in rule.flags:gmatch(".") do
    assert(not rule.flags:find(flag .. ".*" .. flag), "duplicate regex flag " .. flag)
  end
  assert(rule.regex or rule.flags == "", "flags require a regex trigger")

  if rule.excludedEnvironments ~= nil then
    validate_list("excludedEnvironments", rule.excludedEnvironments, string_value)
  end
  for _, field in ipairs({ "includedMacros", "excludedMacros" }) do
    if rule[field] ~= nil then validate_list(field, rule[field], macro) end
  end
  if type(rule.includedPaths) == "table" then
    validate_list("includedPaths", rule.includedPaths, function(value)
      return string_value(value) or type(value) == "function"
    end)
  elseif rule.includedPaths ~= nil then
    assert(string_value(rule.includedPaths) or type(rule.includedPaths) == "function", "invalid includedPaths")
  end
  if type(rule.context) == "table" then
    validate_list("context", rule.context, function(value) return type(value) == "function" end)
  else
    vim.validate("context", rule.context, "function", true)
  end

  vim.validate("snippet variables", variables, "table", true)
  rule.trigger = rule.trigger or ""
  rule.triggerKey = rule.triggerKey ~= "" and rule.triggerKey or nil
  local function expand(text)
    return (text:gsub("%${([%a_][%w_]*)}", function(name)
      local value = variables and variables["${" .. name .. "}"]
      if value == nil and variables then value = variables[name] end
      if value == nil then value = M.variables[name] end
      vim.validate("snippet variable " .. name, value, "string", true)
      return value
    end))
  end
  rule.trigger = expand(rule.trigger)
  assert(not rule.trigger:find("[\r\n]"), "trigger must be on one line")
  assert(rule.trigger ~= "" or rule.triggerKey, "a trigger or triggerKey is required")
  rule.template, rule.after_pattern = nil, nil
  if type(rule.replacement) == "string" then
    rule.template = template(rule.replacement)
    if not rule.regex and vim.fn.strchars(rule.trigger) <= 1 then
      for _, token in ipairs(rule.template) do
        if token.kind == "capture" and token.key == "VISUAL" then
          rule.visual = true
          break
        end
      end
    end
  elseif type(rule.replacement) == "table" then
    rule.template = nodes(rule.replacement)
  else
    vim.validate("replacement", rule.replacement, "function")
  end
  if rule.triggerAfter ~= nil then
    rule.triggerAfter = expand(rule.triggerAfter)
    assert(not rule.visual and rule.trigger ~= "", "triggerAfter requires a non-visual trigger")
    assert(rule.triggerAfter ~= "" and not rule.triggerAfter:find("[\r\n]"), "triggerAfter must be non-empty on one line")
  end
  if rule.visual then
    assert(not rule.triggerKey or rule.trigger == "", "visual triggers use either trigger or triggerKey")
    assert(rule.triggerKey or vim.fn.strchars(rule.trigger) == 1, "visual trigger must be a single character")
  elseif rule.regex then
    assert(rule.trigger ~= "", "regex trigger must be non-empty")
    rule.pattern, rule.capture_count, rule.capture_names = compile_regex(rule.trigger, rule.flags)
    if rule.triggerAfter then
      rule.after_pattern, rule.after_count, rule.after_names = compile_regex(rule.triggerAfter, rule.flags, true)
      for name in pairs(rule.after_names) do
        assert(not rule.capture_names[name], "duplicate regex capture name " .. name)
      end
    end
  end
  return rule
end

local function is_boundary(char, delimiters)
  if not char then
    return true
  end
  if delimiters and delimiters ~= "" then
    return delimiters:find(char, 1, true) ~= nil
  end
  if #char == 1 then
    return char:match("^[%w_]$") == nil
  end
  return vim.fn.charclass(char) ~= 2
end

function M.match(rule, prefix, suffix, word_delimiters)
  if rule.trigger == "" then
    return
  end
  local captures, full
  if rule.regex then
    captures = vim.fn.matchlist(prefix, rule.pattern)
    full = captures[1]
  else
    local start = #prefix - #rule.trigger + 1
    if start >= 1 and prefix:sub(start) == rule.trigger then
      full = rule.trigger
    end
  end
  if not full or full == "" then
    return
  end
  local before = prefix:sub(1, #prefix - #full)
  local escapes = before:match("(\\*)$")
  if #escapes % 2 ~= 0 then
    return
  end
  suffix = suffix or ""
  local after, after_captures
  if rule.after_pattern then
    after_captures = vim.fn.matchlist(suffix, rule.after_pattern)
    after = after_captures[1]
  elseif rule.triggerAfter and suffix:sub(1, #rule.triggerAfter) == rule.triggerAfter then
    after = rule.triggerAfter
  end
  if rule.triggerAfter and not after then
    return
  end
  if rule.word then
    local left = before:match("([%z\1-\127\194-\244][\128-\191]*)$")
    local right = suffix:match("^(.[\128-\191]*)", (after and #after or 0) + 1)
    if not (is_boundary(left, word_delimiters) and is_boundary(right, word_delimiters)) then
      return
    end
  end
  local result = { [0] = full, after = after }
  local function append(values, count, names, offset)
    for i = 1, count do result[offset + i] = values[i + 1] end
    for name, i in pairs(names) do
      result.groups = result.groups or {}
      result.groups[name] = values[i + 1]
      if name ~= "groups" and name ~= "after" and name ~= "triggerAfter" then
        result[name] = values[i + 1]
      end
    end
  end
  if captures then
    append(captures, rule.capture_count, rule.capture_names, 0)
    if after_captures then
      append(after_captures, rule.after_count, rule.after_names, rule.capture_count)
      local trailing = { [0] = after }
      for i = 1, rule.after_count do trailing[i] = after_captures[i + 1] end
      if next(rule.after_names) then
        trailing.groups = {}
        for name, i in pairs(rule.after_names) do trailing.groups[name] = trailing[i] end
      end
      result.triggerAfter = trailing
    end
  elseif after then
    result[1] = after
  end
  return result
end

local function captured(rule, match, info, token)
  local key = token.key
  if type(key) == "string" then key = key:match("^%${([%a_][%w_]*)}$") or key end
  local value
  if key == "VISUAL" then
    value = info.selection
  elseif key == "VISUAL_ORIGINAL" then
    value = info.original or info.selection
  elseif type(key) == "number" or tonumber(key) then
    value = match[tonumber(key) + (rule.regex and 1 or 0)]
  else
    value = (match.groups or match)[key]
  end
  return value or token.default or ""
end

function M.render(rule, match, info)
  match, info = match or {}, info or {}
  local tokens = rule.template
  if type(rule.replacement) == "function" then
    if match.after ~= nil then
      info = vim.tbl_extend("force", info, { triggerAfter = match.triggerAfter or match.after })
    end
    local value = rule.replacement(rule.regex and match or rule.visual and (info.selection or "") or match[0] or rule.trigger, info)
    if type(value) == "string" then
      tokens = template(value)
    elseif type(value) == "table" then
      tokens = nodes(value)
    else
      return
    end
  end

  local function text(token)
    return token.kind == "capture" and captured(rule, match, info, token) or token.text
  end
  local defaults, seen, output = {}, {}, {}
  for _, token in ipairs(tokens) do
    if token.kind == "tabstop" and token.default ~= nil then
      local default = token.default
      if type(default) == "table" then
        default = table.concat(vim.tbl_map(text, default))
      end
      local i = token.index
      assert(defaults[i] == nil or defaults[i] == default, "conflicting defaults for Suite tabstop " .. i)
      defaults[i] = default
    end
  end
  for _, token in ipairs(tokens) do
    if token.kind == "tabstop" then
      local i = token.index
      local default = not seen[i] and defaults[i]
      output[#output + 1] = "${" .. (i + 1) .. (default and default ~= "" and ":" .. escape_lsp(default) or "") .. "}"
      seen[i] = true
    else
      output[#output + 1] = escape_lsp(text(token))
    end
  end
  return table.concat(output)
end

return M
