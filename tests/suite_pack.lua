local api = vim.api
local rules = require("typst.snippet_rules")
local buf = api.nvim_create_buf(false, true)
local previous = api.nvim_get_current_buf()
api.nvim_set_current_buf(buf)
local expressions = {}

local function expand(body)
  assert(body, "missing replacement")
  vim.snippet.stop()
  api.nvim_buf_set_lines(buf, 0, -1, false, { "" })
  api.nvim_win_set_cursor(0, { 1, 0 })
  vim.snippet.expand(body)
  vim.snippet.stop()
  return table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
end

local function match(rule, input, suffix)
  return rules.match(rule, input, suffix or "$")
end

local samples = {
  ["Square"] = "(a+b)sr",
  ["Cube"] = "alpha cb",
  ["Power"] = "theta.alt rd",
  ["Inverse"] = "x invs",
  ["Complex conjugate"] = "xconj",
  ["Text subscript"] = "xsts",
  ["Dagger"] = "xdag",
  ["Bold operand"] = "alpha.,",
  ["Numeric subscript"] = "dot(arrow(a))3",
  ["Continue numeric subscript"] = "dot(arrow(a))_34",
  ["Nth root"] = "12rt",
  ["Higher partial derivative"] = "par3",
  ["Partial derivative of typed variables"] = "payx",
  ["Identity matrix (1–9)"] = "iden1",
  ["Identity matrix (1–12)"] = "iden4",
}

local expected = {
  ["(a+b)sr"] = "(a+b)^2",
  ["alpha cb"] = "alpha^3",
  ["theta.alt rd"] = "theta.alt^(n)",
  ["dot(arrow(a))3"] = "dot(arrow(a))_3",
  ["dot(arrow(a))_34"] = "dot(arrow(a))_(34)",
  ["xhat"] = "hat(x)",
  ["xddot"] = 'accent(x, "¨")',
  ["alpha.,"] = "bold(alpha)",
  ["iden1"] = "mat(1)",
  ["iden4"] = "mat(1, 0, 0, 0; 0, 1, 0, 0; 0, 0, 1, 0; 0, 0, 0, 1)",
  ["payx"] = "frac(partial y, partial x)",
  ["par3"] = "frac(partial^3 y, partial x^3)",
  ["parn"] = "frac(partial^n y, partial x^n)",
  ["dint"] = "integral_0^1 f(x) thin dif x",
  ["oint"] = "integral.cont_C f thin dif s",
  ["iint"] = "integral.double_D f(x, y) thin dif A",
  ["iiint"] = "integral.triple_V f(x, y, z) thin dif V",
  ["xii"] = "x_i",
}
local greek = {
  ["@a"] = "alpha", ["@b"] = "beta", ["@g"] = "gamma", ["@G"] = "Gamma",
  ["@d"] = "delta", ["@D"] = "Delta", ["@e"] = "epsilon", [":e"] = "epsilon.alt",
  ["@z"] = "zeta", ["@t"] = "theta", ["@T"] = "Theta", [":t"] = "theta.alt",
  ["@i"] = "iota", ["@k"] = "kappa", ["@l"] = "lambda", ["@L"] = "Lambda",
  ["@s"] = "sigma", ["@S"] = "Sigma", ["@u"] = "upsilon", ["@U"] = "Upsilon",
  ["@o"] = "omega", ["@O"] = "Omega", ome = "omega", Ome = "Omega",
}
local checked = {}
local function verify(input, output)
  assert(output == expected[input], ("%s => %q, expected %q"):format(input, output, expected[input]))
  checked[input] = true
end
expected = vim.tbl_extend("force", expected, greek)

for _, definition in ipairs(require("typst.suite")) do
  local rule = rules.prepare(definition)
  assert(rule.pack == "suite")
  local input = rule.trigger
  if rule.regex then
    input = samples[rule.description]
    if not input and rule.description:match(" accent$") then
      input = "x" .. rule.description:match("^(%a+)")
    end
    assert(input, rule.trigger)
  end
  if rule.trigger == "mk" and rule.options:find("T", 1, true) then
    local content = { type = function() return "content" end }
    assert(expand(rules.render(rule, nil, { node = content })) == "$x$")
    local string = { type = function() return "string" end }
    assert(not rules.render(rule, nil, { node = string }))
  elseif rule.trigger == "dm" then
    api.nvim_buf_set_lines(buf, 0, -1, false, { "- dm" })
    local info = { row = 0, buf = buf, range = { scol = 2, ecol = 4 } }
    assert(expand(rules.render(rule, nil, info)) == "$\n  x\n  $")
    api.nvim_buf_set_lines(buf, 0, -1, false, { "- prose dm" })
    info.range = { scol = 8, ecol = 10 }
    assert(expand(rules.render(rule, nil, info)) == "\n  $\n  x\n  $")
    api.nvim_buf_set_lines(buf, 0, -1, false, { "dm followed by prose" })
    info.range = { scol = 0, ecol = 2 }
    assert(not rules.render(rule, nil, info))
    expressions[#expressions + 1] = "- $\n  x\n  $"
  else
    local captures = not rule.visual and assert(match(rule, input), input) or nil
    local replacement = assert(rules.render(rule, captures, { selection = "x + y" }), input)
    local result = expand(replacement)
    if expected[input] then verify(input, result) end
    assert(result ~= "" and result ~= input, input)
    if rule.trigger == "mk" then
      assert(result == "$x$")
      expressions[#expressions + 1] = result
    else
      if input == "_" then result = "x" .. result end
      expressions[#expressions + 1] = "$ " .. result .. " $"
    end
    if rule.description == "Numeric subscript" then
      assert(expand(rules.render(rule, assert(match(rule, "x3")))) == "x_3")
      assert(expand(rules.render(rule, assert(match(rule, "alpha3")))) == "alpha_3")
      assert(expand(rules.render(rule, assert(match(rule, "sin3")))) == "sin 3")
      assert(not rules.render(rule, assert(match(rule, "someName3"))))
    elseif rule.description == "Continue numeric subscript" then
      assert(expand(rules.render(rule, assert(match(rule, "x_34")))) == "x_(34)")
      assert(expand(rules.render(rule, assert(match(rule, "x_(34)5")))) == "x_(345)")
    elseif rule.description == "Identity matrix (1–12)" then
      assert(not rules.render(rule, assert(match(rule, "iden0"))))
      assert(not rules.render(rule, assert(match(rule, "iden13"))))
    elseif rule.trigger == "tayl" then
      assert(replacement:find("${1:f}", 1, true) and replacement:find("${1}", 1, true))
      assert(replacement:find("${3:h}", 1, true) and replacement:find("${3}", 1, true))
    end
  end
end
for input in pairs(expected) do assert(checked[input], input) end

-- Native tokens and prefixes stay available while the pack is enabled.
for token in ([[+- -+ ... === != >= <= >> << <-> -> => deg prop exists exp log ln Re Im det
sin cos tan cot sec csc arcsin arccos arctan]]):gmatch("%S+") do
  expressions[#expressions + 1] = "$ " .. token .. " $"
end

api.nvim_set_current_buf(previous)
api.nvim_buf_delete(buf, { force = true })
local cli = vim.env.TYPST_TEST_TYPST
if cli and vim.fn.executable(cli) == 1 then
  local source = table.concat(expressions, "\n\n")
  local result = vim.system({ cli, "compile", "--format", "pdf", "-", "-" }, { stdin = source }):wait()
  assert(result.code == 0, result.stderr)
end
