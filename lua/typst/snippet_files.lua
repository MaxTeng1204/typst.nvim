local M = {}
local api, fs, uv = vim.api, vim.fs, vim.uv
local file_limit, total_limit = 512 * 1024, 4 * 1024 * 1024
local max_files, max_entries, max_depth, max_records, max_pattern = 256, 4096, 32, 4096, 4096

local function fail(path, err)
  error(path .. ": " .. tostring(err), 0)
end

local function inputs(options)
  local entries, cwd = {}, vim.fn.getcwd(-1)
  for _, field in ipairs({ "files", "variable_files" }) do
    local paths = options[field] or {}
    assert(vim.islist(paths), "snippets." .. field .. " must be a list of paths")
    for _, path in ipairs(paths) do
      assert(type(path) == "string" and path:find("%S") and not path:find("%z"), "invalid snippet file path")
      path = fs.normalize(path, { expand_env = false })
      if not path:match("^/") and not path:match("^%a:/") then
        path = fs.normalize(fs.joinpath(cwd, path), { expand_env = false })
      end
      entries[#entries + 1] = { path = path, variables = field == "variable_files" }
      assert(#entries <= max_files, "too many configured snippet paths")
    end
  end
  return entries
end

local function is_json(path)
  return path:lower():sub(-5) == ".json"
end

local function within(root, path)
  local prefix = root:gsub("/$", "") .. "/"
  return path:sub(1, #prefix) == prefix
end

local function discover(entries, mode)
  local files, targets, count = {}, {}, 0
  local watching = mode == "watch"

  local function target(dir, name)
    if not watching then return end
    if not name then
      targets[dir] = true
    elseif targets[dir] ~= true then
      targets[dir] = targets[dir] or {}
      targets[dir][name] = true
    end
  end

  -- A parent watch survives replacement of a file or directory.
  local function parent(path)
    if not watching then return end
    local dir = fs.dirname(path)
    while dir and dir ~= path do
      local real = uv.fs_realpath(dir)
      local stat = real and uv.fs_stat(real)
      if stat and stat.type == "directory" then
        target(real, fs.basename(path))
        return
      end
      path, dir = dir, fs.dirname(dir)
    end
  end

  local function add(path, entry, root)
    if #files >= max_files then fail(path, "too many snippet JSON files") end
    files[#files + 1] = { path = path, root = root, variables = entry.variables }
  end

  local function walk(dir, root, entry, depth, found)
    if depth > max_depth then fail(dir, "snippet directory nesting exceeds " .. max_depth) end
    if dir ~= root and uv.fs_realpath(dir) ~= dir then return end
    target(dir)
    local scan, err = uv.fs_scandir(dir)
    if not scan then
      if watching then return end
      fail(dir, err)
    end
    while true do
      local name, kind = uv.fs_scandir_next(scan)
      if not name then break end
      count = count + 1
      if count > max_entries then fail(dir, "too many directory entries in snippet paths") end
      local path = fs.joinpath(dir, name)
      if not kind or kind == "unknown" then
        local stat = uv.fs_lstat(path)
        kind = stat and stat.type
      end
      if kind == "directory" then
        walk(path, root, entry, depth + 1, found)
      elseif kind == "file" and is_json(name) then
        if #files + #found >= max_files then fail(path, "too many snippet JSON files") end
        found[#found + 1] = path
      end
    end
  end

  for _, entry in ipairs(entries) do
    local path = entry.path
    parent(path)
    local resolved = uv.fs_realpath(path)
    local stat, err = uv.fs_stat(path)
    if stat and stat.type == "directory" and resolved then
      local found = {}
      walk(resolved, resolved, entry, 0, found)
      table.sort(found)
      for _, file in ipairs(found) do add(file, entry, resolved) end
    elseif stat and stat.type == "file" and is_json(path) and resolved then
      parent(resolved)
      add(resolved, entry)
    elseif mode == "edit" and err and err:find("ENOENT", 1, true) and is_json(path) then
      add(path, entry)
    elseif not watching then
      fail(path, err or "expected a regular .json file or directory")
    end
  end
  return files, targets
end

local function real_file(file)
  local resolved, err = uv.fs_realpath(file.path)
  if resolved and file.root and not within(file.root, resolved) then
    fail(file.path, "JSON file resolves outside the configured directory")
  end
  return resolved, err
end

local function read(file, remaining)
  local path, reason = real_file(file)
  if not path then fail(file.path, reason) end
  local stat = uv.fs_stat(path)
  if not stat or stat.type ~= "file" then fail(file.path, "expected a regular file") end
  local maximum = math.min(file_limit, remaining)
  if stat.size > maximum then fail(file.path, "snippet JSON size limit exceeded") end

  local fd, err = uv.fs_open(path, uv.constants.O_NONBLOCK or 0, 0)
  if not fd then fail(file.path, err) end
  local opened = uv.fs_fstat(fd)
  local text
  if opened and opened.type == "file" and opened.ino == stat.ino and opened.dev == stat.dev then
    text, err = uv.fs_read(fd, maximum + 1, 0)
  end
  uv.fs_close(fd)
  if not text then fail(file.path, err or "file changed while opening; retry reload") end
  if #text > maximum then fail(file.path, "snippet JSON size limit exceeded") end
  local ok, value = pcall(vim.json.decode, text)
  if not ok then fail(file.path, value) end
  return value, #text
end

local rule_fields = {
  trigger = true, triggerKey = true, triggerAfter = true, replacement = true, options = true,
  flags = true, priority = true, description = true, pack = true, enabled = true, language = true,
  excludedEnvironments = true, excludedMacros = true, includedMacros = true, includedPaths = true,
}
local node_fields = { kind = true, text = true, index = true, default = true, key = true }
local macro_fields = { name = true, arguments = true }
local variable_pattern = "%${([%a_][%w_]*)}"

local function fields(value, allowed)
  assert(type(value) == "table" and not vim.islist(value), "expected an object")
  for key in pairs(value) do
    assert(allowed[key], "unsupported JSON field " .. key)
  end
end

local function definition(def, variables, rules)
  fields(def, rule_fields)
  if type(def.replacement) == "table" then
    assert(vim.islist(def.replacement), "replacement nodes must be a list")
    for _, node in ipairs(def.replacement) do fields(node, node_fields) end
  end
  for _, name in ipairs({ "includedMacros", "excludedMacros" }) do
    if vim.islist(def[name]) then
      for _, macro in ipairs(def[name]) do
        if type(macro) == "table" then fields(macro, macro_fields) end
      end
    end
  end
  for _, name in ipairs({ "trigger", "triggerAfter" }) do
    if type(def[name]) == "string" then
      assert(#def[name] <= max_pattern, "trigger size limit exceeded")
      local size = #def[name]
      for key in def[name]:gmatch(variable_pattern) do
        local value = variables["${" .. key .. "}"] or variables[key] or rules.variables[key]
        if type(value) == "string" then size = size + #value - #key - 3 end
        assert(size <= max_pattern, "expanded trigger size limit exceeded")
      end
    end
  end
  rules.prepare(def, variables)
end

function M.load(options)
  local files = discover(inputs(options), "load")
  local definitions, variables, sources, bytes, variable_count = {}, {}, {}, 0, 0
  for _, file in ipairs(files) do
    local value, size = read(file, total_limit - bytes)
    bytes = bytes + size
    if file.variables then
      if type(value) ~= "table" or vim.islist(value) then fail(file.path, "expected a JSON variable object") end
      local names = {}
      for key, text in pairs(value) do
        local name = key:match("^[%a_][%w_]*$") or key:match("^" .. variable_pattern .. "$")
        if not name or type(text) ~= "string" or #text > max_pattern or names[name] then
          fail(file.path, "invalid or duplicate variable " .. key)
        end
        variable_count = variable_count + 1
        if variable_count > max_records then fail(file.path, "too many snippet variables") end
        variables[name], names[name] = text, true
      end
    else
      if not vim.islist(value) then fail(file.path, "expected a JSON array of snippet definitions") end
      if #definitions + #value > max_records then fail(file.path, "too many snippet definitions") end
      for i, item in ipairs(value) do
        definitions[#definitions + 1] = item
        sources[#sources + 1] = file.path .. " [rule " .. i .. "]"
      end
    end
  end
  local rules = require("typst.snippet_rules")
  local effective = vim.tbl_extend("force", variables, options.variables or {})
  for i, item in ipairs(definitions) do
    local ok, err = pcall(definition, item, effective, rules)
    if not ok then fail(sources[i], err) end
  end
  return definitions, variables
end

local subscriptions, handles, pending = {}, {}, {}
local timer, generation = nil, 0
local refresh

local function queue(buf, state)
  pending[buf] = state
  generation = generation + 1
  local id = generation
  timer = timer or assert(uv.new_timer())
  timer:start(80, 0, vim.schedule_wrap(function()
    if id ~= generation then return end
    timer:close()
    timer = nil
    local batch = pending
    pending = {}
    for subscriber, current in pairs(batch) do
      if subscriptions[subscriber] == current then
        refresh(subscriber, current)
        local ok, err = pcall(current.callback)
        if not ok then vim.notify(tostring(err), vim.log.levels.ERROR) end
      end
    end
  end))
end

local function remove(buf, dir)
  local shared = handles[dir]
  if not shared then return end
  shared.buffers[buf] = nil
  if not next(shared.buffers) then
    if shared.handle then shared.handle:close() end
    shared.handle = nil
    handles[dir] = nil
  end
end

local function observe(dir, shared)
  local stat = uv.fs_stat(dir)
  if not stat then return end
  if shared.handle and shared.dev == stat.dev and shared.ino == stat.ino then return end
  if shared.handle then shared.handle:close() end
  local handle = assert(uv.new_fs_event())
  shared.handle, shared.dev, shared.ino = handle, stat.dev, stat.ino
  local ok, err = handle:start(dir, {}, function(_, name)
    if shared.handle ~= handle then return end
    for buf, names in pairs(shared.buffers) do
      local state = subscriptions[buf]
      if state and (names == true or not name or names[name]) then queue(buf, state) end
    end
  end)
  if not ok then
    shared.handle = nil
    handle:close()
    vim.notify("Could not watch snippet directory " .. dir .. ": " .. tostring(err), vim.log.levels.WARN)
  end
end

refresh = function(buf, state)
  local ok, _, targets = pcall(discover, state.entries, "watch")
  if not ok then return end
  for dir in pairs(state.targets) do
    if not targets[dir] then remove(buf, dir) end
  end
  for dir, names in pairs(targets) do
    local shared = handles[dir] or { buffers = {} }
    handles[dir], shared.buffers[buf] = shared, names
    observe(dir, shared)
  end
  state.targets = targets
end

function M.detach(buf)
  local state = subscriptions[buf]
  if not state then return end
  subscriptions[buf], pending[buf] = nil, nil
  for dir in pairs(state.targets) do remove(buf, dir) end
  if timer and not next(pending) then
    timer:close()
    timer = nil
    generation = generation + 1
  end
end

function M.watch(buf, options, callback)
  local entries = inputs(options)
  if #entries == 0 then return M.detach(buf) end
  vim.validate("snippet reload callback", callback, "function")
  local state = subscriptions[buf] or { targets = {} }
  subscriptions[buf], state.entries, state.callback = state, entries, callback
  pending[buf] = nil
  refresh(buf, state)
end

api.nvim_create_autocmd("BufUnload", {
  callback = function(event) M.detach(event.buf) end,
})

function M.edit()
  local options = require("typst.config").get().snippets
  local ok, files = pcall(function() return discover(inputs(options), "edit") end)
  if not ok then
    vim.notify(tostring(files), vim.log.levels.ERROR)
    return false
  end
  local choices, seen = {}, {}
  for _, file in ipairs(files) do
    if not seen[file.path] then
      choices[#choices + 1], seen[file.path] = file, true
    end
  end
  local function open(file)
    if not file then return end
    local opened, err = pcall(function()
      local path, reason = real_file(file)
      if not path and (file.root or not reason or not reason:find("ENOENT", 1, true)) then fail(file.path, reason) end
      local stat = path and uv.fs_stat(path)
      if path and (not stat or stat.type ~= "file") then fail(file.path, "expected a regular file") end
      local buf = vim.fn.bufadd(path or file.path)
      vim.bo[buf].modeline = false
      api.nvim_cmd({ cmd = "buffer", args = { tostring(buf) } }, {})
    end)
    if not opened then vim.notify(tostring(err), vim.log.levels.ERROR) end
    return opened
  end
  if #choices == 0 then
    vim.notify("No configured Typst snippet JSON files", vim.log.levels.INFO)
    return false
  elseif #choices == 1 then
    return open(choices[1])
  end
  vim.ui.select(choices, {
    prompt = "Edit Typst snippet JSON",
    format_item = function(file) return file.path end,
  }, open)
  return true
end

return M
