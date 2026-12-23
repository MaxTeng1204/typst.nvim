local M = {}
local api = vim.api
local compile = require("typst.compile")
local project = require("typst.project")
local config = require("typst.config")
local paths = require("typst.paths")
local backends = {}
local sessions = {}
local pending = {}
local associated = {}
local resolving = {}
local group

local function buffer(buf)
  return buf and buf ~= 0 and buf or api.nvim_get_current_buf()
end

local function notify(message, level)
  vim.notify(message, level or vim.log.levels.WARN, { title = "Typst preview" })
end

local function emit(action, session)
  api.nvim_exec_autocmds("User", {
    pattern = "TypstPreview" .. action,
    modeline = false,
    data = { buf = session.buf, entry = session.entry, backend = session.name, path = session.path, url = session.url },
  })
end

local function active(session)
  return sessions[session.entry] == session
end

local function stop_timer(session)
  if session.timer and not session.timer:is_closing() then
    session.timer:stop()
    session.timer:close()
  end
  session.timer = nil
end

local function cancel_pdf(session)
  local cancel = session.cancel
  session.cancel = nil
  session.generation = nil
  session.finish_when_resolved = nil
  if cancel then
    cancel()
  end
end

local function stop(session, reason)
  if not active(session) then
    return
  end
  sessions[session.entry] = nil
  stop_timer(session)
  session.open_when_resolved = nil
  if session.startup and not session.startup:is_closing() then
    session.startup:stop()
    session.startup:close()
  end
  cancel_pdf(session)
  if session.rpc then
    session.rpc.stop()
  end
  if session.backend.stop and session.opened then
    local ok, err = pcall(session.backend.stop, session.handle)
    if not ok then
      notify(tostring(err))
    end
  end
  if not next(sessions) then
    api.nvim_del_augroup_by_id(group)
    group = nil
    associated = {}
    resolving = {}
  end
  if reason then
    notify(reason, vim.log.levels.ERROR)
  end
  emit("Stopped", session)
end

local function owned(buf)
  for _, session in pairs(sessions) do
    if session.buf == buf then
      return session
    end
  end
end

local function lookup(buf, callback, event)
  local entry = associated[buf]
  if entry ~= nil or not next(sessions) then
    if callback then callback(sessions[entry]) end
    return
  end
  local previous = resolving[buf]
  local request = previous or { events = {} }
  if callback then
    local index = event and request.events[event] or #request + 1
    request[index] = callback
    if event then request.events[event] = index end
  end
  if previous then return end
  resolving[buf] = request
  project._entry(buf, function(resolved)
    if resolving[buf] ~= request or not api.nvim_buf_is_loaded(buf) then return end
    resolving[buf] = nil
    associated[buf] = resolved or false
    for _, action in ipairs(request) do
      action(sessions[resolved])
    end
  end, false)
end

local function jump(session, path, line, character)
  if not active(session) or session.resolving or type(path) ~= "string" or type(line) ~= "number"
      or type(character) ~= "number" or line < 0 or character < 0
      or line % 1 ~= 0 or character % 1 ~= 0 or not compile._inside(path, session.root) then
    return
  end
  local resolved = vim.uv.fs_realpath(path)
  if resolved and not compile._inside(resolved, vim.uv.fs_realpath(session.root) or session.root) then
    return
  end
  local buf = paths.buffer(path)
  if buf == -1 then
    if not resolved or vim.fn.filereadable(path) == 0 then
      return
    end
    buf = vim.fn.bufadd(path)
  end
  local ok, err = pcall(function()
    vim.fn.bufload(buf)
    local win = api.nvim_win_is_valid(session.win) and session.win or api.nvim_get_current_win()
    api.nvim_win_set_buf(win, buf)
    api.nvim_set_current_win(win)
    local row = math.min(line + 1, api.nvim_buf_line_count(buf))
    local text = api.nvim_buf_get_lines(buf, row - 1, row, true)[1]
    local encoding = session.rpc and session.rpc.encoding or "utf-8"
    api.nvim_win_set_cursor(win, { row, vim.str_byteindex(text, encoding, character, false) })
  end)
  if not ok then
    notify(tostring(err))
  end
  return ok
end

local function refresh_pdf(session, quiet)
  cancel_pdf(session)
  local generation = compile._sequence()
  session.generation = generation
  local function present(path)
    if not path then
      if not session.opened then stop(session) end
      return
    end
    session.path = path
    if session.opened then
      if session.backend.update then
        local ok, err = pcall(session.backend.update, session.handle, path)
        if not ok then
          notify(tostring(err))
        end
      end
      emit("Updated", session)
      return
    end
    local ok, handle = pcall(session.backend.open, path, function(file, line, character)
      vim.schedule(function()
        jump(session, file, line, character)
      end)
    end, function(err)
      vim.schedule(function()
        if err then
          stop(session, err)
        end
      end)
    end)
    if not ok then
      stop(session, tostring(handle))
      return
    end
    session.handle = handle
    session.opened = true
    emit("Started", session)
  end
  local finished
  local cancel = compile._pdf(session.buf, session.entry, {
    root = session.root,
    sequence = generation,
    unsaved = session.unsaved and session.update ~= "on_save",
    quiet = quiet,
  }, function(path)
    finished = true
    if not active(session) or session.generation ~= generation then
      return
    end
    session.cancel = nil
    if session.resolving then
      session.finish_when_resolved = function() present(path) end
    else
      present(path)
    end
  end)
  if not finished then
    if active(session) and session.generation == generation then
      session.cancel = cancel
    elseif cancel then
      cancel()
    end
  end
end

local function refresh(session, quiet)
  stop_timer(session)
  if session.resolving or (session.name == "browser" and not session.opened) then
    session.needs_refresh = true
    return
  end
  session.needs_refresh = nil
  if session.name == "browser" then
    session.rpc.refresh(session.update ~= "on_save", true)
    emit("Updated", session)
  else
    refresh_pdf(session, quiet)
  end
end

local function start_browser(session)
  local rpc, err = compile._start_tinymist(session.buf, session.root, {
    exportPdf = "never",
    rootPath = session.root,
  }, {
    ready = function(connection, init_error)
      if not active(session) then
        return
      end
      if not connection then
        stop(session, init_error or "Could not initialize Tinymist.")
        return
      end
      connection.refresh(session.update ~= "on_save", true)
      connection.command("doStartPreview", { {
        "--data-plane-host=127.0.0.1:0",
        "--control-plane-host=127.0.0.1:0",
        "--no-open",
        "--refresh-style=on-type",
        "--task-id=typst-nvim",
        session.entry,
      } }, function(preview_error, result)
        if not active(session) then
          return
        end
        local port = type(result) == "table" and result.dataPlanePort
        if preview_error or type(port) ~= "number" or port % 1 ~= 0 or port < 1 or port > 65535 then
          stop(session, preview_error or "Tinymist did not return a local browser preview port.")
          return
        end
        if session.startup and not session.startup:is_closing() then
          session.startup:stop()
          session.startup:close()
        end
        local function open()
          local url = "http://127.0.0.1:" .. port
          local opened, handle, open_error = pcall(vim.ui.open, url)
          if not opened or not handle then
            stop(session, tostring(open_error or handle or "Could not open the preview URL."))
            return
          end
          session.url = url
          session.opened = true
          emit("Started", session)
          if active(session) and session.needs_refresh and not session.timer then
            refresh(session, true)
          end
        end
        if session.resolving then
          session.open_when_resolved = open
        else
          open()
        end
      end)
    end,
    show_document = function(params)
      if type(params) ~= "table" or params.external or type(params.uri) ~= "string"
          or not vim.startswith(params.uri, "file:///") or type(params.selection) ~= "table" then
        return false
      end
      local pos = params.selection.start
      local ok, path = pcall(vim.uri_to_fname, params.uri)
      return ok and type(pos) == "table" and vim.endswith(path, ".typ")
        and jump(session, path, pos.line, pos.character) or false
    end,
    notification = function(method, params)
      if method == "tinymist/preview/scrollSource" and type(params) == "table" and type(params.start) == "table" then
        jump(session, params.filepath, params.start.line or params.start[1], params.start.character or params.start[2])
      end
    end,
    exit = function(exit_error)
      stop(session, exit_error)
    end,
  })
  if not rpc then
    stop(session, err)
    return
  end
  session.rpc = rpc
  session.startup = vim.defer_fn(function()
    if active(session) and not session.opened then
      stop(session, "Tinymist browser preview startup timed out.")
    end
  end, 10000)
end

local function launch(argv, path, failure)
  vim.list_extend(argv, { path })
  return vim.system(argv, { detach = true }, function(result)
    if result.code ~= 0 then
      local message = vim.trim(result.stderr or "")
      failure(message ~= "" and message or "PDF viewer exited with code " .. result.code .. ".")
    end
  end)
end

local function sumatra()
  local exe = vim.fn.exepath("SumatraPDF.exe")
  if exe ~= "" then
    return exe
  end
  for _, env in ipairs({ "ProgramFiles", "ProgramFiles(x86)", "LOCALAPPDATA" }) do
    local dir = vim.env[env]
    if dir and dir ~= "" then
      local candidate = vim.fs.joinpath(dir, "SumatraPDF", "SumatraPDF.exe")
      if vim.fn.executable(candidate) == 1 then
        return candidate
      end
    end
  end
  error("Install SumatraPDF or put SumatraPDF.exe on PATH.", 0)
end

backends.skim = {
  open = function(path, _, failure)
    assert(vim.fn.has("mac") == 1, "Skim requires macOS.")
    return launch({ "open", "-a", "Skim" }, path, failure)
  end,
}

backends.zathura = {
  open = function(path, _, failure)
    assert(vim.fn.executable("zathura") == 1, "Install Zathura and its PDF plugin for PDF preview.")
    return launch({ "zathura" }, path, failure)
  end,
}

backends.sumatra = {
  open = function(path, _, failure)
    assert(vim.fn.has("win32") == 1, "SumatraPDF requires Windows.")
    return launch({ sumatra(), "-reuse-instance" }, path, failure)
  end,
}

local function watch()
  if group then
    return
  end
  group = api.nvim_create_augroup("TypstPreview", { clear = true })
  api.nvim_create_autocmd({ "BufEnter", "BufFilePost" }, {
    group = group,
    pattern = "*.typ",
    callback = function(args)
      if args.event == "BufFilePost" or not owned(args.buf) then
        associated[args.buf], resolving[args.buf] = nil, nil
      end
      lookup(args.buf)
    end,
  })
  api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "TextChangedP", "BufWritePost" }, {
    group = group,
    pattern = "*.typ",
    callback = function(args)
      lookup(args.buf, function(session)
        if not session or session.update == "manual" then
          return
        end
        if args.event == "BufWritePost" then
          refresh(session, true)
        elseif session.update == "on_type" and session.unsaved then
          stop_timer(session)
          cancel_pdf(session)
          session.timer = vim.defer_fn(function()
            session.timer = nil
            if active(session) then
              refresh(session, true)
            end
          end, session.delay)
        end
      end, args.event)
    end,
  })
  api.nvim_create_autocmd("BufUnload", {
    group = group,
    callback = function(args)
      pending[args.buf], associated[args.buf], resolving[args.buf] = nil, nil, nil
      local session = owned(args.buf)
      if session then
        stop(session)
      end
    end,
  })
  api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = function()
      local current = vim.tbl_values(sessions)
      for _, session in ipairs(current) do
        stop(session)
      end
    end,
  })
end

local function launch_session(buf, win, root, entry, name, backend, opts)
  local session = {
    buf = buf, win = win, root = root, entry = entry, name = name, backend = backend or {},
    update = opts.update, delay = opts.delay or 500, unsaved = compile._tinymist_command(buf) ~= nil,
  }
  sessions[entry] = session
  associated[buf] = entry
  resolving[buf] = nil
  watch()
  if name == "browser" then
    start_browser(session)
  else
    refresh_pdf(session, false)
  end
end

local function project_changed(buf)
  local root = buf and project.get_root(buf)
  associated, resolving = {}, {}
  for _, session in ipairs(vim.tbl_values(sessions)) do
    associated[session.buf] = session.entry
    if active(session) and (not buf or session.root == root) then
      local token = {}
      session.resolving = token
      project._entry(session.buf, function(entry)
        if not active(session) or session.resolving ~= token then
          return
        end
        session.resolving = nil
        if entry == session.entry then
          if session.open_when_resolved then
            local open = session.open_when_resolved
            session.open_when_resolved = nil
            open()
          end
          if active(session) and session.needs_refresh and not session.timer then
            refresh(session, true)
          elseif active(session) and session.finish_when_resolved then
            local finish = session.finish_when_resolved
            session.finish_when_resolved = nil
            finish()
          end
          return
        end

        stop(session)
        if entry and compile._inside(entry, session.root) and api.nvim_buf_is_loaded(session.buf) then
          local opts = config.get(session.buf).preview
          if opts.enabled and not sessions[entry] then
            launch_session(session.buf, session.win, session.root, entry, session.name, session.backend, opts)
          end
          if buf and api.nvim_buf_is_loaded(buf) then
            lookup(buf)
          end
        end
      end, false)
    end
  end
end

project._on_change(project_changed)

function M.register(name, backend)
  assert(type(name) == "string" and name:match("^[%w_-]+$") and name ~= "browser", "Invalid custom preview backend name.")
  if type(backend) == "table" and backend.command then
    local command = vim.deepcopy(backend.command)
    assert(vim.islist(command) and #command > 0, "A preview command must be a non-empty list of strings.")
    for _, arg in ipairs(command) do
      assert(type(arg) == "string" and arg ~= "", "Preview command arguments must be non-empty strings.")
    end
    backend = vim.tbl_extend("force", backend, {
      open = function(path, _, failure)
        return launch(vim.deepcopy(command), path, failure)
      end,
    })
  end
  assert(type(backend) == "table" and type(backend.open) == "function", "A preview backend must define an open function or command.")
  for _, method in ipairs({ "update", "sync", "stop" }) do
    assert(backend[method] == nil or type(backend[method]) == "function", "Preview backend " .. method .. " must be a function.")
  end
  backends[name] = vim.tbl_extend("force", {}, backend)
end

function M.start(name)
  local buf = api.nvim_get_current_buf()
  local opts = config.get(buf).preview
  if not opts.enabled then
    notify("Preview is disabled.")
    return
  end
  local win = api.nvim_get_current_win()
  name = name or opts.backend
  local backend = backends[name]
  if name ~= "browser" and not backend then
    notify("Unknown preview backend: " .. tostring(name))
    return
  end
  local token = {}
  pending[buf] = token
  project.entry(buf, function(entry)
    if pending[buf] ~= token or not api.nvim_buf_is_loaded(buf) then
      return
    end
    pending[buf] = nil
    if not entry then return end
    local root = project.get_root(buf) or vim.fs.dirname(entry)
    if not compile._inside(entry, root) then
      notify("The Typst entry is outside the project root.")
      return
    end
    local existing = sessions[entry]
    if existing and existing.name == name then
      associated[buf], resolving[buf] = entry, nil
      return
    end
    local current = owned(buf)
    if current then
      stop(current)
    end
    if existing and active(existing) then
      stop(existing)
    end
    launch_session(buf, win, root, entry, name, backend, opts)
    local session = sessions[entry]
    if session and name ~= "browser" and session.update == "on_type" then
      notify(session.unsaved and "Live PDF preview can write output from unsaved edits."
          or "Live PDF preview updates on save. Install Tinymist to preview unsaved edits.", vim.log.levels.INFO)
    end
  end)
end

function M.stop(buf)
  local target = buffer(buf)
  pending[target] = nil
  if buf then
    local session = owned(target)
    if session then stop(session) end
  else
    lookup(target, function(session)
      if session then stop(session) end
    end)
  end
end

function M.refresh()
  lookup(api.nvim_get_current_buf(), function(session)
    if session then
      refresh(session, false)
    else
      notify("Start a Typst preview before refreshing.")
    end
  end)
end

local function sync(session, buf)
  if not session or not session.opened or session.resolving then
    notify("Start a Typst preview before synchronizing.")
    return
  end
  local file = api.nvim_buf_get_name(buf)
  if not compile._inside(file, session.root) or not vim.endswith(file, ".typ") then
    return
  end
  session.win = api.nvim_get_current_win()
  local cursor = api.nvim_win_get_cursor(session.win)
  if session.rpc then
    local character = vim.str_utfindex(api.nvim_get_current_line(), session.rpc.encoding, cursor[2], false)
    session.rpc.command("scrollPreview", { "typst-nvim", {
      event = "panelScrollTo", filepath = file, line = cursor[1] - 1, character = character,
    } }, function(err)
      if err and active(session) then
        notify(err)
      end
    end)
  elseif session.backend.sync then
    local ok, err = pcall(session.backend.sync, session.handle, file, cursor[1] - 1, cursor[2])
    if not ok then
      notify(tostring(err))
    end
  else
    notify("This viewer reloads the PDF. Source synchronization is available in the Tinymist browser preview.")
  end
end

function M.sync()
  local buf = api.nvim_get_current_buf()
  local win = api.nvim_get_current_win()
  lookup(buf, function(session)
    if api.nvim_get_current_buf() == buf and api.nvim_get_current_win() == win then
      sync(session, buf)
    end
  end)
end

function M.status(buf)
  local session = sessions[associated[buffer(buf)]]
  return session and (session.opened and session.name or "starting") or "stopped"
end

return M
