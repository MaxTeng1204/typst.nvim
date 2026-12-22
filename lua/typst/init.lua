local api = vim.api
local config = require("typst.config")
local exports = {
  config = true, snippets = true, math = true, context = true, editing = true, lsp = true,
  project = true, compile = true, preview = true, statusline = true, citations = true,
  commands = true, navigation = true, integrations = true, picker = true,
}
local M = setmetatable({}, {
  __index = function(self, key)
    if not exports[key] then return end
    local module = require("typst." .. key)
    rawset(self, key, module)
    return module
  end,
})

local attached = {}
local group = api.nvim_create_augroup("TypstBuffers", {})
local modules = { "lsp", "citations", "snippets", "math", "statusline" }

local function editing_keys(buf, opts)
  if opts.editing and opts.editing.enabled and not opts.snippets.enabled then
    require("typst.snippet_keys").attach(buf, {}, opts.snippets)
  end
end

local function detach_editing_keys(buf, opts)
  if opts.editing and opts.editing.enabled and not opts.snippets.enabled then
    require("typst.snippet_keys").detach(buf)
  end
end

local function refresh(buf)
  local opts = config.get(buf)
  local previous = attached[buf] or {}
  attached[buf] = opts
  local keys_changed = not vim.deep_equal(previous.editing, opts.editing)
    or not vim.deep_equal(previous.mappings, opts.mappings)
  local snippets_changed = not vim.deep_equal(previous.snippets, opts.snippets)
  if keys_changed or snippets_changed then detach_editing_keys(buf, previous) end
  for _, name in ipairs(modules) do
    local old, new = previous[name], opts[name]
    if not vim.deep_equal(old, new) or (name == "statusline" and previous.profile ~= opts.profile) then
      if old and old.enabled then M[name].detach(buf) end
      if new.enabled then M[name].attach(buf) end
    elseif name == "snippets" and new.enabled and keys_changed then
      M.snippets.refresh_keys(buf)
    end
  end
  if keys_changed or snippets_changed then editing_keys(buf, opts) end
  M.commands.attach(buf, opts)
  if previous.preview and not vim.deep_equal(previous.preview, opts.preview) then
    M.preview.stop(buf)
  end
  if opts.preview.enabled and opts.preview.autostart and not vim.deep_equal(previous.preview, opts.preview) then
    vim.schedule(function()
      if attached[buf] == opts and api.nvim_buf_is_loaded(buf) then
        api.nvim_buf_call(buf, function() M.preview.start() end)
      end
    end)
  end
end

function M.detach(buf)
  local opts = attached[buf]
  if not opts then return end
  attached[buf] = nil
  api.nvim_clear_autocmds({ group = group, buffer = buf })
  if package.loaded["typst.preview"] then M.preview.stop(buf) end
  for _, name in ipairs(modules) do
    if opts[name].enabled then M[name].detach(buf) end
  end
  detach_editing_keys(buf, opts)
  M.commands.detach(buf)
end

function M.attach(buf)
  buf = buf and buf ~= 0 and buf or api.nvim_get_current_buf()
  if attached[buf] or vim.bo[buf].filetype ~= "typst" or vim.bo[buf].buftype ~= "" then return end
  api.nvim_create_autocmd({ "BufUnload", "FileType" }, {
    buffer = buf, group = group, callback = function(ev)
      if ev.event == "BufUnload" or vim.bo[buf].filetype ~= "typst" then M.detach(buf) end
    end,
  })
  refresh(buf)
end

local function reload(changed_only)
  for buf in pairs(attached) do
    if not changed_only or not vim.deep_equal(attached[buf], config.get(buf)) then
      api.nvim_buf_call(buf, function() refresh(buf) end)
    end
  end
end

api.nvim_create_autocmd("BufWritePost", {
  group = group,
  pattern = ".typst.nvim.toml",
  callback = function()
    -- Project discovery invalidates its cache in the same event.
    vim.schedule(function() reload(true) end)
  end,
})

function M.setup(opts)
  config.setup(opts)
  reload()
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "typst" and not attached[buf] then
      api.nvim_buf_call(buf, function() M.attach(buf) end)
    end
  end
end

function M.profile(name)
  if not name then return config.get().profile end
  config.switch(name)
  reload()
  api.nvim_exec_autocmds("User", { pattern = "TypstProfileChanged", data = { profile = name }, modeline = false })
end

function M.toggle()
  local buf = api.nvim_get_current_buf()
  config.toggle(buf)
  refresh(buf)
  return config.get(buf).snippets.auto
end

function M.toggle_suite(enabled)
  local buf = api.nvim_get_current_buf()
  local active = config.suite(buf, enabled)
  refresh(buf)
  return active
end

function M.toggle_math()
  local buf = api.nvim_get_current_buf()
  local active = config.toggle_math(buf)
  refresh(buf)
  return active
end

return M
