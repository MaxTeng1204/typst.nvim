local api = vim.api
local M = {}
local installed = {}

local modifiers = { alt = "M", cmd = "D", ctrl = "C", meta = "D", mod = vim.fn.has("mac") == 1 and "D" or "C", shift = "S" }
local key_names = {
  arrowdown = "Down", arrowleft = "Left", arrowright = "Right", arrowup = "Up",
  backspace = "BS", delete = "Del", enter = "CR", [" "] = "Space",
}
local named = {
  BS = true, CR = true, Del = true, Down = true, End = true, Home = true,
  Insert = true, Left = true, PageDown = true, PageUp = true, Right = true,
  Space = true, Tab = true, Up = true, lt = true,
}
for key in pairs(named) do key_names[key:lower()] = key end
local protected = { ["<C-C>"] = true, ["<C-G>"] = true, ["<C-Q>"] = true, ["<C-V>"] = true }

function M.normalize(key)
  if type(key) ~= "string" or key == "" or key:find("%c") then return end
  local rest, prefix = key, ""
  while true do
    local name, tail = rest:match("^(%a+)%-(.+)$")
    local modifier = name and modifiers[name:lower()]
    if not modifier then break end
    prefix, rest = prefix .. modifier .. "-", tail
  end
  local name = key_names[rest:lower()] or (rest:match("^[Ff]%d+$") and rest:upper())
  if prefix ~= "" or name then key = "<" .. prefix .. (name or rest) .. ">" end
  if vim.fn.strchars(key) == 1 then
    return ({ [" "] = "<Space>", ["<"] = "<lt>" })[key] or key
  end
  if not key:match("^<[^<>]+>$") then return end
  local canonical = vim.fn.keytrans(vim.keycode(key))
  if vim.fn.strchars(canonical) == 1 and not canonical:find("%c") then return canonical end
  name = canonical:match("^<(.*)>$")
  if not name or name:find("[<>]") or protected[canonical] then return end
  name = name:gsub("[CSMD]%-", "")
  if named[name] or name:match("^F%d+$") or vim.fn.strchars(name) == 1 and name ~= "\\" then
    return canonical
  end
end

local function selection(buf)
  local mode = api.nvim_get_mode().mode
  local kind = ({ v = "v", V = "V", s = "v", S = "V" })[mode]
  if not kind then return end
  local first, last = vim.fn.getpos("v"), vim.fn.getpos(".")
  local opts = { type = kind, exclusive = vim.o.selection == "exclusive" }
  local regions = vim.fn.getregionpos(first, last, vim.tbl_extend("force", opts, { eol = true }))
  if #regions == 0 then return end
  local start = regions[1][1]
  local lines = vim.fn.getregion(first, last, opts)
  local srow, scol = start[2] - 1, start[3] - 1
  local erow = srow + #lines - 1
  local ecol = #lines[#lines] + (#lines == 1 and scol or 0)
  if start[4] ~= 0 or erow >= api.nvim_buf_line_count(buf)
    or ecol > #api.nvim_buf_get_lines(buf, erow, erow + 1, false)[1]
  then
    return
  end
  local text = table.concat(lines, "\n")
  if text == "" or table.concat(api.nvim_buf_get_text(buf, srow, scol, erow, ecol, {}), "\n") ~= text then return end
  return { srow = srow, scol = scol, erow = erow, ecol = ecol, text = text, original = text }
end

local function popup()
  local cmp, blink = package.loaded.cmp, package.loaded["blink.cmp"]
  return vim.fn.pumvisible() ~= 0
    or cmp and cmp.visible and cmp.visible()
    or blink and blink.is_visible and blink.is_visible()
end

local function native_tab(map, key)
  if map.buffer ~= 0 or not map.callback or (key ~= "<Tab>" and key ~= "<S-Tab>")
    or map.desc ~= "vim.snippet.jump if active, otherwise " .. key
  then
    return false
  end
  local source = debug.getinfo(map.callback, "S").source
  return source == "@vim/_defaults.lua" or source == "@vim/_core/defaults" or source == "@vim/_core/defaults.lua"
end

local function conflicts(key, maps)
  local raw = vim.keycode(key)
  for _, map in ipairs(maps) do
    for _, lhs in ipairs({ map.lhsraw or vim.keycode(map.lhs), map.lhsrawalt }) do
      if (vim.startswith(lhs, raw) or vim.startswith(raw, lhs)) and not native_tab(map, key) then return true end
    end
  end
  return false
end

local function dispatch(actions, key, tab)
  local snippets = require("typst.snippets")
  local menu = popup()
  if not menu and not (snippets.external_active and snippets.external_active()) then
    for _, action in ipairs(actions) do
      if action(snippets) then return end
    end
  end
  if tab and not menu and vim.snippet.active({ direction = tab }) then
    vim.snippet.jump(tab)
  elseif key then
    api.nvim_feedkeys(vim.keycode(key), "in", false)
  end
end

function M.detach(buf)
  buf = buf and buf ~= 0 and buf or api.nvim_get_current_buf()
  local state = installed[buf]
  if not state then return end
  installed[buf] = nil
  if not api.nvim_buf_is_valid(buf) then return end
  for mode, plans in pairs(state.maps) do
    for _, map in ipairs(api.nvim_buf_get_keymap(buf, mode)) do
      local plan = plans[map.lhs]
      if plan and plan.callback == map.callback then
        vim.keymap.del(mode, map.lhs, { buffer = buf })
      end
    end
  end
end

function M.status(buf)
  local state = installed[buf and buf ~= 0 and buf or api.nvim_get_current_buf()]
  return { skipped = state and vim.deepcopy(state.skipped) or {} }
end

local actions = {
  { "fraction", "Fraction", "fraction", "/" },
  { "inner", "Inner", "matrix" },
  { "row", "Row", "matrix", "<CR>" },
  { "cell", "Cell", "matrix", "<Tab>" },
  { "exit", "Exit", "matrix", "<S-CR>" },
  { "forward", "Forward", "tabout", "<Tab>" },
  { "backward", "Backward", "tabout", "<S-Tab>" },
}

function M.attach(buf, rules, options)
  buf = buf and buf ~= 0 and buf or api.nvim_get_current_buf()
  M.detach(buf)
  local settings = require("typst.config").get(buf)
  local editing = settings.editing or {}
  local keys = editing.keys or {}
  local defaults = (settings.mappings or {}).enabled ~= false
  local state = { maps = {}, skipped = {} }
  installed[buf] = state

  local function add(mode, lhs, action, desc, plug)
    if not lhs or not (defaults or plug) then return end
    local plans = state.maps[mode] or {}
    state.maps[mode] = plans
    local plan = plans[lhs] or { actions = {}, desc = desc, key = not plug and lhs or nil }
    plans[lhs] = plan
    table.insert(plan.actions, action)
  end

  local function key_for(name, default)
    local key = M.normalize(keys[name] or default)
    if not options.tab and keys[name] == nil and (key == "<Tab>" or key == "<S-Tab>") then return end
    return key
  end

  local function edit(name, key)
    return function() return require("typst.editing").run(name, key) end
  end

  local function edit_maps(mode, name, label, key)
    local action = edit(name)
    add(mode, key, action, "Typst: " .. label)
    add(mode, "<Plug>(TypstMath" .. label .. ")", action, "Typst: " .. label, true)
  end

  if editing.enabled and editing.auto_delete then edit_maps("i", "delete", "Delete", key_for("delete", "<BS>")) end

  if options.enabled then
    local keyed, visual = {}, {}
    for _, rule in ipairs(rules) do
      local key = M.normalize(rule.triggerKey or (rule.visual and rule.trigger))
      if key and rule.visual then
        local entry = visual[key] or {}
        entry.direct = entry.direct or rule.triggerKey ~= nil or options.visual_keys
        entry.label = entry.label or rule.description or ("Wrap selection with " .. key)
        visual[key] = entry
      elseif key then
        keyed[key] = true
      end
    end
    for key in pairs(keyed) do
      add("i", key, function(snippets) return snippets.expand(key) end, "Typst: expand keyed snippet")
    end
    for key, entry in pairs(visual) do
      local function wrap(snippets)
        local range = selection(buf)
        return range ~= nil and snippets.visual(key, range)
      end
      local plug = "<Plug>(TypstSnippetVisual-" .. key:gsub("<", "<lt>") .. ")"
      -- Never hijack printable characters in Select mode (they replace snippet placeholders).
      local printable = vim.fn.strchars(key) == 1 or key == "<lt>" or key == "<Space>"
      for _, mode in ipairs({ "x", "s" }) do
        if entry.direct and (mode == "x" or not printable) then
          add(mode, key, wrap, "Typst: " .. entry.label)
        end
        add(mode, plug, wrap, "Typst: " .. entry.label, true)
      end
    end
    local function expand(snippets) return snippets.expand() end
    add("i", key_for("expand", "<Tab>"), expand, "Typst: expand snippet")
    add("i", "<Plug>(TypstSnippetExpand)", expand, "Typst: expand snippet", true)
    for _, jump in ipairs({ { "next", "Next", "<Tab>", 1 }, { "prev", "Prev", "<S-Tab>", -1 } }) do
      local name, label, key, direction = unpack(jump)
      local function move(snippets) return snippets.jump(direction) end
      for _, mode in ipairs({ "i", "s" }) do
        add(mode, key_for(name, key), move, "Typst: " .. name .. " snippet stop")
        add(mode, "<Plug>(TypstSnippet" .. label .. ")", move, "Typst: " .. name .. " snippet stop", true)
      end
    end
  end

  if editing.enabled then
    for _, action in ipairs(actions) do
      local name, label, option, key = unpack(action)
      if editing[option] then
        local lhs = name == "inner" and keys.inner == nil and key_for("cell", "<Tab>") or key_for(name, key)
        edit_maps("i", name, label, lhs)
      end
    end
    if editing.matrix then edit_maps("n", "open_row", "OpenRow", key_for("open_row")) end
    if editing.tabout then
      local closers = keys.close == nil and editing.closers or { keys.close }
      for _, close in ipairs(closers or {}) do
        local key = M.normalize(close)
        if key then
          local char = key == "<lt>" and "<" or key
          local overtype = edit("close", char)
          add("i", key, overtype, "Typst: overtype closing delimiter")
          add("i", "<Plug>(TypstMathClose-" .. key:gsub("<", "<lt>") .. ")", overtype,
            "Typst: overtype closing delimiter", true)
        end
      end
    end
  end

  for mode, plans in pairs(state.maps) do
    local global = api.nvim_get_keymap(mode)
    local local_maps = api.nvim_buf_get_keymap(buf, mode)
    for lhs, plan in pairs(plans) do
      if conflicts(lhs, global) or conflicts(lhs, local_maps) then
        table.insert(state.skipped, { mode = mode, key = lhs, reason = "existing mapping" })
      else
        local tab
        if mode == "i" or mode == "s" then
          for _, map in ipairs(global) do
            if native_tab(map, lhs) then tab = lhs == "<Tab>" and 1 or -1; break end
          end
        end
        plan.callback = function() dispatch(plan.actions, plan.key, tab) end
        vim.keymap.set(mode, lhs, plan.callback, { buffer = buf, silent = true, desc = plan.desc })
      end
    end
  end
end

return M
