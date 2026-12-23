local M = {}
local fs, uv = vim.fs, vim.uv
local paths = require("typst.paths")
local absolute, realpath = paths.absolute, paths.realpath
local config_file = ".typst.nvim.toml"
local markers = { config_file, "typst.toml", ".git" }
local contexts, files, pins, choices, scans = {}, {}, {}, {}, {}
local empty = {}
local listeners = {}

function M._on_change(callback)
  listeners[#listeners + 1] = callback
end

local function changed(buf)
  for _, callback in ipairs(listeners) do
    callback(buf)
  end
end

local function stat(path)
  return uv.fs_stat(path)
end

local function is_file(path)
  local info = stat(path)
  return info and info.type == "file"
end

local function inside(root, path)
  return path == root or paths.inside(path, root)
end

local function path_for(root, value)
  assert(value:find("%S") and not value:find("[%z\1-\31]"), "invalid path")
  local path = absolute(root, value)
  assert(inside(root, path) and inside(root, realpath(path)), "path leaves the project: " .. value)
  return path
end

local function buffer_path(buf)
  if vim.bo[buf].buftype ~= "" then
    return nil
  end
  local path = vim.api.nvim_buf_get_name(buf)
  return path ~= "" and not path:match("^%a[%w+.-]*://") and realpath(absolute(vim.fn.getcwd(), path)) or nil
end

local function marked(dir)
  for _, marker in ipairs(markers) do
    if stat(fs.joinpath(dir, marker)) then
      return true
    end
  end
  return false
end

local function client_root(client)
  local root = client.root_dir or client.config.root_dir
  return type(root) == "string" and realpath(absolute(vim.fn.getcwd(), root)) or nil
end

local function context(buf)
  buf = (buf == nil or buf == 0) and vim.api.nvim_get_current_buf() or buf
  if not vim.api.nvim_buf_is_valid(buf) then
    return nil
  end
  local name = vim.api.nvim_buf_get_name(buf)
  local start = name ~= "" and name or vim.fn.getcwd()
  local cached = contexts[buf]
  if cached and cached.start == start then
    return cached
  end
  local path = buffer_path(buf)
  local dir = path and fs.dirname(path) or realpath(absolute(vim.fn.getcwd(), vim.fn.getcwd()))
  local root, convention, boundary = nil, nil, false
  local parent = dir
  while parent do
    if marked(parent) then
      root, boundary = parent, true
      break
    end
    if not convention and is_file(fs.joinpath(parent, "main.typ")) then
      convention = parent
    end
    local next_parent = fs.dirname(parent)
    parent = next_parent ~= parent and next_parent or nil
  end
  if not root and path then
    for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf, name = "tinymist" })) do
      local candidate = client_root(client)
      if candidate and inside(candidate, path) and (not root or #candidate > #root) then
        root = candidate
      end
    end
  end
  cached = {
    buf = buf,
    start = start,
    path = path,
    root = root or convention or dir,
    discover = boundary or (root ~= nil and root ~= dir) or convention ~= nil,
  }
  contexts[buf] = cached
  return cached
end

local schema = {
  project = { main = "path", output = "path" },
  preview = { backend = "name" },
  editing = { profile = "name" },
  bibliography = { files = "paths" },
}

local function parse(text, root)
  local result, section, offset = {}, nil, 1
  local function take(pattern)
    local first, last = text:find("^" .. pattern, offset)
    if first then
      offset = last + 1
      return text:sub(first, last)
    end
  end
  local function spaces()
    take("[ \t]*")
  end
  local function layout()
    repeat
      spaces()
      take("#[^\r\n]*")
    until not take("\r?\n")
  end
  local function quoted()
    local quote = take("['\"]")
    assert(quote, "expected a quoted string")
    local start = offset
    while offset <= #text do
      local char = text:sub(offset, offset)
      if char == quote then
        local value = text:sub(start, offset - 1)
        offset = offset + 1
        if quote == '"' then
          value = vim.json.decode('"' .. value .. '"')
        end
        assert(value:find("%S") and not value:find("[%z\1-\31]"), "expected a non-empty string without control characters")
        return value
      end
      assert(char ~= "\n" and char ~= "\r", "unterminated string")
      if char == "\\" and quote == '"' then
        local escape = text:sub(offset + 1, offset + 1)
        assert(escape ~= "" and escape:match('[\\"bfnrtu]'), "unsupported string escape")
        offset = offset + 1
      end
      offset = offset + 1
    end
    error("unterminated string")
  end
  local function parse_all()
    layout()
    while offset <= #text do
      if take("%[") then
        spaces()
        section = take("[%w_%-]+")
        assert(section and schema[section], "unknown section " .. tostring(section))
        spaces()
        assert(take("%]") and not result[section], "invalid or repeated section " .. section)
        result[section] = {}
      else
        local key = take("[%w_%-]+")
        local kind = section and schema[section][key]
        assert(kind and result[section][key] == nil, "unknown or repeated key " .. tostring(key))
        spaces()
        assert(take("="), "expected '='")
        spaces()
        local value
        if kind == "paths" then
          assert(take("%["), "expected an array of quoted paths")
          value = {}
          layout()
          while not take("%]") do
            value[#value + 1] = path_for(root, quoted())
            layout()
            if take("%]") then
              break
            end
            assert(take(","), "expected ',' or ']'")
            layout()
          end
        else
          value = quoted()
          if kind == "path" then
            value = path_for(root, value)
            assert(key ~= "main" or value:match("%.typ$"), "project.main must be a .typ file")
          end
        end
        result[section][key] = value
      end
      spaces()
      take("#[^\r\n]*")
      assert(offset > #text or take("\r?\n"), "unexpected content")
      layout()
    end
  end
  local ok, err = pcall(parse_all)
  if not ok then
    local _, lines = text:sub(1, offset - 1):gsub("\n", "")
    return nil, ("line %d: %s"):format(lines + 1, tostring(err):gsub("^.-:%d+: ", ""))
  end
  return result
end

local function standalone_context(buf)
  buf = (buf == nil or buf == 0) and vim.api.nvim_get_current_buf() or buf
  if vim.api.nvim_buf_is_valid(buf) then
    local path = buffer_path(buf)
    return { buf = buf, path = path, root = path and fs.dirname(path) or vim.fn.getcwd() }
  end
end

function M.get_root(buf)
  local enabled = require("typst.config").get(buf).project.enabled
  local ctx = enabled and context(buf) or standalone_context(buf)
  return ctx and ctx.root
end

function M.options(buf)
  if not require("typst.config")._project_enabled() then
    return empty
  end
  local ctx = context(buf)
  if not ctx then
    return empty
  end
  local root = ctx.root
  if files[root] then
    return files[root]
  end
  local path = fs.joinpath(root, config_file)
  files[root] = empty
  if not is_file(path) or not inside(root, realpath(path)) then
    return empty
  end
  local file, err = io.open(path, "rb")
  local options
  if file then
    local data = file:read(65537)
    file:close()
    if data and #data > 65536 then
      err = "configuration exceeds 64 KiB"
    else
      options, err = parse(data or "", root)
    end
  end
  if err then
    vim.notify(path .. ": " .. err, vim.log.levels.WARN)
  end
  files[root] = options or empty
  return files[root]
end

local function usable(ctx, path)
  return type(path) == "string" and path:match("%.typ$") and inside(ctx.root, path)
    and (path == ctx.path or is_file(path))
end

local function mains(root, output, callback)
  local scan = scans[root]
  if scan then
    if scan.waiting then
      scan.waiting[#scan.waiting + 1] = callback
    else
      callback(scan.candidates)
    end
    return
  end
  scan = { candidates = {}, waiting = { callback } }
  scans[root] = scan
  local dirs, iter, dir = { root }, nil, nil
  local function step()
    if scans[root] ~= scan then
      for _, waiting in ipairs(scan.waiting) do
        mains(root, output, waiting)
      end
      return
    end
    for _ = 1, 128 do
      if iter then
        local name, kind = iter()
        if not name then
          iter = nil
        elseif kind == "directory" and name:sub(1, 1) ~= "." then
          local child = fs.joinpath(dir, name)
          if child ~= output and not marked(child) then
            dirs[#dirs + 1] = child
          end
        end
      else
        dir = table.remove(dirs)
        if not dir then
          table.sort(scan.candidates)
          local waiting = scan.waiting
          scan.waiting = nil
          for _, done in ipairs(waiting) do
            done(scan.candidates)
          end
          return
        end
        local main = fs.joinpath(dir, "main.typ")
        if is_file(main) and inside(root, realpath(main)) then
          scan.candidates[#scan.candidates + 1] = main
        end
        local ok, entries = pcall(fs.dir, dir)
        iter = ok and entries or nil
      end
    end
    vim.schedule(step)
  end
  step()
end

local function tinymist_entry(ctx)
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = ctx.buf, name = "tinymist" })) do
    local options = client.config.init_options or {}
    local settings = client.settings or client.config.settings or {}
    settings = settings.tinymist or settings
    local entry = options.entryPath or settings.entryPath
    if type(entry) == "string" then
      entry = realpath(absolute(client_root(client) or ctx.root, entry))
      if usable(ctx, entry) then
        return entry
      end
    end
  end
end

function M._entry(buf, callback, interactive)
  if not require("typst.config").get(buf).project.enabled then
    local ctx = standalone_context(buf)
    if ctx and ctx.path and ctx.path:match("%.typ$") then
      return callback(ctx.path, "standalone")
    end
    return callback()
  end
  local ctx = context(buf)
  if not ctx then
    return callback()
  end
  local root = ctx.root
  local options = M.options(ctx.buf)
  local configured = options.project and options.project.main
  local selected = pins[root] or configured
  if selected then
    if usable(ctx, selected) then
      return callback(selected, pins[root] and "pin" or "configuration")
    end
    if interactive then
      vim.notify("Typst entry file is unavailable: " .. selected, vim.log.levels.WARN)
    end
    return callback()
  end

  local existing = tinymist_entry(ctx)
  if existing then
    return callback(existing, "tinymist")
  end
  local function discovered(candidates)
    local now = context(ctx.buf)
    if not now or now.root ~= root or now.path ~= ctx.path then
      return callback()
    end
    if M.options(ctx.buf) ~= options or pins[root] or not require("typst.config").get(ctx.buf).project.enabled then
      return M._entry(ctx.buf, callback, interactive)
    end
    local branch
    candidates = vim.tbl_filter(function(path)
      local dir = fs.dirname(path)
      if not usable(now, path) or not inside(dir, ctx.path or root) then
        return false
      end
      if not branch or #dir > #branch then
        branch = dir
      end
      return true
    end, candidates)
    local standalone = ctx.path and usable(now, ctx.path) and ctx.path or nil
    local remembered = choices[root] or empty
    if standalone and remembered[standalone] == standalone then
      return callback(standalone, "standalone")
    elseif #candidates == 1 then
      return callback(candidates[1], "convention")
    elseif #candidates > 1 then
      if vim.tbl_contains(candidates, remembered[branch]) then
        return callback(remembered[branch], "selection")
      end
      if interactive then
        local use_current = standalone and not vim.tbl_contains(candidates, standalone)
        local items = vim.list_extend({}, candidates)
        if use_current then
          items[#items + 1] = standalone
        end
        return require("typst.picker").select(items, {
          prompt = "Select the Typst entry",
          format_item = function(path)
            local label = path:sub(#root:gsub("/$", "") + 2)
            return path == standalone and (label .. " (current file)") or label
          end,
        }, function(choice)
          local current = context(ctx.buf)
          if choice and current and current.root == root and current.path == ctx.path then
            local latest = M.options(ctx.buf)
            if pins[root] or latest.project and latest.project.main or not require("typst.config").get(ctx.buf).project.enabled then
              return M._entry(ctx.buf, callback, false)
            end
            if vim.tbl_contains(items, choice) and usable(current, choice) then
              local own_file = use_current and choice == standalone
              choices[root] = choices[root] or {}
              choices[root][own_file and standalone or branch] = choice
              changed(ctx.buf)
              return callback(choice, own_file and "standalone" or "selection")
            end
          end
          callback()
        end)
      end
    elseif standalone then
      return callback(standalone, "standalone")
    elseif interactive then
      vim.notify("Name this buffer with a .typ file before selecting a Typst entry", vim.log.levels.WARN)
    end
    return callback()
  end
  if ctx.discover then
    return mains(root, options.project and options.project.output, discovered)
  end
  return discovered({})
end

function M.entry(buf, callback)
  return M._entry(buf, callback, true)
end

function M.pin(path)
  if not require("typst.config").get().project.enabled then
    vim.notify("Typst project discovery is disabled", vim.log.levels.WARN)
    return
  end
  local ctx = context()
  if not ctx then
    return
  end
  local entry = ctx.path
  if path ~= nil and path ~= "" then
    local ok, absolute_path = pcall(path_for, ctx.root, path)
    if not ok then
      vim.notify(tostring(absolute_path), vim.log.levels.WARN)
      return
    end
    entry = absolute_path
  end
  if not usable(ctx, entry) then
    vim.notify("Pin an existing .typ file in the current project", vim.log.levels.WARN)
    return
  end
  pins[ctx.root] = entry
  changed(ctx.buf)
  return entry
end

function M.unpin()
  local ctx = context()
  if ctx then
    pins[ctx.root], choices[ctx.root] = nil, nil
    changed(ctx.buf)
  end
end

vim.api.nvim_create_autocmd({ "BufEnter", "LspAttach", "LspDetach" }, {
  callback = function(event)
    contexts[event.buf] = nil
  end,
})

vim.api.nvim_create_autocmd("BufWipeout", {
  callback = function(event)
    contexts[event.buf] = nil
  end,
})

vim.api.nvim_create_autocmd("BufWritePost", {
  pattern = config_file,
  callback = function()
    files, contexts, scans = {}, {}, {}
    changed()
  end,
})

vim.api.nvim_create_autocmd("BufWritePost", {
  pattern = { "main.typ", "typst.toml" },
  callback = function()
    contexts, scans = {}, {}
    changed()
  end,
})

return M
