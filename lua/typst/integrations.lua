local M = {}
local api, fs = vim.api, vim.fs
local function warn(msg) vim.notify(msg, vim.log.levels.WARN) end
local paths = require("typst.paths")
local function absolute(base, path)
  if path:sub(1, 1) == "~" then return fs.normalize(path) end
  return paths.absolute(base, path)
end

local function insert_at_cursor()
  local buf, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
  local pos, tick = api.nvim_win_get_cursor(win), api.nvim_buf_get_changedtick(buf)
  return function(text)
    if api.nvim_get_current_buf() ~= buf or api.nvim_get_current_win() ~= win
      or api.nvim_buf_get_changedtick(buf) ~= tick or not vim.deep_equal(api.nvim_win_get_cursor(win), pos)
    then return warn("Buffer changed. Insert again at the intended location.") end
    api.nvim_put({ text }, "c", true, true)
  end
end

local function packages(templates)
  local home = vim.uv.os_homedir()
  local cache, data = vim.env.XDG_CACHE_HOME or home .. "/.cache", vim.env.XDG_DATA_HOME or home .. "/.local/share"
  if vim.fn.has("mac") == 1 then
    cache, data = home .. "/Library/Caches", home .. "/Library/Application Support"
  elseif vim.fn.has("win32") == 1 then
    cache, data = vim.env.LOCALAPPDATA, vim.env.APPDATA
  end
  local entries = {}
  for _, dir in ipairs({
    vim.env.TYPST_PACKAGE_CACHE_PATH or fs.joinpath(cache, "typst/packages"),
    vim.env.TYPST_PACKAGE_PATH or fs.joinpath(data, "typst/packages"),
  }) do
    for _, file in ipairs(vim.fn.globpath(vim.fn.escape(dir, ","), "*/*/*/typst.toml", true, true)) do
      local spec = fs.relpath(dir, file):gsub("\\", "/"):match("^([^/]+/[^/]+)/[^/]+/")
      local version = fs.basename(fs.dirname(file))
      if spec and (not templates or table.concat(vim.fn.readfile(file), "\n"):find("[template]", 1, true)) then
        entries["@" .. spec .. ":" .. version] = true
      end
    end
  end
  return vim.tbl_keys(entries)
end

local function valid(spec)
  return spec:match("^@[%w_-]+/[%w_-]+:%d+%.%d+%.%d+$")
end

local function choose(arg, template, callback)
  local function submit(spec)
    if not spec or spec == "" then return end
    if not valid(spec) then return warn("Expected @namespace/name:1.2.3") end
    callback(spec)
  end
  local function pick(items)
    table.sort(items)
    table.insert(items, 1, "Enter a versioned package…")
    require("typst.picker").select(items, { prompt = template and "Typst template" or "Typst package" }, function(item)
      if item == items[1] then vim.ui.input({ prompt = "Package: " }, submit) else submit(item) end
    end)
  end
  if arg == "online" then
    if vim.fn.executable("curl") ~= 1 then return warn("Install curl to browse Typst Universe") end
    vim.system({ "curl", "-qfsS", "--max-time", "15", "https://packages.typst.org/preview/index.json" }, {},
      vim.schedule_wrap(function(result)
        local ok, index = pcall(vim.json.decode, result.stdout)
        if result.code ~= 0 or not ok or not vim.islist(index) then return warn("Cannot load Typst Universe") end
        local items = {}
        for _, pkg in ipairs(index) do
          if type(pkg) == "table" and (not template or type(pkg.template) == "table") then
            local spec = ("@preview/%s:%s"):format(pkg.name, pkg.version)
            if valid(spec) then items[#items + 1] = spec end
          end
        end
        pick(items)
      end))
  elseif arg then
    submit(arg)
  else
    pick(packages(template))
  end
end

function M.package(arg)
  local insert = insert_at_cursor()
  choose(arg, false, function(spec) insert('#import "' .. spec .. '": *') end)
end

function M.template(arg)
  if vim.fn.executable("typst") ~= 1 then return warn("Install the Typst CLI to initialize templates") end
  local cwd = vim.fn.getcwd()
  choose(arg, true, function(spec)
    vim.ui.input({ prompt = "New directory: ", default = spec:match("/([^:]+)") }, function(dir)
      if not dir or dir == "" then return end
      local target = absolute(cwd, dir)
      if vim.uv.fs_lstat(target) then return warn("Choose a new directory") end
      vim.system({ "typst", "init", spec, target }, { cwd = cwd, text = true }, vim.schedule_wrap(function(result)
        if result.code ~= 0 then return warn(result.stderr) end
        vim.notify("Created Typst project in " .. target)
      end))
    end)
  end)
end

local function image(path, create)
  local source = api.nvim_buf_get_name(0)
  local dir = source ~= "" and fs.dirname(source) or vim.fn.getcwd()
  local root = require("typst.project").get_root(0) or dir
  local insert = insert_at_cursor()
  local function accept(name)
    if not name or name == "" then return end
    local file = absolute(dir, name)
    if not paths.inside(paths.realpath(file), paths.realpath(root)) then
      return warn("Select an image inside the Typst project")
    end
    local relative = fs.relpath(dir, file)
    local project_path = fs.relpath(root, file)
    if not relative and project_path then relative = "/" .. project_path end
    if not relative then return warn("Select an image inside the Typst project") end
    local function done()
      if vim.fn.filereadable(file) == 0 then return warn("Image file not found: " .. file) end
      insert("#figure(image(" .. vim.json.encode((relative:gsub("\\", "/"))) .. "))")
    end
    if create then
      if vim.uv.fs_lstat(file) then return warn("Image already exists: " .. file) end
      create(file, done)
    else
      done()
    end
  end
  if path then accept(path) else vim.ui.input({ prompt = "Image path: ", completion = "file" }, accept) end
end

function M.figure(path) image(path) end

-- Providers receive a new absolute filename and call done after saving the image.
local providers = {}
function M.register(name, fn)
  assert(name == "paste" or name == "draw", "Expected paste or draw")
  vim.validate("provider", fn, "function")
  providers[name] = fn
end

function M.draw(path)
  if not providers.draw then return warn("Register a drawing tool with typst.integrations.register") end
  image(path, providers.draw)
end

function M.paste(path)
  if providers.paste then return image(path, providers.paste) end
  if vim.fn.executable("pngpaste") == 1 then
    image(path, function(file, done)
      vim.system({ "pngpaste", file }, {}, vim.schedule_wrap(function(result)
        if result.code == 0 then done() else warn("pngpaste could not save an image") end
      end))
    end)
  else
    warn("Install pngpaste or register a clipboard image provider with typst.integrations.register")
  end
end

return M
