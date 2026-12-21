local rules = require("typst.snippet_rules")

local function equal(expected, actual)
  assert(vim.deep_equal(expected, actual), "expected " .. vim.inspect(expected) .. ", got " .. vim.inspect(actual))
end

local function rejects(definition, detail, variables)
  local ok, err = pcall(rules.prepare, definition, variables)
  assert(not ok and tostring(err):find(detail, 1, true), tostring(err))
end

local definition = {
  trigger = "demo", replacement = { rules.text_node("hello") },
  options = "twAU", priority = -3, triggerKey = "Ctrl-a",
  includedMacros = { { name = "text", arguments = { 0, 1 } } },
  includedPaths = { "**/notes/*.typ", function() return true end },
}
local demo = rules.prepare(definition)
assert(demo.pack == "custom" and demo.auto and demo.word and demo.skip_undo and not demo.regex and not demo.visual)
equal("Ctrl-a", demo.triggerKey)
equal(-3, demo.priority)
demo.replacement[1].text = "copy"
demo.includedMacros[1].arguments[1] = 4
equal("hello", definition.replacement[1].text)
equal(0, definition.includedMacros[1].arguments[1])
equal({ [0] = "demo" }, rules.match(demo, "a.demo", ","))
for _, pair in ipairs({ { "prefixdemo", "" }, { "αdemo", "." }, { "demo", "β" }, { "demoX", "" }, { [[\demo]], "" } }) do
  equal(nil, rules.match(demo, pair[1], pair[2]))
end
equal({ [0] = "demo" }, rules.match(demo, [[\\demo]], ""))
equal({ [0] = "demo" }, rules.match(demo, "x·demo", "·", "·"))
equal(nil, rules.match(demo, "x.demo", "·", "·"))
equal(nil, rules.match(demo, "x·demo", ",", "·"))
equal({ [0] = "demo" }, rules.match(demo, "x.demo", ",", ""))
equal(nil, rules.prepare({ trigger = "ok", triggerKey = "", replacement = "" }).triggerKey)
equal(0, rules.prepare({ trigger = "ok", replacement = "" }).priority)

local named = rules.prepare({
  trigger = [=[(?:id-)(?<base>[A-Za-z])(\d)]=],
  options = "rA", flags = "i", replacement = "[[base]]_[[1]] = ${0:[[0]]}",
})
local found = rules.match(named, "before ID-X2", ".")
equal({ [0] = "ID-X2", "X", "2", base = "X", groups = { base = "X" } }, found)
equal("X_2 = ${1:X}", rules.render(named, found))
equal(nil, rules.match(named, "before ID-X2 again"))
equal(nil, rules.match(named, [[\id-X2]]))
equal(nil, rules.match(rules.prepare({ trigger = "a*", replacement = "no", options = "r" }), "b"))
local optional = rules.prepare({ trigger = "(a)?(b)", replacement = "[[0]]![[1]]", options = "r" })
equal("!b", rules.render(optional, rules.match(optional, "b")))

local variable = rules.prepare({ trigger = "(${GREEK})(${TAIL})", options = "r", replacement = "[[1]]:[[0]]" },
  { ["${TAIL}"] = "(?:end|last)" })
equal("last:alpha", rules.render(variable, rules.match(variable, "alphalast")))
equal("${UNDEFINED}", rules.prepare({ trigger = "${UNDEFINED}", replacement = "" }).trigger)
equal("custom", rules.prepare({ trigger = "${GREEK}", replacement = "" }, { GREEK = "custom" }).trigger)

local mirrored = rules.prepare({ trigger = "m", replacement = [=[\$5 $0 -> ${0:{x}} / ${2:keep \} literal \\} $2]=] })
equal([=[\$5 ${1:{x\}} -> ${1} / ${3:keep \} literal \\} ${3}]=], rules.render(mirrored, { [0] = "m" }))
equal([=[${1:{x\}} ${1}]=], rules.render(rules.prepare({
  trigger = "x", replacement = { rules.tabstop_node(0, "{x}"), rules.text_node(" "), rules.tabstop_node(0) },
}), { [0] = "x" }))

local info = { row = 2, col = 4, selection = [=[\$2}]=], original = "original" }
local visual = rules.prepare({
  trigger = "λ", options = "mv",
  replacement = function(selection, context)
    equal(info.selection, selection)
    assert(context == info)
    return { rules.capture_node("${VISUAL}"), rules.capture_node("VISUAL_ORIGINAL"), rules.capture_node("missing", "$0") }
  end,
})
equal([=[\\\$2\}original\$0]=], rules.render(visual, nil, info))
equal([=[\\\$2\}]=], rules.render(rules.prepare({ triggerKey = "<C-y>", options = "v", replacement = "${VISUAL}" }), nil, info))
assert(rules.prepare({ trigger = "x", options = "mA", replacement = "${VISUAL}" }).visual)
assert(not rules.prepare({ trigger = "x", replacement = [[\${VISUAL}]] }).visual)
equal(nil, rules.render(rules.prepare({ trigger = "x", replacement = function() return false end }), { [0] = "x" }))
local refused = rules.prepare({ trigger = "x", replacement = function() error("callback error") end })
local ok, err = pcall(rules.render, refused, { [0] = "x" })
assert(not ok and err:find("callback error", 1, true))

local raw_after = rules.prepare({
  trigger = "yes", triggerAfter = "!", options = "w",
  replacement = function(trigger, context)
    equal("yes", trigger)
    equal("!", context.triggerAfter)
    return "[[1]][[0]]"
  end,
})
local raw_match = rules.match(raw_after, "say yes", "! later")
equal("!", raw_match.after)
equal("!yes", rules.render(raw_after, raw_match))
equal(nil, rules.match(raw_after, "say yes", "too late!"))
equal(nil, rules.match(raw_after, "say yes", "!word"))

local rx_after = rules.prepare({
  trigger = "(?<left>a)", triggerAfter = "(?<right>b)(c)", options = "r",
  replacement = function(match, context)
    equal({ [0] = "bc", "b", "c", groups = { right = "b" } }, context.triggerAfter)
    equal("a", match[0])
    equal("bc", match.after)
    return { rules.capture_node("right"), rules.capture_node(2), rules.capture_node(0) }
  end,
})
local rx_match = rules.match(rx_after, "a", "bc!")
equal("b", rx_match[2])
equal("c", rx_match[3])
equal("bca", rules.render(rx_after, rx_match))
equal(nil, rules.match(rx_after, "a", "!bc"))
local lookahead = rules.prepare({ trigger = "a", triggerAfter = "%(bc)@=", options = "r", replacement = "" })
equal("", rules.match(lookahead, "a", "bc!").after)
equal(nil, rules.match(lookahead, "a", "b!"))

rejects({ trigger = "x", options = "rz", replacement = "" }, "unknown")
rejects({ trigger = "x", options = "rv", replacement = "" }, "mutually exclusive")
rejects({ trigger = "xx", options = "v", replacement = "" }, "single character")
rejects({ trigger = "x", triggerKey = "<C-x>", options = "v", replacement = "" }, "either")
rejects({ trigger = "x", flags = "i", replacement = "" }, "require a regex")
rejects({ trigger = "x", flags = "iv", options = "r", replacement = "" }, "unsupported regex flag")
rejects({ trigger = "(?<x>a)(?<x>b)", options = "r", replacement = "" }, "duplicate")
rejects({ trigger = "[a", options = "r", replacement = "" }, "unclosed")
rejects({ trigger = "(a", options = "r", replacement = "" }, "invalid snippet regex")
rejects({ trigger = "x", priority = math.huge, replacement = "" }, "finite")
rejects({ trigger = "x", replacement = "${0:unfinished" }, "unclosed")
rejects({ trigger = "x", replacement = { { kind = "tabstop", index = -1 } } }, "index")
rejects({ trigger = "x", triggerAfter = "b", options = "v", replacement = "" }, "non-visual")
rejects({ trigger = "${BAD}", replacement = "" }, "variable BAD", { BAD = false })

local previous = vim.api.nvim_get_current_buf()
local scratch = vim.api.nvim_create_buf(false, true)
vim.api.nvim_set_current_buf(scratch)
local native = rules.prepare({ trigger = "x", replacement = [=[\$5 ${0:{α}} / $0 \\]=] })
vim.snippet.expand(rules.render(native, { [0] = "x" }))
equal([=[$5 {α} / {α} \]=], vim.api.nvim_get_current_line())
assert(vim.snippet.active())
vim.snippet.stop()
vim.api.nvim_set_current_buf(previous)
vim.api.nvim_buf_delete(scratch, { force = true })
