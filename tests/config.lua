local config = require("typst.config")

local defaults = config.get()
assert(defaults.profile == "default")
assert(defaults.snippets.enabled and not defaults.snippets.auto and not defaults.math.enabled)
assert(not defaults.snippets.tab and not defaults.snippets.visual_keys and not defaults.editing.enabled)
assert(defaults.preview.enabled and not defaults.preview.autostart and defaults.preview.backend == "browser")
assert(defaults.lsp.enabled and defaults.mappings.prefix == "<localleader>t")
assert(vim.deep_equal(defaults.snippets.packs, { "math", "greek", "calculus" }))

local options = {
  profile = "lecture",
  profiles = { thesis = { snippets = { packs = { "calculus" } }, preview = { backend = "skim" } } },
  snippets = { auto = false },
}
local lecture = config.setup(options)
assert(lecture.profile == "lecture" and lecture.math.enabled and not lecture.snippets.auto)
assert(vim.deep_equal(config.names(), { "default", "lecture", "suite", "thesis" }))

options.profiles.thesis.snippets.packs[1] = "changed"
local thesis = config.switch("thesis")
assert(thesis.profile == "thesis" and not thesis.math.enabled and not thesis.snippets.auto)
assert(vim.deep_equal(thesis.snippets.packs, { "calculus" }) and thesis.preview.backend == "skim")
assert(config.switch("default").preview.backend == "browser")

assert(vim.deep_equal(config.setup({ snippets = { packs = {} } }).snippets.packs, {}))
assert(vim.deep_equal(config.switch("lecture").snippets.packs, {}))

local suite = config.setup({ profile = "suite" })
assert(suite.editing.enabled and not suite.editing.fraction and suite.editing.matrix)
assert(suite.snippets.auto and suite.snippets.tab and suite.snippets.visual_keys)
assert(vim.deep_equal(suite.snippets.packs, { "math", "greek", "calculus", "suite" }))
assert(suite.math.enabled and suite.math.extended and suite.math.popup == nil and not suite.preview.autostart)
local replacement = function(text) return text .. "$0" end
local opts = {
  profile = "suite",
  profiles = {
    suite = {
      editing = { keys = { row = "<M-CR>", exit = "<C-CR>" } },
      math = { symbols = { alpha = "A", beta = "B" } },
      snippets = { variables = { NUMERATOR = "y" } },
    },
  },
  snippets = {
    auto = false, tab = false, variables = { ["${BASIS}"] = "x" }, definitions = { { trigger = "tw", replacement = replacement } },
    text_macros = { "text", { name = "custom", arguments = { 0, 2 } } }, files = { "/some rules.json" },
  },
  editing = { keys = { row = "", cell = "<M-Tab>" } },
  math = { reveal = "cursor", symbols = { beta = false } },
}
local overridden = config.setup(opts)
assert(not overridden.snippets.auto and not overridden.snippets.tab and overridden.snippets.definitions[1].replacement == replacement)
assert(overridden.snippets.variables["${BASIS}"] == "x" and overridden.snippets.files[1] == "/some rules.json")
assert(overridden.snippets.variables.NUMERATOR == "y")
assert(vim.deep_equal(overridden.editing.keys, { row = "", exit = "<C-CR>", cell = "<M-Tab>" }))
assert(vim.deep_equal(overridden.math.symbols, { alpha = "A", beta = false }) and overridden.math.reveal == "cursor")

local buf, other = vim.api.nvim_get_current_buf(), vim.api.nvim_create_buf(false, true)
assert(config.toggle_math(buf) == false)
assert(config.suite(buf, false) == false)
local disabled = config.get(buf)
assert(disabled.snippets.enabled and not disabled.snippets.auto and not disabled.snippets.tab and not disabled.math.enabled)
assert(not vim.tbl_contains(disabled.snippets.packs, "suite"))
assert(config.suite_enabled(other) and config.get(other).math.enabled)
assert(config.suite(buf, true) and config.get(buf).editing.enabled)
assert(not config.get(buf).snippets.auto and not config.get(buf).math.enabled)
assert(config.setup().profile == "default" and not config.suite_enabled(buf))
assert(config.suite(buf, true) and config.get(buf).snippets.auto and not config.get(buf).math.enabled)
assert(not config.get(other).snippets.auto and config.get(other).profile == "default")
vim.api.nvim_buf_delete(other, { force = true })

local current = config.get()
local function rejects(opts, field)
  local ok, err = pcall(config.setup, opts)
  assert(not ok and err:find(field, 1, true), tostring(err))
  assert(config.get() == current)
end

rejects(false, "typst options")
rejects({ profile = "missing" }, "unknown typst profile")
rejects({ profiles = { bad = { preview = { update = "wrong" } } } }, "typst.profiles.bad.preview.update")
rejects({ snippets = { packs = { [2] = "math" } } }, "typst.snippets.packs")
rejects({ snippets = { packs = { false } } }, "typst.snippets.packs[1]")
rejects({ snippets = { definitions = { true } } }, "typst.snippets.definitions[1]")
rejects({ snippets = { definitions = { { trigger = "tw", options = "rv", replacement = "$0" } } } }, "typst.snippets.definitions[1]")
rejects({ snippets = { text_macros = { { name = "op", arguments = { -1 } } } } }, "typst.snippets.text_macros[1]")
rejects({ snippets = { variables = { [1] = "x" } } }, "typst.snippets.variables.1")
rejects({ snippets = { recursion = 17 } }, "typst.snippets.recursion")
rejects({ preview = { enabled = "yes" } }, "typst.preview.enabled")
rejects({ math = { unknown = true } }, "typst.math.unknown")
rejects({ math = { symbols = { alpha = true } } }, "typst.math.symbols.alpha")
rejects({ editing = { keys = { unknown = "<CR>" } } }, "typst.editing.keys.unknown")
rejects({ editing = { keys = { row = "<invalid>" } } }, "typst.editing.keys.row")
assert(not pcall(config.switch, "missing") and config.get() == current)

assert(config.setup().profile == "default")
assert(vim.deep_equal(config.names(), { "default", "lecture", "suite" }))

local typst = require("typst")
local notify = vim.notify
local buf = vim.api.nvim_create_buf(false, false)
vim.api.nvim_set_current_buf(buf)
vim.notify = function() end
local function setup(key, mappings, profile)
  typst.setup({ profile = profile, lsp = { enabled = false }, editing = { keys = { row = key } }, mappings = { enabled = mappings } })
end
setup("<F9>", true)
vim.bo.filetype = "typst"
typst.attach(buf)
assert(vim.deep_equal(vim.fn.getcompletion("Typst suite en", "cmdline"), { "enable" }))
assert(vim.deep_equal(vim.fn.getcompletion("Typst math b", "cmdline"), { "box" }))
assert(vim.deep_equal(vim.fn.getcompletion("Typst snippets re", "cmdline"), { "reload" }))
assert(vim.deep_equal(vim.fn.getcompletion("Typst snippets ed", "cmdline"), { "edit" }))
vim.cmd("Typst suite enable")
assert(config.suite_enabled(buf) and vim.fn.maparg("<F9>", "i") ~= "")
vim.cmd("Typst math toggle")
assert(config.get(buf).math.enabled)
vim.cmd("Typst suite disable")
assert(not config.suite_enabled(buf) and config.get(buf).math.enabled and vim.fn.maparg("<F9>", "i") == "")
vim.cmd("Typst suite toggle")
assert(config.suite_enabled(buf))
setup("<F9>", true, "suite")
setup("<F10>", true, "suite")
assert(vim.fn.maparg("<F9>", "i") == "" and vim.fn.maparg("<F10>", "i") ~= "")

local expand, reload = typst.snippets.expand, typst.snippets.reload
local count = 0
local function explicit(...)
  assert(select("#", ...) == 0)
  count = count + 1
end
typst.snippets.expand, typst.snippets.reload = explicit, explicit
vim.cmd("Typst snippets expand")
vim.cmd("Typst snippets reload")
typst.snippets.expand, typst.snippets.reload = expand, reload
assert(count == 2)

setup("<F10>", false, "suite")
assert(vim.fn.maparg("<F10>", "i") == "")
vim.notify = notify
vim.api.nvim_buf_delete(buf, { force = true })
typst.setup({})
