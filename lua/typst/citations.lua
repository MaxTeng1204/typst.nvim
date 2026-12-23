local M = {}
local api = vim.api
local uv = vim.uv
local paths = require("typst.paths")
local attached = {}
local pending = {}
local bibliographies = {}
local completefunc = "v:lua.require'typst.citations'.complete"

local function read(path, stat)
  stat = stat or uv.fs_stat(path)
  if not stat or stat.type ~= "file" then
    return
  end
  local file = io.open(path, "r")
  if not file then
    return
  end
  local text = file:read("*a")
  file:close()
  return text
end

local function spaces(text, pos)
  local _, last = text:find("^%s*", pos)
  return last + 1
end

local function quoted(text, pos, braces)
  local i = pos + 1
  while i <= #text do
    local char = text:sub(i, i)
    if char == '"' then
      return text:sub(pos + 1, i - 1), i + 1
    end
    if char == "\\" then
      i = i + 1
    elseif braces and char == "{" then
      local _, last = text:find("^%b{}", i)
      i = last or i
    end
    i = i + 1
  end
end

local function bib_value(text, pos)
  if text:sub(pos, pos) == '"' then
    return quoted(text, pos, true)
  end
  local first, last = text:find("^%b{}", pos)
  if first then
    return text:sub(first + 1, last - 1), last + 1
  end
  first, last = text:find("^[%w_:%-]+", pos)
  if first then
    return text:sub(first, last), last + 1
  end
end

local function bib_entries(text, path)
  local entries = {}
  local pos = 1
  while pos <= #text do
    local first, last, kind, delimiter = text:find("@(%a+)%s*([{(])", pos)
    if not first then
      break
    end
    pos = last + 1
    kind = kind:lower()
    if kind == "comment" or kind == "string" or kind == "preamble" then
      local _, ending = text:find(delimiter == "{" and "^%b{}" or "^%b()", last)
      pos = ending and ending + 1 or pos
    else
      local _, comma, key = text:find("^%s*([^%s,{}()]+)%s*,", pos)
      if key then
        local entry = { key = key, source = path, type = kind }
        pos = spaces(text, comma + 1)
        while pos <= #text do
          local _, equals, name = text:find("^([%w_%-]+)%s*=", pos)
          if not name then
            break
          end
          local value, next_pos = bib_value(text, spaces(text, equals + 1))
          if not value then
            break
          end
          pos = spaces(text, next_pos)
          while text:sub(pos, pos) == "#" do
            local part, after = bib_value(text, spaces(text, pos + 1))
            if not part then
              break
            end
            value = value .. part
            pos = spaces(text, after)
          end
          entry[name:lower()] = value
          if text:sub(pos, pos) ~= "," then
            break
          end
          pos = spaces(text, pos + 1)
        end
        entry.key, entry.source = key, path
        entry.year = entry.year or (entry.date or ""):match("^%d%d%d%d")
        entries[#entries + 1] = entry
      end
    end
  end
  return entries
end

local function yaml_scalar(value)
  value = vim.trim(value)
  if value:sub(1, 1) == '"' then
    local quote, ending = quoted(value, 1)
    if quote then
      local ok, decoded = pcall(vim.json.decode, value:sub(1, ending - 1))
      return ok and decoded or quote
    end
  elseif value:sub(1, 1) == "'" then
    local scalar = value:match("^'(.*)'%s*$") or value:match("^'(.*)'%s+#")
    if scalar then
      return (scalar:gsub("''", "'"))
    end
  end
  return (value:gsub("%s+#.*$", ""))
end

local function yaml_entries(text, path)
  local entries, entry, field, indent = {}, nil, nil, nil
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    local depth, key, value = line:match("^(%s*)(.-):%s+(.-)%s*$")
    if not key then
      depth, key = line:match("^(%s*)(.-):%s*$")
      value = ""
    end
    if key and #depth == 0 and not key:match("^[#%%]") then
      entry = { key = yaml_scalar(key), source = path }
      entries[#entries + 1] = entry
      indent, field = nil, nil
    elseif entry and key and #depth > 0 and (not indent or #depth == indent) and key:match("^[%a][%w%-]*$") then
      indent, field = #depth, key
      if field == "source" or field == "key" then
        field = nil
      else
        entry[field] = (value:match("^[|>][-+]?%s*$") and "") or yaml_scalar(value)
      end
    elseif entry and field and not line:match("^%s*#") then
      local content = line:match("^%s+%-%s+(.+)$") or line:match("^%s+([^%s].*)$")
      if content and (#line:match("^%s*") > indent or line:match("^%s+%-")) then
        content = yaml_scalar(content:gsub("^name:%s*", ""):gsub("^value:%s*", ""))
        local separator = field == "author" and "; " or " "
        if content ~= "" then
          entry[field] = entry[field] == "" and content or entry[field] .. separator .. content
        end
      end
    end
  end
  for _, item in ipairs(entries) do
    item.year = (item.date or item.year or ""):match("^%d%d%d%d")
    if item.author and item.author:match("^%[.*%]$") then
      local ok, authors = pcall(vim.json.decode, item.author)
      item.author = ok and vim.islist(authors) and table.concat(vim.tbl_filter(function(author)
        return type(author) == "string"
      end, authors), "; ") or item.author:sub(2, -2)
    end
  end
  return entries
end

local function bibliography(path, parser)
  local stat = uv.fs_stat(path)
  if not stat or stat.type ~= "file" then
    bibliographies[path] = nil
    return {}
  end
  local now = uv.now()
  local cached = bibliographies[path]
  if cached and now < cached.expires and stat.size == cached.size
      and stat.mtime.sec == cached.mtime.sec and stat.mtime.nsec == cached.mtime.nsec then
    return cached.entries
  end
  local text = read(path, stat)
  bibliographies[path] = nil
  if not text then
    return {}
  end
  local entries = parser(text, path)
  local oldest, count = nil, 0
  for key, entry in pairs(bibliographies) do
    if now >= entry.expires then
      bibliographies[key] = nil
    else
      count = count + 1
      if not oldest or entry.expires < bibliographies[oldest].expires then
        oldest = key
      end
    end
  end
  if count >= 32 then
    bibliographies[oldest] = nil
  end
  bibliographies[path] = { size = stat.size, mtime = stat.mtime, expires = now + 60000, entries = entries }
  return entries
end

local function source_text(path)
  local buf = paths.buffer(path)
  if buf ~= -1 and api.nvim_buf_is_loaded(buf) then
    return table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  end
  return read(path)
end

local function skip_comment(text, pos)
  local depth = 1
  while depth > 0 do
    local first, last = text:find("[*/][*/]", pos)
    if not first then
      return #text + 1
    end
    local token = text:sub(first, last)
    if token == "/*" then
      depth = depth + 1
    elseif token == "*/" then
      depth = depth - 1
    end
    pos = (token == "//" or token == "**") and first + 1 or last + 1
  end
  return pos
end

local function literal_paths(text, path, root, real_root, add, visit)
  local pos = 1
  local function arg_path(raw)
    if not raw or raw:find("[\\%c]") then
      return
    end
    local base = vim.fs.dirname(path)
    local resolved = raw:sub(1, 1) == "/" and paths.absolute(root, raw:sub(2)) or paths.absolute(base, raw)
    if paths.inside(paths.realpath(resolved), real_root) then
      return resolved
    end
  end

  while true do
    local at = text:find('[#/"`\\]', pos)
    if not at then
      break
    end
    local char = text:sub(at, at)
    local pair = text:sub(at, at + 1)
    pos = at + 1
    if pair == "//" then
      pos = (text:find("\n", pos, true) or #text) + 1
    elseif pair == "/*" then
      pos = skip_comment(text, at + 2)
    elseif char == "\\" then
      pos = at + 2
    elseif char == "`" then
      local ticks = text:match("^`+", at)
      local _, ending = text:find(ticks, at + #ticks, true)
      pos = (ending or #text) + 1
    elseif char == '"' then
      local _, ending = quoted(text, at)
      pos = ending or pos
    elseif char == "#" then
      local _, ending = text:find("^#bibliography%s*%(", at)
      if ending then
        pos = spaces(text, ending + 1)
        if text:sub(pos, pos) == "(" then
          pos = spaces(text, pos + 1)
        end
        while text:sub(pos, pos) == '"' do
          local raw, after = quoted(text, pos)
          if not after then
            break
          end
          pos = spaces(text, after)
          local separator = text:sub(pos, pos)
          if separator ~= "," and separator ~= ")" then
            break
          end
          local resolved = arg_path(raw)
          if resolved then
            add(resolved)
          end
          if separator == ")" then
            break
          end
          pos = spaces(text, pos + 1)
        end
      else
        local _, include_end = text:find("^#include%s+", at)
        if include_end and text:sub(include_end + 1, include_end + 1) == '"' then
          local raw, after = quoted(text, include_end + 1)
          local resolved = arg_path(raw)
          if resolved and resolved:match("%.typ$") then
            visit(resolved)
          end
          pos = after or pos
        end
      end
    end
  end
end

local function settings(buf)
  return require("typst.config").get(buf).citations or { enabled = true, files = {} }
end

local function collect(buf, project, entry)
  local path = api.nvim_buf_get_name(buf)
  local root = project.get_root(buf) or (path ~= "" and vim.fs.dirname(path)) or uv.cwd()
  local real_root = paths.realpath(root)
  local seen, sources, entries = {}, {}, {}
  local function add(source)
    if sources[source] then
      return
    end
    sources[source] = true
    local ext = source:lower():match("%.([^./]+)$")
    local parser = ext == "bib" and bib_entries or (ext == "yaml" or ext == "yml") and yaml_entries
    if parser then
      for _, item in ipairs(bibliography(source, parser)) do
        if not entries[item.key] and item.key ~= "" and not item.key:find("[%c%s]") then
          entries[item.key] = item
        end
      end
    end
  end
  local function visit(name)
    if not name or name == "" then
      return
    end
    local real = paths.realpath(name)
    if not seen[real] and paths.inside(real, real_root) then
      seen[real] = true
      local text = source_text(name)
      if text then
        literal_paths(text, name, root, real_root, add, visit)
      end
    end
  end
  visit(entry)
  visit(path)
  local options = project.options(buf) or {}
  for _, source in ipairs((options.bibliography or {}).files or {}) do
    add(source)
  end
  for _, source in ipairs(settings(buf).files or {}) do
    local home = uv.os_homedir()
    if home and source:match("^~[/\\]") then
      source = vim.fs.joinpath(home, source:sub(3))
    end
    add(paths.absolute(root, source))
  end
  return entries
end

local function clean(value, strip_braces)
  if value then
    if strip_braces then
      value = value:gsub("[{}]", "")
    end
    value = vim.trim((value:gsub("%s+", " ")))
    return value ~= "" and value or nil
  end
end

local function format(entry)
  local parts = { entry.key }
  for _, field in ipairs({ "title", "author", "year" }) do
    local value = clean(entry[field], entry.source and entry.source:lower():match("%.bib$") ~= nil)
    if value then
      parts[#parts + 1] = value
    end
  end
  return table.concat(parts, " · ")
end

local function reference(line, col)
  local pos = 1
  while true do
    local first, last = line:find("@[%w_:%.%-]*", pos)
    if not first or first - 1 > col then
      return
    end
    local ending = last
    while line:sub(ending, ending) == "." do
      ending = ending - 1
    end
    local before = first > 1 and line:sub(first - 1, first - 1) or ""
    if col <= ending and not before:match("[%w_@\\]") then
      return first - 1, ending
    end
    pos = last + 1
  end
end

local function merge_tinymist(entries, response)
  if type(response) ~= "table" then
    return
  end
  for _, item in ipairs(response.items or response) do
    local key = item.textEdit and item.textEdit.newText or item.insertText
    local description = item.labelDetails and item.labelDetails.description
    if type(key) == "string" and key:match("^[%w_:%.%-]+$") and item.kind == vim.lsp.protocol.CompletionItemKind.Constant
        and description == key and item.label ~= key then
      entries[key] = vim.tbl_extend("force", entries[key] or { key = key }, { title = item.label })
    end
  end
end

local function choose(entries, action, valid)
  local items = vim.tbl_values(entries)
  table.sort(items, function(a, b)
    return a.key < b.key
  end)
  if #items == 0 then
    vim.notify("No citations found", vim.log.levels.INFO)
    return
  end
  local search = {}
  table.insert(items, 1, search)
  local picker = require("typst.picker")
  local function label(item)
    return item == search and "Search citations…" or format(item)
  end
  picker.select(items, { prompt = "Citations", kind = "typst_citations", format_item = label }, function(item)
    if not item or not valid() then
      return
    end
    if item == search then
      vim.ui.input({ prompt = "Citation key, title, author or year " }, function(query)
        if not query or not valid() then
          return
        end
        local matches = {}
        for _, entry in ipairs(items) do
          if entry ~= search and format(entry):lower():find(query:lower(), 1, true) then
            matches[#matches + 1] = entry
          end
        end
        if #matches == 0 then
          vim.notify("No matching citations", vim.log.levels.INFO)
          return
        end
        picker.select(matches, { prompt = "Matching citations", kind = "typst_citations", format_item = format }, function(selected)
          if selected and valid() then
            action(selected)
          end
        end)
      end)
    else
      action(item)
    end
  end)
end

local function cancel(buf)
  local request = pending[buf]
  pending[buf] = nil
  if request and request.id then
    local id = request.id
    request.id = nil
    request.client:cancel_request(id)
  end
end

local function resolve(action, inserts)
  local win = api.nvim_get_current_win()
  local buf = api.nvim_get_current_buf()
  if not settings(buf).enabled then
    vim.notify("Typst citations are disabled", vim.log.levels.INFO)
    return
  end
  cancel(buf)
  local request = {}
  pending[buf] = request
  local cursor = api.nvim_win_get_cursor(win)
  local row, col = cursor[1] - 1, cursor[2]
  local tick = api.nvim_buf_get_changedtick(buf)
  local name = api.nvim_buf_get_name(buf)
  local line = api.nvim_get_current_line()
  local start, ending = reference(line, col)
  local project = require("typst.project")
  local function valid()
    return pending[buf] == request and api.nvim_buf_is_valid(buf) and api.nvim_buf_get_changedtick(buf) == tick
      and (not inserts or (api.nvim_get_current_win() == win and api.nvim_win_get_buf(win) == buf
        and api.nvim_buf_get_name(buf) == name and vim.deep_equal(api.nvim_win_get_cursor(win), cursor)))
  end
  local function load(path)
    if not valid() then
      return
    end
    local entries = collect(buf, project, path)
    local function show()
      if valid() then
        choose(entries, function(item)
          pending[buf] = nil
          action(item, buf, row, start or col, ending or col)
        end, valid)
      end
    end
    local client = start and vim.lsp.get_clients({ bufnr = buf, name = "tinymist", method = "textDocument/completion" })[1]
    if client then
      local params = {
        textDocument = vim.lsp.util.make_text_document_params(buf),
        position = { line = row, character = vim.str_utfindex(line, client.offset_encoding, ending, false) },
        context = { triggerKind = 1 },
      }
      local sent, id = client:request("textDocument/completion", params, function(err, response)
        if not request.id then
          return
        end
        request.id = nil
        if not err and valid() then
          merge_tinymist(entries, response)
        end
        show()
      end, buf)
      if sent then
        request.client, request.id = client, id
        vim.defer_fn(function()
          if request.id then
            local active = request.id
            request.id = nil
            client:cancel_request(active)
            show()
          end
        end, 1000)
        return
      end
    end
    show()
  end
  if name == "" then
    load()
  else
    project.entry(buf, function(path)
      if path then load(path) end
    end)
  end
end

function M.pick()
  resolve(function(entry, buf, row, first, last)
    if not vim.bo[buf].modifiable then
      vim.notify("Cannot insert a citation into a read-only buffer", vim.log.levels.WARN)
      return
    end
    local text = entry.key:match("^[%w_:%.%-]+$") and ("@" .. entry.key)
      or ("#cite(label(" .. vim.json.encode(entry.key) .. "))")
    api.nvim_buf_set_text(buf, row, first, row, last, { text })
  end, true)
end

function M.info()
  resolve(function(entry)
    local lines = { format(entry) }
    for _, field in ipairs({ "type", "journaltitle", "publisher", "doi", "url", "source" }) do
      local value = clean(entry[field])
      if value then
        lines[#lines + 1] = value
      end
    end
    vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO, { title = "Typst citation" })
  end)
end

local function associated_pdf(entry)
  if not entry.source then
    return
  end
  local base = vim.fs.dirname(entry.source)
  for part in (entry.file or ""):gmatch("[^;]+") do
    local value = vim.trim(part):gsub(":application/pdf$", "")
    local path = value:match("^[^:/\\]*:(.+)$")
    if path and not value:match("^%a:[/\\]") then
      value = path
    end
    if value:lower():match("%.pdf$") then
      local candidate = paths.absolute(base, value)
      local stat = uv.fs_stat(candidate)
      if stat and stat.type == "file" then
        return candidate
      end
    end
  end
end

function M.open()
  resolve(function(entry)
    local path = associated_pdf(entry)
    if not path then
      vim.notify("No local PDF found for " .. entry.key, vim.log.levels.INFO)
      return
    end
    local _, err = vim.ui.open(path)
    if err then
      vim.notify(err, vim.log.levels.WARN)
    end
  end)
end

local function refresh(buf, state)
  local project = require("typst.project")
  local token = {}
  state.refresh_token = token
  local function update(entry)
    if attached[buf] == state and state.refresh_token == token and api.nvim_buf_is_loaded(buf) then
      state.entries = collect(buf, project, entry)
    end
  end
  project._entry(buf, update, false)
end

function M.complete(findstart, base)
  local buf = api.nvim_get_current_buf()
  local state = attached[buf]
  local col = vim.fn.col(".") - 1
  local line = api.nvim_get_current_line():sub(1, col)
  local first = reference(line, col)
  if findstart == 1 then
    return state and first and first + 1 or -3
  end
  local items = {}
  for key, entry in pairs(state and state.entries or {}) do
    local title = clean(entry.title, entry.source and entry.source:lower():match("%.bib$") ~= nil)
    if key:match("^[%w_:%.%-]+$") and vim.startswith(key:lower(), base:lower()) then
      items[#items + 1] = { word = key, menu = title or "", info = format(entry), icase = 1 }
    end
  end
  table.sort(items, function(a, b)
    return a.word < b.word
  end)
  return items
end

function M.attach(buf)
  buf = buf and buf ~= 0 and buf or api.nvim_get_current_buf()
  if attached[buf] or not settings(buf).enabled then
    return
  end
  local state = {}
  attached[buf] = state
  if vim.bo[buf].completefunc == "" then
    vim.bo[buf].completefunc = completefunc
    state.owns_completefunc = true
  end
  state.refresh = api.nvim_create_autocmd({ "BufEnter", "BufWritePost" }, {
    buffer = buf,
    callback = function()
      refresh(buf, state)
    end,
  })
  state.wipe = api.nvim_create_autocmd("BufWipeout", {
    buffer = buf,
    once = true,
    callback = function()
      M.detach(buf)
    end,
  })
  refresh(buf, state)
end

function M.detach(buf)
  buf = buf and buf ~= 0 and buf or api.nvim_get_current_buf()
  cancel(buf)
  local state = attached[buf]
  attached[buf] = nil
  if state then
    pcall(api.nvim_del_autocmd, state.refresh)
    pcall(api.nvim_del_autocmd, state.wipe)
    if state.owns_completefunc and api.nvim_buf_is_valid(buf) and vim.bo[buf].completefunc == completefunc then
      vim.bo[buf].completefunc = ""
    end
  end
end

return M
