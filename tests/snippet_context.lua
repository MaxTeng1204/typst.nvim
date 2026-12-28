local api = vim.api
local scopes = require("typst.snippet_context")
local context = require("typst.context")
local buf = api.nvim_create_buf(false, false)
api.nvim_buf_call(buf, function()
  vim.cmd("noautocmd setlocal filetype=typst noswapfile")
end)
local original_root = context.root
local ticks = string.rep(string.char(96), 3)
local root = vim.fn.tempname()

local function source(text)
  api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(text, "\n", { plain = true }))
end

local function check(rule, target, cache, manual)
  for i, line in ipairs(api.nvim_buf_get_lines(buf, 0, -1, false)) do
    local start, finish = line:find(target, 1, true)
    if start then
      return scopes.check(rule, buf, i - 1, start - 1, i - 1, finish, cache, manual)
    end
  end
  error("Missing test target: " .. target)
end

local ok, failure = pcall(function()
  assert(scopes.prepare(buf, {}))
  assert(scopes.prepare(buf, { includedPaths = {} }))
  assert(not scopes.prepare(buf, { includedPaths = "**/*.typ" }))
  assert(scopes.prepare(buf, { includedPaths = function(info) return info.buf == buf and info.path == "" end }))

  vim.fn.mkdir(root .. "/notes/statistics", "p")
  vim.fn.writefile({}, root .. "/.typst.nvim.toml")
  api.nvim_buf_set_name(buf, vim.fs.joinpath(assert(vim.uv.fs_realpath(root)), "notes", "statistics", "snippet-test.typ"))
  assert(scopes.prepare(buf, { includedPaths = "**/statistics/*.typ" }))
  assert(scopes.prepare(buf, { includedPaths = { "physics/*.typ", "**/statistics/*" } }))
  assert(scopes.prepare(buf, { includedPaths = api.nvim_buf_get_name(buf) }))
  assert(not scopes.prepare(buf, { includedPaths = "**/physics/*" }))
  assert(scopes.prepare(buf, { includedPaths = function(info)
    return info.path == "notes/statistics/snippet-test.typ"
  end }))
  assert(scopes.prepare(buf, { includedPaths = { "never.typ", function(info)
    return info.path == "notes/statistics/snippet-test.typ"
  end } }))
  api.nvim_buf_set_name(buf, "")

  context.root = function() return nil end
  source("trigger")
  assert(check({}, "trigger", nil, true))
  assert(not check({}, "trigger"))
  assert(not check({ options = "t" }, "trigger", nil, true))
  context.root = original_root
  if not context.root(buf) then return end

  local cases = {
    { "trigger", "t", "m" },
    { "$trigger$", "mn", "Mt" },
    { "$ trigger $", "M", "n" },
    { "$\n trigger\n$", "M", "t" },
    { "$ trigger", "M", "t" },
    { "$trigger", "n", "t" },
    { "$ \"trigger\" $", "T", "mt" },
    { "$ #text[trigger] $", "T", "m" },
    { "$ #text(fill: red)[trigger] $", "T", "m" },
    { "#block[trigger]", "t", "m" },
    { string.char(96) .. "trigger" .. string.char(96), "C", "c" },
    { ticks .. "lua\ntrigger\n" .. ticks, "c", "mC" },
    { ticks .. "lua\n$trigger$\n" .. ticks, "c", "m" },
  }
  for _, case in ipairs(cases) do
    source(case[1])
    assert(check({ options = case[2] }, "trigger"), "Expected match: " .. case[1] .. " (" .. case[2] .. ")")
    assert(not check({ options = case[3] }, "trigger"), "Unexpected match: " .. case[1] .. " (" .. case[3] .. ")")
  end
  assert(check({ language = "lua" }, "trigger"))
  assert(not check({ language = "Lua" }, "trigger"))
  assert(not check({}, "trigger"))
  assert(check({}, "trigger", nil, true))
  for _, text in ipairs({
    "// trigger", "/* trigger */", "@trigger", "<trigger>", "https://example.org/trigger", '#let v = "trigger"',
    "$ #foo(trigger) $", '$ #foo("trigger") $', "$ x + (trigger", ticks .. "lua\nprint(7)\ntrigger",
  }) do
    source(text)
    assert(not check({}, "trigger"), "Protected source matched: " .. text)
  end

  source("one /* trigger */ two")
  assert(not check({ options = "t" }, "one /* trigger */ two"))
  source("$trigger$")
  assert(not check({}, "trigger$"))
  source("prefix $ ")
  assert(scopes.check({ options = "M" }, buf, 0, 9, 0, 9))
  source("prefix $trigger")
  assert(check({ options = "tm" }, "trigger"))

  source("$outer(aa, inner(trigger), zz)$")
  assert(check({ options = "m", includedMacros = { "inner" } }, "trigger"))
  assert(not check({ options = "m", includedMacros = { { name = "outer" } } }, "trigger"))
  assert(not check({ options = "m", excludedMacros = { { name = "outer", arguments = { 1 } } } }, "trigger"))
  assert(check({ options = "m", excludedMacros = { "outer" } }, "trigger"))
  assert(not check({ options = "m", excludedEnvironments = { "outer" } }, "trigger"))
  source("$left + hidden(trigger) + right$")
  assert(check({ options = "m" }, "left + hidden(trigger) + right"))
  assert(not check({ options = "m", excludedMacros = { "hidden" } }, "left + hidden(trigger) + right"))
  source("#a.b(aa, named: [trigger])")
  assert(check({ options = "t", includedMacros = { { name = "a.b", arguments = { 1 } } } }, "trigger"))
  source("#box(aa,)[old][trigger]")
  assert(check({ options = "t", includedMacros = { { name = "box", arguments = { 2 } } } }, "trigger"))
  assert(not check({ options = "t", includedMacros = { { name = "box", arguments = { 1 } } } }, "trigger"))
  source("#figure[$trigger$]")
  assert(check({ options = "m" }, "trigger"))
  assert(not check({ options = "m", excludedEnvironments = { "figure" } }, "trigger"))

  source("$mark(x, trigger)$")
  local options = { text_macros = { { name = "mark", arguments = { 1 } } } }
  assert(check({ options = "Tn" }, "trigger", { options = options }))
  assert(not check({ options = "m" }, "trigger", { options = options }))
  assert(check({ options = "m" }, "x", { options = options }))
  options = { restricted_macros = { { name = "mark", arguments = { 1 } } } }
  assert(not check({ options = "m" }, "trigger", { options = options }))
  assert(check({ options = "m", includedMacros = { { name = "mark" } } }, "trigger", { options = options }))

  source(ticks .. "equations\nouter(trigger)\n" .. ticks)
  options = { math_languages = { "equations" } }
  assert(check({ options = "M", includedMacros = { "outer" } }, "trigger", { options = options }))
  assert(not check({ options = "M" }, "trigger"))
  source(ticks .. 'sample\n$trigger$ // protected\n' .. ticks)
  options = { typst_languages = { "sample" } }
  assert(check({ options = "n" }, "trigger", { options = options }))
  assert(not check({ options = "t" }, "protected", { options = options }))

  source("unsaved trigger")
  local count, parses = 0, 0
  context.root = function(...)
    parses = parses + 1
    return original_root(...)
  end
  local accept = function(info)
    count = count + 1
    assert(info.buf == buf and info.path == "" and info.node:type() == "text")
    assert(info.ctx.mode == "t" and info.row == 0 and info.range.ecol == 15)
    return true
  end
  local deny = function() return false end
  local cache = {}
  assert(check({ context = { deny, accept } }, "trigger", cache))
  assert(check({ context = accept }, "trigger", cache))
  assert(not check({ context = deny }, "trigger", cache))
  assert(count == 1 and parses == 1)
end)

context.root = original_root
api.nvim_buf_delete(buf, { force = true })
vim.fn.delete(root, "rf")
assert(ok, failure)
