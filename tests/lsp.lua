local api, lsp = vim.api, vim.lsp
local config = require("typst.config")
local integration = require("typst.lsp")
local project = require("typst.project")
local original = {
  start = lsp.start,
  clients = lsp.get_clients,
  client = lsp.get_client_by_id,
  detach = lsp.buf_detach_client,
  attached = lsp.buf_is_attached,
  format = lsp.buf.format,
  enabled = lsp.is_enabled,
  native = lsp._enabled_configs.tinymist,
  notify = vim.notify,
  exepath = vim.fn.exepath,
}
local buf = api.nvim_create_buf(false, false)
api.nvim_buf_set_name(buf, "/typst-lsp-virtual/virtual-lsp-test.typ")
api.nvim_buf_call(buf, function()
  vim.cmd("noautocmd setlocal filetype=typst")
end)
local previous = api.nvim_get_current_buf()
api.nvim_set_current_buf(buf)
local starts, stops, detaches, formats = 0, 0, 0, 0
local requests = {}
local client = {
  id = 1001,
  name = "tinymist",
  server_capabilities = { executeCommandProvider = { commands = { "tinymist.pinMain" } } },
  config = { root_dir = project.get_root(buf) },
  attached_buffers = {},
  request = function(_, method, params, handler, target)
    assert(method == "workspace/executeCommand" and target == buf)
    requests[#requests + 1] = params.arguments[1]
    handler()
    return true
  end,
  stop = function()
    stops = stops + 1
  end,
}
local running = false
lsp.get_clients = function(filter)
  return (filter.bufnr and client.attached_buffers[filter.bufnr] or not filter.bufnr and running) and { client } or {}
end
lsp.get_client_by_id = function(id)
  return id == client.id and client or nil
end
lsp.start = function(options, target)
  assert(options.name == "tinymist" and target.bufnr == buf)
  assert(options.cmd[1] == "/bin/tinymist" and vim.fn.isdirectory(options.cmd_cwd) == 1)
  starts = starts + 1
  running = true
  client.attached_buffers[buf] = true
  return client.id
end
lsp.buf_is_attached = function(target, id)
  return id == client.id and client.attached_buffers[target] == true
end
lsp.buf_detach_client = function(target, id)
  assert(lsp.buf_is_attached(target, id), "attempted to detach a client already unloaded")
  detaches = detaches + 1
  client.attached_buffers[target] = nil
end
lsp.buf.format = function(opts)
  assert(opts.id == client.id and opts.bufnr == buf and opts.async)
  formats = formats + 1
end
vim.notify = function() end
vim.fn.exepath = function(path)
  return path == "tinymist" and "/bin/tinymist" or ""
end

local ok, err = pcall(function()
  config.setup({ project = { enabled = false } })
  lsp.is_enabled = nil
  lsp._enabled_configs.tinymist = {}
  assert(integration.attach(buf) == nil and starts == 0)
  integration.detach(buf)
  lsp._enabled_configs.tinymist = nil
  assert(integration.attach(buf) == client.id and starts == 1)
  assert(integration.attach(buf) == client.id and starts == 1)
  integration.format()
  assert(formats == 1)
  client.attached_buffers[buf] = nil
  integration.detach(buf)
  assert(detaches == 0 and stops == 1)

  config.setup()
  client.attached_buffers[buf] = true
  assert(integration.attach(buf) == client.id and starts == 1)
  assert(project.pin() == api.nvim_buf_get_name(buf))
  assert(requests[#requests] == api.nvim_buf_get_name(buf))
  project.unpin()
  assert(vim.wait(1000, function() return requests[#requests] == vim.NIL end))
  integration.detach(buf)
  assert(detaches == 0 and client.attached_buffers[buf])

  client.attached_buffers[buf] = nil
  running = false
  assert(integration.attach(buf) == client.id and starts == 2)
  integration.detach(buf)
  assert(detaches == 1 and stops == 2)
end)

lsp.start, lsp.get_clients, lsp.get_client_by_id = original.start, original.clients, original.client
lsp.buf_detach_client, lsp.buf_is_attached, lsp.buf.format = original.detach, original.attached, original.format
lsp.is_enabled, lsp._enabled_configs.tinymist, vim.notify = original.enabled, original.native, original.notify
vim.fn.exepath = original.exepath
api.nvim_set_current_buf(previous)
api.nvim_buf_delete(buf, { force = true })
config.setup()
assert(ok, err)
