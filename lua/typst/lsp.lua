local M = {}
local api, lsp = vim.api, vim.lsp
local config = require("typst.config")
local project = require("typst.project")
local managed, owned, pins, syncing = {}, {}, {}, {}
local pin_command = "tinymist.pinMain"

local function tinymist(buf)
  return lsp.get_clients({ bufnr = buf, name = "tinymist" })
end

local function root(client)
  local dir = client.root_dir or client.config.root_dir
  return type(dir) == "string" and (vim.uv.fs_realpath(dir) or vim.fs.normalize(dir)) or nil
end

local function send_pin(client, buf, state)
  if state.pending or state.desired == state.applied then
    return
  end
  local target = state.desired
  state.pending = true
  local sent = client:request("workspace/executeCommand", {
    command = pin_command,
    arguments = { target },
  }, function(err)
    state.pending = false
    if err then
      vim.notify("Tinymist could not set the Typst entry: " .. (err.message or tostring(err)), vim.log.levels.WARN)
    else
      state.applied = target
    end
    if state.desired ~= target and pins[client.id] == state then
      send_pin(client, state.buf, state)
    end
  end, buf)
  if not sent then
    state.pending = false
  end
end

local function set_pin(client, buf, path)
  local commands = (client.server_capabilities.executeCommandProvider or {}).commands or {}
  if not vim.tbl_contains(commands, pin_command) or not path and not pins[client.id] then
    return
  end
  local state = pins[client.id] or { applied = vim.NIL }
  pins[client.id] = state
  state.desired, state.buf = path or vim.NIL, buf
  send_pin(client, buf, state)
end

local function same_project(client, expected_root)
  if root(client) ~= expected_root then
    return false
  end
  for buf in pairs(client.attached_buffers) do
    if api.nvim_buf_is_valid(buf) and project.get_root(buf) ~= expected_root then
      return false
    end
  end
  return true
end

local function sync(buf, client)
  local expected_root = project.get_root(buf)
  local token = {}
  syncing[client.id] = token
  if not same_project(client, expected_root) then
    set_pin(client, buf)
    return
  end
  project._entry(buf, function(path, source)
    if syncing[client.id] ~= token or not managed[buf] or not same_project(client, expected_root) then
      return
    end
    if source == "standalone" or source == "tinymist" then
      set_pin(client, buf)
    else
      set_pin(client, buf, path)
    end
  end, false)
end

project._on_change(function(buf)
  local expected_root = buf and project.get_root(buf)
  local visited = {}
  for attached in pairs(managed) do
    if api.nvim_buf_is_valid(attached) and (not expected_root or project.get_root(attached) == expected_root) then
      for _, client in ipairs(tinymist(attached)) do
        if not visited[client.id] then
          visited[client.id] = true
          sync(attached, client)
        end
      end
    end
  end
end)

function M.attach(buf)
  buf = (buf == nil or buf == 0) and api.nvim_get_current_buf() or buf
  if not api.nvim_buf_is_loaded(buf) or vim.bo[buf].buftype ~= "" or vim.bo[buf].filetype ~= "typst"
    or not config.get(buf).lsp.enabled then
    return
  end

  local previous = managed[buf]
  managed[buf] = previous or {}
  local existing = tinymist(buf)[1]
  if existing then
    sync(buf, existing)
    return existing.id
  end
  if previous and previous.client then
    return previous.client
  end
  local enabled = lsp.is_enabled and lsp.is_enabled("tinymist")
    or lsp._enabled_configs and lsp._enabled_configs.tinymist ~= nil
  if enabled then
    return
  end

  local configured = lsp.config.tinymist
  local options = configured and vim.deepcopy(configured) or { settings = { formatterMode = "typstyle" } }
  if not options.cmd then
    local bin = require("typst.health")._tinymist_executable()
    if not bin then
      return
    end
    options.cmd = { bin }
  end
  options.name = "tinymist"
  local attachment = managed[buf]
  local function start(dir)
    if managed[buf] ~= attachment or not api.nvim_buf_is_loaded(buf) then
      return
    end
    local known = {}
    for _, client in ipairs(lsp.get_clients({ name = "tinymist" })) do
      known[client.id] = true
    end
    options.root_dir = dir
    if dir and not options.cmd_cwd then
      local parent = dir
      while vim.fn.isdirectory(parent) == 0 do
        local next_parent = vim.fs.dirname(parent)
        if not next_parent or next_parent == parent then
          parent = vim.fn.getcwd()
          break
        end
        parent = next_parent
      end
      options.cmd_cwd = parent
    end
    local id = lsp.start(options, {
      bufnr = buf,
      reuse_client = function(client)
        local requested_root = dir and (vim.uv.fs_realpath(dir) or vim.fs.normalize(dir))
        return client.name == "tinymist" and root(client) == requested_root
      end,
    })
    if id then
      managed[buf].client = id
      if not known[id] then
        owned[id] = true
      end
    end
    return id
  end
  if type(options.root_dir) == "function" then
    options.root_dir(buf, start)
    return attachment.client
  end
  return start(options.root_dir or project.get_root(buf))
end

function M.detach(buf)
  buf = (buf == nil or buf == 0) and api.nvim_get_current_buf() or buf
  local state = managed[buf]
  if not state then
    return
  end
  local clients = tinymist(buf)
  managed[buf] = nil
  for _, client in ipairs(clients) do
    local replacement
    for other in pairs(client.attached_buffers) do
      if managed[other] then
        replacement = other
        break
      end
    end
    if replacement then
      sync(replacement, client)
    else
      syncing[client.id] = nil
      set_pin(client, buf)
    end
  end
  local id = state.client
  local client = id and lsp.get_client_by_id(id)
  if client then
    if lsp.buf_is_attached(buf, id) then
      lsp.buf_detach_client(buf, id)
    end
    if owned[id] and not next(client.attached_buffers) then
      owned[id], pins[id], syncing[id] = nil, nil, nil
      client:stop()
    end
  end
end

function M.format()
  local buf = api.nvim_get_current_buf()
  local capable = lsp.get_clients({ bufnr = buf, name = "tinymist", method = "textDocument/formatting" })
  if #capable == 0 then
    vim.notify("Typst formatting requires a Tinymist client with formatting enabled", vim.log.levels.WARN)
    return
  end
  lsp.buf.format({ bufnr = buf, id = capable[1].id, async = true })
end

local group = api.nvim_create_augroup("TypstTinymist", { clear = true })
api.nvim_create_autocmd("LspAttach", {
  group = group,
  callback = function(event)
    local client = lsp.get_client_by_id(event.data.client_id)
    if client and client.name == "tinymist" then
      vim.schedule(function()
        if managed[event.buf] and lsp.buf_is_attached(event.buf, client.id) then
          sync(event.buf, client)
        end
      end)
    end
  end,
})
api.nvim_create_autocmd("BufWipeout", {
  group = group,
  callback = function(event)
    M.detach(event.buf)
  end,
})

return M
