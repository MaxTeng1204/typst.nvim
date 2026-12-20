local config = require("typst.config")

local defaults = config.get()
assert(defaults.profile == "default")
assert(defaults.snippets.enabled and not defaults.snippets.auto and not defaults.math.enabled)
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
assert(vim.deep_equal(config.names(), { "default", "lecture", "thesis" }))

options.profiles.thesis.snippets.packs[1] = "changed"
local thesis = config.switch("thesis")
assert(thesis.profile == "thesis" and not thesis.math.enabled and not thesis.snippets.auto)
assert(vim.deep_equal(thesis.snippets.packs, { "calculus" }) and thesis.preview.backend == "skim")
assert(config.switch("default").preview.backend == "browser")

assert(vim.deep_equal(config.setup({ snippets = { packs = {} } }).snippets.packs, {}))
assert(vim.deep_equal(config.switch("lecture").snippets.packs, {}))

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
rejects({ preview = { enabled = "yes" } }, "typst.preview.enabled")
rejects({ math = { unknown = true } }, "typst.math.unknown")
assert(not pcall(config.switch, "missing") and config.get() == current)

assert(config.setup().profile == "default")
assert(vim.deep_equal(config.names(), { "default", "lecture" }))
