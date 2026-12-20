local M = {}

local defaults = {
  snippets = { enabled = true, auto = false, packs = { "math", "greek", "calculus" }, engine = "native" },
  math = { enabled = false, reveal = "line" },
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
}

local valid_values = {
  ["math.reveal"] = { "line", "buffer", "source" },
  ["preview.update"] = { "manual", "on_save", "on_type" },
  ["snippets.engine"] = { "native", "luasnip" },
}
local pickers = { "auto", "native", "snacks", "telescope", "fzf-lua" }

local profiles = builtins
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
      elseif type(schema[key]) == "table" then
        assert(vim.islist(value), option_path .. " must be a list of strings")
        for index, item in ipairs(value) do
          assert(nonempty_string(item), option_path .. "[" .. index .. "] must be a non-empty string")
        end
      elseif type(schema[key]) == "string" then
        assert(nonempty_string(value), option_path .. " must be a non-empty string")
      elseif type(schema[key]) == "number" then
        assert(type(value) == "number" and value >= 0 and value % 1 == 0, option_path .. " must be a non-negative integer")
      else
        assert(type(value) == "boolean", option_path .. " must be a boolean")
      end
    end
  end
end

local function resolve(name, definitions, explicit, project)
  assert(profile_name(name), "typst.profile must be a non-empty name without whitespace")
  assert(definitions[name], "unknown typst profile " .. name)
  return vim.deepcopy(vim.tbl_deep_extend("force", defaults, { picker = "auto" }, definitions[name], project or {}, explicit, {
    profile = name,
  }))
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
    definitions = vim.deepcopy(vim.tbl_deep_extend("force", builtins, opts.profiles))
  end

  local name = opts.profile
  if name == nil then
    name = "default"
  end
  local resolved = resolve(name, definitions, explicit)
  profiles, overrides, current = definitions, vim.deepcopy(explicit), resolved
  selected_profile = opts.profile
  toggles, buffers, warned_profiles = {}, {}, {}
  return current
end

function M.get(buf)
  buf = (buf == nil or buf == 0) and vim.api.nvim_get_current_buf() or buf
  local options = current.project.enabled and require("typst.project").options(buf)
  local auto = toggles[buf]
  if (not options or not next(options)) and auto == nil then
    return current
  end
  local cached = buffers[buf]
  if cached and cached.options == options and cached.auto == auto then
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
  local resolved = resolve(name, profiles, overrides, settings)
  if auto ~= nil then
    resolved.snippets.auto = auto
  end
  buffers[buf] = { options = options, auto = auto, config = resolved }
  return resolved
end

function M.switch(name)
  current = resolve(name, profiles, overrides)
  selected_profile = name
  buffers = {}
  return current
end

function M._project_enabled()
  return current.project.enabled
end

function M.toggle(buf)
  buf = (buf == nil or buf == 0) and vim.api.nvim_get_current_buf() or buf
  local enabled = not M.get(buf).snippets.auto
  toggles[buf] = enabled
  return enabled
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
