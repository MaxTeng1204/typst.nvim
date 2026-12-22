local api = vim.api
local typst = require("typst")
local M = {}
local installed = {}

local function feature(enabled)
  return enabled and "enabled" or "disabled"
end

local function suite_status()
  local opts = typst.config.get()
  local message = {
    "Typst Suite " .. feature(typst.config.suite_enabled()),
    "structural editing " .. feature(opts.editing.enabled),
    "automatic snippets " .. feature(opts.snippets.enabled and opts.snippets.auto),
    "contextual Tab " .. feature(opts.mappings.enabled and opts.snippets.tab),
    "math display " .. feature(opts.math.enabled),
  }
  local ok, parser = pcall(vim.treesitter.language.add, "typst")
  if not ok or not parser then message[#message + 1] = "Typst parser unavailable" end
  local lines = { table.concat(message, ", ") }
  local keys = require("typst.snippet_keys")
  for _, mapping in ipairs(keys.status(0).skipped) do
    lines[#lines + 1] = ("%s (%s) skipped: %s"):format(mapping.key, mapping.mode, mapping.reason)
  end
  vim.notify(table.concat(lines, "\n"))
end

local function suite(action)
  if action == "status" then return suite_status() end
  local enabled
  if action ~= "toggle" then enabled = action == "enable" end
  vim.notify("Typst Suite " .. feature(typst.toggle_suite(enabled)))
end

local function math_action(action)
  if action == "toggle" then return vim.notify("Typst math display " .. feature(typst.toggle_math())) end
  return typst.editing[action]()
end

local commands = {
  profile = { run = function(name)
    if name then typst.profile(name) else vim.notify("Typst profile: " .. typst.profile()) end
  end },
  preview = { "preview", "start", { "start", "stop", "refresh", "sync" } },
  compile = { "compile", "pdf" },
  format = { "lsp", "format" },
  pin = { "project", "pin", "file" },
  unpin = { "project", "unpin" },
  snippets = { "snippets", "pick", { "pick", "toggle", "expand", "reload", "edit" } },
  suite = { "editing", "status", { "enable", "disable", "toggle", "status" }, action = suite },
  math = { "math", "toggle", { "toggle", "box", "select" }, action = math_action },
  citations = { "citations", "pick", { "pick", "info", "open" } },
  outline = { "navigation", "outline", { "file", "heading", "label", "equation", "table", "figure" } },
  reference = { "navigation", "outline" },
  select = { "navigation", "select" },
  template = { "integrations", "template" },
  package = { "integrations", "package" },
  figure = { "integrations", "figure", "file" },
  paste = { "integrations", "paste", "file" },
  draw = { "integrations", "draw", "file" },
}

local function run(name, arg)
  local spec = commands[name]
  if not spec then return vim.notify("Use :Typst followed by a subcommand. Press Tab for choices.") end
  if spec.run then return spec.run(arg) end
  local module, action, choices = unpack(spec)
  if not spec.action and not typst.config.get()[module].enabled then
    return vim.notify("Typst " .. module .. " is disabled", vim.log.levels.WARN)
  end
  if name == "reference" then return typst.navigation.outline("reference", arg) end
  if type(choices) == "table" and arg then
    local sub, rest = arg:match("^(%S+)%s*(.*)$")
    if not vim.tbl_contains(choices, sub) then error("Expected " .. table.concat(choices, ", "), 0) end
    if name == "outline" then return typst.navigation.outline(sub, rest) end
    action, arg = sub, rest ~= "" and rest or nil
    if arg and action ~= "start" then error("Unexpected argument: " .. arg, 0) end
  elseif choices == "file" and arg then
    arg = arg:gsub("\\ ", " ")
  elseif not choices and arg and name ~= "template" and name ~= "package" then
    error("Unexpected argument: " .. arg, 0)
  end
  if spec.action then return spec.action(action) end
  if name == "snippets" then
    if action == "toggle" then return vim.notify("Automatic snippets " .. feature(typst.toggle())) end
    if action == "edit" then return require("typst.snippet_files").edit() end
    return typst.snippets[action]()
  end
  return typst[module][action](arg)
end

local function complete(lead, line, cursor)
  local ok, parsed = pcall(api.nvim_parse_cmd, line:sub(1, cursor - #lead), {})
  if not ok then return {} end
  local name, action = unpack(parsed.args)
  local items
  if #parsed.args == 0 then
    items = vim.tbl_keys(commands)
  elseif name == "preview" and action == "start" and #parsed.args == 2 then
    items = { "browser", "skim", "zathura", "sumatra" }
  elseif #parsed.args ~= 1 then
    return {}
  elseif name == "profile" then
    items = typst.config.names()
  elseif name == "package" or name == "template" then
    items = { "online" }
  elseif commands[name] then
    items = commands[name][3]
  end
  if items == "file" then return vim.fn.getcompletion(lead, "file") end
  return vim.tbl_filter(function(item) return vim.startswith(item, lead) end, items or {})
end

local bindings = {
  { "s", "Snippets", "snippets" }, { "c", "Compile", "compile" },
  { "p", "Preview", "preview" }, { "o", "Outline", "outline" },
  { "b", "Citations", "citations" }, { "r", "Reference", "reference" },
}

function M.detach(buf)
  local state = installed[buf]
  if not state then return end
  installed[buf] = nil
  pcall(api.nvim_buf_del_user_command, buf, "Typst")
  api.nvim_buf_call(buf, function()
    for lhs, map in pairs(state) do
      if vim.deep_equal(map, vim.fn.maparg(lhs, "n", false, true)) then
        vim.keymap.del("n", lhs, { buffer = buf })
      end
    end
  end)
end

function M.attach(buf, opts)
  M.detach(buf)
  api.nvim_buf_call(buf, function()
    if vim.fn.exists(":Typst") == 2 then return end
    local state = {}
    installed[buf] = state
    api.nvim_buf_create_user_command(buf, "Typst", function(cmd)
      local name, arg = cmd.args:match("^(%S+)%s*(.*)$")
      local ok, err = pcall(run, name, arg ~= "" and arg or nil)
      if not ok then vim.notify(tostring(err), vim.log.levels.ERROR) end
    end, { nargs = "*", complete = complete, desc = "Typst actions" })
    local function map(lhs, rhs, desc)
      if vim.fn.mapcheck(lhs, "n") ~= "" then return end
      vim.keymap.set("n", lhs, rhs, { buffer = buf, silent = true, desc = desc })
      local mapping = vim.fn.maparg(lhs, "n", false, true)
      state[mapping.lhs] = mapping
    end
    for _, binding in ipairs(bindings) do
      local key, title, action = unpack(binding)
      if opts[commands[action][1]].enabled then
        local plug = "<Plug>(Typst" .. title .. ")"
        map(plug, "<Cmd>Typst " .. action .. "<CR>", "Typst: " .. title)
        if opts.mappings.enabled then map(opts.mappings.prefix .. key, plug, "Typst " .. title) end
      end
    end
  end)
end

return M
