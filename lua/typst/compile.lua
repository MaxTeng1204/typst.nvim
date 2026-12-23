local M = {}
local api = vim.api
local uv = vim.uv
local paths = require("typst.paths")
local jobs = {}
local buffers = {}
local pending = {}
local sequence = 0

local function buffer(buf)
  return buf and buf ~= 0 and buf or api.nvim_get_current_buf()
end

local function notify(message, level)
  vim.notify(message, level or vim.log.levels.ERROR, { title = "Typst" })
end

local function event(name, data)
  api.nvim_exec_autocmds("User", { pattern = name, data = data, modeline = false })
end

local function tinymist_client(buf)
  return vim.lsp.get_clients({ bufnr = buf, name = "tinymist" })[1]
end

function M._tinymist_command(buf)
  local client = tinymist_client(buf)
  local cmd = client and client.config.cmd
  if type(cmd) == "table" and type(cmd[1]) == "string" and vim.fn.executable(cmd[1]) == 1 then
    return vim.deepcopy(cmd)
  end
  local executable = require("typst.health")._tinymist_executable()
  if executable then
    return { executable }
  end
end

M._inside = paths.inside

local function source_buffers(root)
  local result = {}
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "" then
      local path = api.nvim_buf_get_name(buf)
      if vim.endswith(path, ".typ") and M._inside(path, root) then
        result[path] = buf
      end
    end
  end
  return result
end

-- An independent RPC session keeps export output and preview refresh settings local.
function M._start_tinymist(buf, root, overrides, callbacks)
  local cmd = M._tinymist_command(buf)
  if not cmd then
    return nil, "Tinymist is required for this action."
  end
  local client = tinymist_client(buf)
  local settings = client and client.settings or {}
  settings = vim.tbl_deep_extend("force", {}, settings.tinymist or settings,
    client and client.config.init_options or {}, overrides)
  local rpc
  local session = {}
  local opened = {}
  local closing = false

  function session.stop()
    if not closing then
      closing = true
      rpc.terminate()
    end
  end

  function session.refresh(include_unsaved, keep_open)
    local active = {}
    for path, source in pairs(source_buffers(root)) do
      if include_unsaved or not vim.bo[source].modified then
        if keep_open or vim.bo[source].modified then
          local version = api.nvim_buf_get_changedtick(source)
          local uri = vim.uri_from_fname(path)
          active[path] = true
          if opened[path] ~= version then
            local source_text = table.concat(api.nvim_buf_get_lines(source, 0, -1, false), "\n")
            if vim.bo[source].endofline then
              source_text = source_text .. "\n"
            end
            if opened[path] then
              rpc.notify("textDocument/didChange", {
                textDocument = { uri = uri, version = version },
                contentChanges = { { text = source_text } },
              })
            else
              rpc.notify("textDocument/didOpen", {
                textDocument = { uri = uri, languageId = "typst", version = version, text = source_text },
              })
            end
            opened[path] = version
          end
        end
      elseif keep_open and opened[path] then
        active[path] = true
      end
    end
    for path in pairs(opened) do
      if not active[path] then
        rpc.notify("textDocument/didClose", { textDocument = { uri = vim.uri_from_fname(path) } })
        opened[path] = nil
      end
    end
  end

  function session.command(command, args, handler)
    local sent = rpc.request("workspace/executeCommand", {
      command = "tinymist." .. command,
      arguments = args,
    }, vim.schedule_wrap(function(err, result)
      if not closing then
        handler(err and err.message, result)
      end
    end))
    if not sent and not closing then
      handler("Could not send request to Tinymist.")
    end
  end

  local ok, transport = pcall(vim.lsp.rpc.start, cmd, {
    notification = vim.schedule_wrap(function(method, params)
      if not closing and callbacks.notification then
        callbacks.notification(method, params)
      end
    end),
    server_request = function(method, params)
      if method == "window/showDocument" then
        local success = not closing and callbacks.show_document and callbacks.show_document(params)
        return { success = success or false }
      end
      if method == "workspace/configuration" then
        return vim.tbl_map(function()
          return settings
        end, params.items)
      end
      return vim.NIL
    end,
    on_exit = vim.schedule_wrap(function(code)
      local expected = closing
      closing = true
      callbacks.exit(not expected and ("Tinymist exited with code " .. code .. ".") or nil)
    end),
  }, { cwd = root, env = client and client.config.cmd_env })
  if not ok or not transport then
    return nil, tostring(transport or "Could not start Tinymist.")
  end
  rpc = transport
  local sent = rpc.request("initialize", {
    processId = vim.fn.getpid(),
    rootUri = vim.uri_from_fname(root),
    workspaceFolders = { { uri = vim.uri_from_fname(root), name = vim.fs.basename(root) } },
    capabilities = { general = { positionEncodings = { "utf-8" } } },
    initializationOptions = settings,
  }, vim.schedule_wrap(function(err, result)
    if closing then
      return
    end
    if err then
      callbacks.ready(nil, err.message)
      return
    end
    session.encoding = result.capabilities.positionEncoding or "utf-16"
    rpc.notify("initialized", vim.empty_dict())
    callbacks.ready(session)
  end))
  if not sent then
    session.stop()
    return nil, "Could not initialize Tinymist."
  end
  return session
end

local function diagnostic_target(job, path, diagnostic, encoding)
  if not M._inside(path, job.root) then
    return
  end
  local buf = paths.buffer(path)
  if buf >= 0 and api.nvim_buf_is_loaded(buf) then
    if encoding and encoding ~= "utf-8" then
      local row = diagnostic.lnum
      local line = api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
      if not line then return end
      diagnostic.col = vim.str_byteindex(line, encoding, diagnostic.col, false)
    end
    job.diagnostics[buf] = job.diagnostics[buf] or {}
    table.insert(job.diagnostics[buf], diagnostic)
  end
end

local function cli_diagnostics(job, stderr)
  local severity, message
  for line in stderr:gmatch("[^\r\n]+") do
    local path, row, col, kind, description = line:match("^(.+):(%d+):(%d+): (%a+): (.+)$")
    if not path then
      kind, description = line:match("^(%a+): (.+)$")
      if kind then
        severity, message = kind, description
      end
      path, row, col = line:match("^%s*┌─ (.+):(%d+):(%d+)%s*$")
      kind, description = severity, message
    end
    if path and (kind == "error" or kind == "warning") then
      if not path:match("^[/\\]") and not path:match("^%a:") then
        path = vim.fs.joinpath(job.root, path)
      end
      path = vim.fs.normalize(path)
      diagnostic_target(job, path, {
        lnum = tonumber(row) - 1,
        -- Typst CLI locations use one-based lines and zero-based character offsets.
        col = tonumber(col),
        severity = kind == "error" and vim.diagnostic.severity.ERROR or vim.diagnostic.severity.WARN,
        message = description,
        source = "Typst",
      }, "utf-32")
    end
  end
end

local function publish(job)
  vim.diagnostic.reset(job.namespace)
  for buf, diagnostics in pairs(job.diagnostics) do
    if api.nvim_buf_is_loaded(buf) then
      vim.diagnostic.set(job.namespace, buf, diagnostics)
    end
  end
end

local function run(argv, opts, callback)
  local ok, process = pcall(vim.system, argv, opts, vim.schedule_wrap(callback))
  if ok then
    return process
  end
  return nil, tostring(process)
end

local function read_pages(job, path, sequence_number)
  if vim.fn.executable("pdfinfo") == 1 then
    run({ "pdfinfo", path }, { text = true, timeout = 5000 }, function(result)
      if result.code == 0 and job.sequence == sequence_number then
        job.pages = tonumber((result.stdout or ""):match("Pages:%s*(%d+)"))
      end
    end)
  end
end

local function output_path(entry, root, output)
  if not paths.inside(entry, root) then
    return nil, "The Typst entry is outside the project root."
  end
  if not output then
    return entry:gsub("%.typ$", "") .. ".pdf"
  end
  local relative = entry:sub(#root:gsub("/$", "") + 2)
  return vim.fs.joinpath(output, relative:gsub("%.typ$", "") .. ".pdf")
end

local function prune(job)
  if not job or job.cancel or jobs[job.path] ~= job then
    return
  end
  for _, associated in pairs(buffers) do
    if job == associated then
      return
    end
  end
  jobs[job.path] = nil
end

function M._pdf(buf, entry, opts, callback)
  local project = require("typst.project")
  entry = vim.fs.normalize(entry, { expand_env = false })
  local root = vim.fs.normalize(opts.root or project.get_root(buf) or vim.fs.dirname(entry), { expand_env = false })
  local options = project.options(buf) or {}
  local output = (options.project or {}).output
  output = output and vim.fs.normalize(output, { expand_env = false })
  local path, path_error = output_path(entry, root, output)
  if not path then
    if not opts.quiet then notify(path_error) end
    event("TypstCompileFinished", { buf = buf, entry = entry, success = false, error = path_error })
    callback(nil, path_error)
    return
  end
  local dir = vim.fs.dirname(path)
  local job = jobs[path]
  local config = require("typst.config").get(buf).compile
  if not job then
    job = { path = path, namespace = api.nvim_create_namespace("typst.compile:" .. path) }
    jobs[path] = job
  end
  local previous = buffers[buf]
  buffers[buf] = job
  if previous ~= job then prune(previous) end
  if job.sequence and opts.sequence < job.sequence then
    return
  end
  if job.cancel then
    job.cancel()
  end
  local sequence_number = opts.sequence
  job.sequence = sequence_number
  job.root = root
  job.diagnostics = {}
  job.status = "compiling"
  local staging, temp, stop, deadline, finished, cancelled

  local function stop_deadline()
    if deadline and not deadline:is_closing() then
      deadline:stop()
      deadline:close()
    end
  end

  local function cleanup()
    if staging then
      uv.fs_unlink(temp)
      if uv.fs_rmdir(staging) or not uv.fs_stat(staging) then
        staging = nil
      end
    end
  end

  local function finish(err)
    if finished or cancelled then
      cleanup()
      return
    end
    finished = true
    stop_deadline()
    job.cancel = nil
    if not err then
      local renamed, rename_error = uv.fs_rename(temp, path)
      if not renamed then
        err = "Could not replace the PDF: " .. tostring(rename_error)
      end
    end
    cleanup()
    job.status = err and "error" or "success"
    if not err then
      job.pages = nil
      read_pages(job, path, sequence_number)
    end
    publish(job)
    prune(job)
    if err and not opts.quiet then
      local summary = err:match("^([^\n]*\n[^\n]*\n[^\n]*\n[^\n]*)\n.")
      notify(summary and summary .. "\n… See diagnostics for details." or err)
    end
    event("TypstCompileFinished", { buf = buf, entry = entry, path = path, success = not err, error = err })
    callback(not err and path or nil, err)
  end

  local function cancel()
    if finished or cancelled then
      return
    end
    cancelled = true
    stop_deadline()
    job.cancel = nil
    job.status = "idle"
    if stop then
      stop()
    end
    cleanup()
    prune(job)
  end

  job.cancel = cancel
  event("TypstCompileStarted", { buf = buf, entry = entry, path = path })
  if cancelled then
    return cancel
  elseif config and config.enabled == false then
    finish("Typst compilation is disabled.")
    return cancel
  end

  -- A derived subdirectory must point to its own location inside the output tree.
  local parent = dir
  while output and parent and parent ~= output and paths.inside(parent, output) do
    local info = uv.fs_lstat(parent)
    if info and info.type == "link" then
      finish("The Typst output subdirectory is a symbolic link: " .. parent)
      return cancel
    end
    parent = vim.fs.dirname(parent)
  end

  local modified = false
  if opts.unsaved ~= false then
    for _, source in pairs(source_buffers(root)) do
      if vim.bo[source].modified then
        modified = true
        break
      end
    end
  end
  local command = M._tinymist_command(buf)
  local use_lsp = (modified or tinymist_client(buf)) and command
  if modified and not command then
    finish("Save the Typst buffers before compiling, or install Tinymist to compile unsaved edits.")
    return cancel
  end
  if not command and vim.fn.executable("typst") == 0 then
    finish("Install Tinymist or the Typst CLI to compile a PDF.")
    return cancel
  end
  if not use_lsp and not uv.fs_stat(entry) then
    finish("Save the Typst entry before compiling with the command-line compiler.")
    return cancel
  end

  local made, mkdir_result = pcall(vim.fn.mkdir, dir, "p")
  if not made or vim.fn.isdirectory(dir) == 0 then
    finish("Could not create the Typst output directory: " .. tostring(mkdir_result))
    return cancel
  end
  staging = uv.fs_mkdtemp(vim.fs.joinpath(dir, ".typst-nvim-XXXXXX"))
  if not staging then
    finish("Could not create a staging directory for the PDF.")
    return cancel
  end
  temp = vim.fs.joinpath(staging, "document.pdf")

  if use_lsp then
    local encoding
    local state, err = M._start_tinymist(buf, root, {
      outputPath = temp:gsub("%.pdf$", ""),
      rootPath = root,
      exportPdf = "never",
    }, {
      ready = function(session, init_error)
        if not session then
          stop()
          finish(init_error or "Tinymist initialization failed.")
          return
        end
        encoding = session.encoding
        session.refresh(opts.unsaved ~= false, false)
        session.command("exportPdf", { entry }, function(export_error, result)
          if cancelled then
            return
          end
          stop()
          if export_error or type(result) ~= "table" or not uv.fs_stat(temp) then
            finish(export_error or "Tinymist did not produce a PDF.")
          else
            finish()
          end
        end)
      end,
      notification = function(method, params)
        if method == "textDocument/publishDiagnostics" and params.uri:match("^file:") then
          local file = vim.uri_to_fname(params.uri)
          local source = paths.buffer(file)
          if source >= 0 then job.diagnostics[source] = nil end
          for _, item in ipairs(params.diagnostics) do
            diagnostic_target(job, file, {
              lnum = item.range.start.line,
              col = item.range.start.character,
              message = item.message,
              severity = item.severity,
              source = "Typst",
            }, encoding)
          end
        end
      end,
      exit = function(exit_error)
        finish(exit_error)
      end,
    })
    if not state then
      finish(err)
    else
      stop = state.stop
      deadline = vim.defer_fn(function()
        if not finished and not cancelled then
          stop()
          finish("Tinymist compilation timed out.")
        end
      end, 30000)
    end
  else
    local argv = command and { command[1], "compile" } or { "typst", "compile", "--diagnostic-format", "short" }
    vim.list_extend(argv, { "--root", root, entry, temp })
    local process, err = run(argv, { cwd = root, text = true, timeout = 30000 }, function(result)
      local stderr = result.stderr or ""
      if not cancelled then
        cli_diagnostics(job, stderr)
      end
      finish(result.code ~= 0 and (vim.trim(stderr) ~= "" and vim.trim(stderr) or "Typst compilation failed.") or nil)
    end)
    if process then
      stop = function()
        pcall(process.kill, process, 15)
      end
    else
      finish(err)
    end
  end
  return cancel
end

function M._sequence()
  sequence = sequence + 1
  return sequence
end

function M.pdf(buf, callback)
  if type(buf) == "function" then
    callback, buf = buf, nil
  end
  buf = buffer(buf)
  local token = M._sequence()
  pending[buf] = token
  require("typst.project").entry(buf, function(entry)
    if pending[buf] ~= token then
      return
    end
    pending[buf] = nil
    if not entry or not api.nvim_buf_is_valid(buf) then
      return
    end
    M._pdf(buf, entry, { sequence = token }, function(path)
      if path and callback then
        callback(path)
      end
    end)
  end)
end

function M.status(buf)
  buf = buffer(buf)
  return (buffers[buf] and buffers[buf].status) or "idle"
end

function M.pages(buf)
  local job = buffers[buffer(buf)]
  return job and job.pages
end

api.nvim_create_autocmd("BufWipeout", {
  callback = function(args)
    local job = buffers[args.buf]
    buffers[args.buf] = nil
    pending[args.buf] = nil
    prune(job)
  end,
})

api.nvim_create_autocmd("VimLeavePre", {
  callback = function()
    for _, job in pairs(jobs) do
      if job.cancel then
        job.cancel()
      end
    end
  end,
})

return M
