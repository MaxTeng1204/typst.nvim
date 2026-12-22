local M = {}

local defaults = {
  snippets = {
    enabled = true, auto = false, packs = { "math", "greek", "calculus" }, engine = "native",
    tab = false, visual_keys = false, ime = false, variables = {}, definitions = {}, files = {}, variable_files = {},
    trim = true, recursion = 0, debug = "off", word_delimiters = "",
    text_macros = {}, restricted_macros = {}, math_languages = {}, typst_languages = {},
  },
  editing = {
    enabled = false, fraction = false, matrix = true, tabout = true, auto_delete = true,
    enlarge = true, enlarge_space = false, exit_at_edge = true,
    fraction_symbol = "frac", fraction_breaks = "+-=,;&<>", fraction_excluded = { "op" },
    fraction_spaces = { "dot" }, matrix_names = { "mat", "cases", "vec" }, closers = { ")", "]", "}" },
    enlarge_triggers = { "sum", "integral", "frac", "product", "union.big", "sect.big" }, keys = {},
  },
  math = {
    enabled = false, reveal = "line", reveal_delay = 0, symbols = {},
    extended = false, brackets = false, highlight = false, dollars = false,
    popup = false, popup_above = true, popup_cursor = "▶", popup_highlight = true, clickable = false,
  },
  preview = { enabled = true, backend = "browser", update = "on_type", delay = 500, autostart = false },
  mappings = { enabled = true, prefix = "<localleader>t" },
  lsp = { enabled = true },
  compile = { enabled = true },
  project = { enabled = true },
  citations = { enabled = true, files = {} },
  navigation = { enabled = true },
  integrations = { enabled = true },
  statusline = { enabled = true },
}

local builtins = {
  default = {},
  lecture = { snippets = { auto = true }, math = { enabled = true } },
  suite = {
    snippets = { auto = true, tab = true, visual_keys = true, packs = { "math", "greek", "calculus", "suite" } },
    editing = { enabled = true },
    math = { enabled = true, extended = true, brackets = true, highlight = true, dollars = true, popup = true },
  },
}

local valid_values = {
  ["math.reveal"] = { "line", "buffer", "source", "cursor" },
  ["preview.update"] = { "manual", "on_save", "on_type" },
  ["snippets.engine"] = { "native", "luasnip" },
  ["snippets.debug"] = { "off", "info", "verbose" },
}
local editing_actions = {
  "expand", "next", "prev", "delete", "fraction", "inner", "row", "cell",
  "exit", "forward", "backward", "open_row", "close",
}
local pickers = { "auto", "native", "snacks", "telescope", "fzf-lua" }

local profiles = builtins
local user_profiles = {}
local overrides = {}
local current
local selected_profile
local toggles = {}
local buffers = {}
local warned_profiles = {}

local function nonempty_string(value)
  return type(value) == "string" and value:find("%S") ~= nil
end

local function profile_name(value)
  return nonempty_string(value) and not value:find("%s")
end

local function nonnegative_integer(value)
  return type(value) == "number" and value >= 0 and value % 1 == 0
end

local function list(value, path, predicate, expected)
  assert(vim.islist(value), path .. " must be a list of " .. expected)
  for index, item in ipairs(value) do
    assert(predicate(item), path .. "[" .. index .. "] must be " .. expected)
  end
end

local function macro(value)
  if nonempty_string(value) then return true end
  if type(value) ~= "table" or not nonempty_string(value.name) then return false end
  for key in pairs(value) do
    if key ~= "name" and key ~= "arguments" then return false end
  end
  return value.arguments == nil
    or (vim.islist(value.arguments) and vim.iter(value.arguments):all(nonnegative_integer))
end

local function variable_name(key)
  return type(key) == "string" and (key:match("^[%a_][%w_]*$") or key:match("^%${[%a_][%w_]*}$"))
end

local maps = {
  ["snippets.variables"] = function(key, value) return variable_name(key) and type(value) == "string" end,
  ["math.symbols"] = function(key, value) return nonempty_string(key) and (value == false or nonempty_string(value)) end,
  ["editing.keys"] = function(key, value)
    return vim.tbl_contains(editing_actions, key)
      and (value == "" or require("typst.snippet_keys").normalize(value))
  end,
}

local allow_empty = {
  ["snippets.word_delimiters"] = true, ["editing.fraction_breaks"] = true, ["math.popup_cursor"] = true,
}

local function validate_sections(sections, path)
  assert(type(sections) == "table", path .. " must be a table")
  for section, options in pairs(sections) do
    local section_path = path .. "." .. tostring(section)
    local schema = defaults[section]
    assert(schema, "unknown option " .. section_path)
    assert(type(options) == "table", section_path .. " must be a table")
    for key, value in pairs(options) do
      local field = section .. "." .. tostring(key)
      local option_path = path .. "." .. field
      assert(schema[key] ~= nil, "unknown option " .. option_path)
      local choices = valid_values[field]
      if choices then
        assert(vim.tbl_contains(choices, value), option_path .. " must be one of " .. table.concat(choices, ", "))
      elseif maps[field] then
        assert(type(value) == "table", option_path .. " must be a map")
        for map_key, item in pairs(value) do
          assert(maps[field](map_key, item), "invalid " .. option_path .. "." .. tostring(map_key))
        end
      elseif field == "snippets.definitions" then
        list(value, option_path, function(item) return type(item) == "table" end, "snippet definitions")
      elseif field == "snippets.text_macros" or field == "snippets.restricted_macros" then
        list(value, option_path, macro, "macro names or scopes with zero-based argument indices")
      elseif type(schema[key]) == "table" then
        list(value, option_path, nonempty_string, "non-empty strings")
      elseif type(schema[key]) == "string" then
        if allow_empty[field] then
          assert(type(value) == "string", option_path .. " must be a string")
        else
          assert(nonempty_string(value), option_path .. " must be a non-empty string")
        end
      elseif type(schema[key]) == "number" then
        assert(nonnegative_integer(value), option_path .. " must be a non-negative integer")
        if field == "snippets.recursion" then assert(value <= 16, option_path .. " must be at most 16") end
      else
        assert(type(value) == "boolean", option_path .. " must be a boolean")
      end
    end
  end
end

local function merge(...)
  local result = {}
  for _, layer in ipairs({ ... }) do
    for section, options in pairs(layer) do
      if type(options) == "table" then
        local target = result[section] or {}
        for key, value in pairs(options) do
          local field = section .. "." .. key
          if maps[field] then
            target[key] = vim.tbl_extend("force", target[key] or {}, value)
          else
            target[key] = value
          end
        end
        result[section] = target
      else
        result[section] = options
      end
    end
  end
  return result
end

local function resolve(name, definitions, explicit, project, runtime)
  assert(profile_name(name), "typst.profile must be a non-empty name without whitespace")
  assert(definitions[name], "unknown typst profile " .. name)
  local suite, custom = {}, {}
  if runtime and runtime.suite then
    suite = { snippets = definitions.suite.snippets, editing = definitions.suite.editing }
    custom = user_profiles[name] or {}
  end
  local resolved = vim.deepcopy(merge(defaults, { picker = "auto" }, definitions[name], suite, custom,
    project or {}, explicit, { profile = name }))
  if runtime then
    if runtime.suite == false then
      resolved.editing.enabled = false
      resolved.snippets.auto, resolved.snippets.tab, resolved.snippets.visual_keys = false, false, false
      resolved.snippets.packs = vim.tbl_filter(function(pack) return pack ~= "suite" end, resolved.snippets.packs)
    end
    if runtime.auto ~= nil then resolved.snippets.auto = runtime.auto end
    if runtime.math ~= nil then resolved.math.enabled = runtime.math end
  end
  return resolved
end

local function validate_definitions(opts, path)
  local snippets = opts.snippets
  if #snippets.definitions == 0 then return end
  local engine = require("typst.snippets")
  local function depends_on_file(trigger)
    if type(trigger) ~= "string" or #snippets.variable_files == 0 then return false end
    for name in trigger:gmatch("%$%{([%a_][%w_]*)}") do
      if snippets.variables[name] == nil and snippets.variables["${" .. name .. "}"] == nil then return true end
    end
    return false
  end
  for index, definition in ipairs(snippets.definitions) do
    if not depends_on_file(definition.trigger) and not depends_on_file(definition.triggerAfter) then
      local ok, err = pcall(engine._prepare, definition, snippets.variables)
      assert(ok, ("%s.snippets.definitions[%d]: %s"):format(path, index, tostring(err)))
    end
  end
end

current = resolve("default", profiles, overrides)

function M.setup(opts)
  if opts == nil then
    opts = {}
  end
  assert(type(opts) == "table", "typst options must be a table")

  local explicit = {}
  for key, value in pairs(opts) do
    if key ~= "profile" and key ~= "profiles" and key ~= "picker" then
      explicit[key] = value
    end
  end
  validate_sections(explicit, "typst")
  if opts.picker ~= nil then
    assert(vim.tbl_contains(pickers, opts.picker), "typst.picker must be one of " .. table.concat(pickers, ", "))
    explicit.picker = opts.picker
  end

  local definitions = builtins
  if opts.profiles ~= nil then
    assert(type(opts.profiles) == "table", "typst.profiles must be a table")
    for name, sections in pairs(opts.profiles) do
      assert(profile_name(name), "typst.profiles keys must be non-empty names without whitespace")
      validate_sections(sections, "typst.profiles." .. name)
    end
    definitions = vim.tbl_extend("force", builtins, {})
    for name, sections in pairs(opts.profiles) do
      definitions[name] = vim.deepcopy(merge(builtins[name] or {}, sections))
    end
  end

  local name = opts.profile
  if name == nil then
    name = "default"
  end
  local resolved = resolve(name, definitions, explicit)
  validate_definitions(resolved, "typst")
  profiles, overrides, current = definitions, vim.deepcopy(explicit), resolved
  user_profiles = vim.deepcopy(opts.profiles or {})
  selected_profile = opts.profile
  toggles, buffers, warned_profiles = {}, {}, {}
  return current
end

function M.get(buf)
  buf = (buf == nil or buf == 0) and vim.api.nvim_get_current_buf() or buf
  local options = current.project.enabled and require("typst.project").options(buf)
  local runtime = toggles[buf]
  if (not options or not next(options)) and not runtime then
    return current
  end
  local cached = buffers[buf]
  if cached and cached.options == options then
    return cached.config
  end
  local settings = {}
  local name = current.profile
  if options then
    settings.preview = options.preview
    if options.bibliography then
      settings.citations = { files = options.bibliography.files }
    end
    local selected = options.editing and options.editing.profile
    if selected and not selected_profile and profiles[selected] then
      name = selected
    elseif selected and not selected_profile and not warned_profiles[selected] then
      warned_profiles[selected] = true
      vim.notify("Unknown Typst project profile " .. selected, vim.log.levels.WARN)
    end
  end
  local resolved = resolve(name, profiles, overrides, settings, runtime)
  buffers[buf] = { options = options, config = resolved }
  return resolved
end

function M.switch(name)
  local resolved = resolve(name, profiles, overrides)
  validate_definitions(resolved, "typst")
  current = resolved
  selected_profile = name
  buffers = {}
  return current
end

function M._project_enabled()
  return current.project.enabled
end

local function set(buf, field, enabled)
  buf = (buf == nil or buf == 0) and vim.api.nvim_get_current_buf() or buf
  local runtime = toggles[buf] or {}
  runtime[field] = enabled
  if field == "suite" then runtime.auto = nil end
  toggles[buf], buffers[buf] = runtime, nil
  return enabled
end

function M.toggle(buf)
  return set(buf, "auto", not M.get(buf).snippets.auto)
end

function M.suite_enabled(buf)
  local opts = M.get(buf)
  return opts.editing.enabled or (opts.snippets.enabled and vim.tbl_contains(opts.snippets.packs, "suite"))
end

function M.suite(buf, enabled)
  if enabled == nil then enabled = not M.suite_enabled(buf) end
  set(buf, "suite", enabled)
  return M.suite_enabled(buf)
end

function M.toggle_math(buf)
  return set(buf, "math", not M.get(buf).math.enabled)
end

vim.api.nvim_create_autocmd("BufWipeout", {
  callback = function(event)
    buffers[event.buf], toggles[event.buf] = nil, nil
  end,
})

function M.names()
  local names = vim.tbl_keys(profiles)
  table.sort(names)
  return names
end

return M
