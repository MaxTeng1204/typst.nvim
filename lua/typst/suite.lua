local rules = require("typst.snippet_rules")
local pack = {}

local function add(options, trigger, replacement, description, priority)
  pack[#pack + 1] = {
    pack = "suite", options = options, trigger = trigger, replacement = replacement,
    description = description, priority = priority,
  }
end

local function aliases(options, entries)
  for _, item in ipairs(entries) do
    add(options, unpack(item))
  end
end

local function line_at(info)
  return vim.api.nvim_buf_get_lines(info.buf, info.row, info.row + 1, false)[1]
end

add("tAw", "mk", [=[\$${0:x}\$$1]=], "Inline equation")
-- A Typst string cannot contain an equation. A content argument can.
add("TAw", "mk", function(_, info)
  local node = info.node
  while node do
    if node:type() == "string" then return end
    if node:type() == "content" then return [=[\$${0:x}\$$1]=] end
    node = node:parent()
  end
end, "Inline equation in content")
add("tAw", "dm", function(_, info)
  local line = line_at(info)
  if line:sub(info.range.ecol + 1):find("%S") then return end
  local before = line:sub(1, info.range.scol)
  local marker, body = before:match("^%s*([-+]%s+)(.*)$")
  if not marker then marker, body = before:match("^%s*(%d+%.%s+)(.*)$") end
  local continuation = marker and string.rep(" ", vim.fn.strdisplaywidth(marker)) or ""
  local leading = (body or before):find("%S") and "\n" .. continuation or ""
  return leading .. "\\$\n" .. continuation .. "${0:x}\n" .. continuation .. "\\$$1"
end, "Display equation")
add("nAw", "beg", "${0:abs}(${1:x})$2", "Math call")
add("MAw", "beg", "${0:abs}(\n\t${1:x}\n)$2", "Multiline math call")

local greek = {}
for name in ([[alpha beta gamma delta epsilon epsilon.alt zeta eta theta theta.alt iota kappa lambda
mu nu xi omicron pi rho sigma sigma.alt tau upsilon phi phi.alt chi psi omega
Gamma Delta Theta Lambda Xi Pi Sigma Upsilon Phi Psi Omega]]):gmatch("%S+") do
  greek[name] = true
end
aliases("mAw", {
  { "@a", "alpha" }, { "@b", "beta" }, { "@g", "gamma" }, { "@G", "Gamma" },
  { "@d", "delta" }, { "@D", "Delta" }, { "@e", "epsilon" }, { ":e", "epsilon.alt" },
  { "@z", "zeta" }, { "@t", "theta" }, { "@T", "Theta" }, { ":t", "theta.alt" },
  { "@i", "iota" }, { "@k", "kappa" }, { "@l", "lambda" }, { "@L", "Lambda" },
  { "@s", "sigma" }, { "@S", "Sigma" }, { "@u", "upsilon" }, { "@U", "Upsilon" },
  { "@o", "omega" }, { "@O", "Omega" },
})
-- Keep common words and prefixes of longer names available while typing.
aliases("mw", {
  { "and", "inter" },
  { "inn", "in" },
  { "set", "lr({ ${0:x} })$1" },
  { "trace", 'op("Tr")' },
  { "outer", "lr(| ${0:psi} chevron.r) lr(chevron.l $0 |)$1" },
  { "ox", "times.o" },
  { "pu", '${0:1} thin "${1:m/s}"$2', "Quantity and unit" },
  { "iso", 'attach("${2:He}", tl: ${0:4}, bl: ${1:2})$3', "Isotope" },
  { "ome", "omega" }, { "Ome", "Omega" }, { "nabl", "nabla" },
  { "para", "parallel" }, { "sq", "sqrt(${0:x})$1" },
  { "text", [["${0:text}"$1]] },
  { "prod", "product_(${0:i}=${1:1})^${2:N} $3" },
  { "sum", "sum_(${0:i}=${1:1})^${2:N} $3" },
  { "lim", "lim_(${0:n} -> ${1:infinity}) $2" },
  { "int", "integral ${0:f(x)} thin dif ${1:x}$2" },
  { "integral", "integral ${0:f(x)} thin dif ${1:x}$2" },
})

aliases("mAw", {
  { "ee", "e^(${0:x})$1" },
  { "bf", "bold(${0:x})$1" }, { "rm", "upright(${0:x})$1" },
  { "pmod", '(op("mod") ${0:n})$1' },
})
aliases("mw", {
  { '"', [["${0:text}"$1]], "Math string" },
  { "_", "_(${0:i})$1", "Subscript" },
  { "setminus", "without", "Set difference" },
  { "frac", "frac(${0:a}, ${1:b})$2", "Fraction" },
})
add("mA", "//", "frac(${0:a}, ${1:b})$2", "Fraction")
add("mrAw", [[([1-9][0-9]*)rt]], "root([[0]], ${0:x})$1", "Nth root")

local symbols = {}
for name in ([[infinity nabla emptyset forall exists exists.not subset subset.eq supset supset.eq union inter
times plus.minus minus.plus arrow.r arrow.l arrow.l.r dif partial parallel degree equiv]]):gmatch("%S+") do
  symbols[name] = true
end
local operators = {}
for name in ([[sin cos tan cot sec csc arcsin arccos arctan sinh cosh tanh coth sech csch
exp log ln det lim max min sup inf sum product integral mod]]):gmatch("%S+") do
  operators[name] = true
end

local atom = [=[[[:alpha:]][[:alpha:].]*]=]
local accent = [[%(hat|bar|dot|arrow|tilde|underline)]]
local accent_base = accent .. [[\(]] .. atom .. [[\)]]
local nested_accent = accent .. [[\(]] .. accent_base .. [[\)]]
local group = [[\([^()$#@"`]+\)]]
local basic = "%(" .. nested_accent .. "|" .. accent_base .. "|" .. group .. "|" .. atom .. "|[0-9]+)"
local function known_operand(source)
  return vim.fn.strchars(source) == 1 or source:match("^%d+$") or source:sub(-1) == ")"
    or greek[source] or symbols[source]
end

local function postfix(trigger, replacement, description)
  replacement = replacement:gsub("OPERAND", "[[0]]")
  add("mrAw", "(" .. basic .. ")" .. [[\s*]] .. trigger, function(match)
    if known_operand(match[1]) then
      return replacement
    end
  end, description, 2)
end

postfix("sr", "OPERAND^2", "Square")
postfix("cb", "OPERAND^3", "Cube")
postfix("rd", "OPERAND^(${0:n})$1", "Power")
postfix("invs", "OPERAND^(-1)", "Inverse")
postfix("conj", "OPERAND^*", "Complex conjugate")
postfix("sts", [=[OPERAND_("${0:text}")$1]=], "Text subscript")
postfix("dag", "OPERAND^dagger", "Dagger")
for _, entry in ipairs({
  { "hat", "hat(OPERAND)" }, { "bar", "bar(OPERAND)" }, { "dot", "dot(OPERAND)" },
  { "ddot", 'accent(OPERAND, "¨")' }, { "tilde", "tilde(OPERAND)" },
  { "und", "underline(OPERAND)" }, { "vec", "arrow(OPERAND)" },
}) do
  local trigger, template = unpack(entry)
  postfix(trigger, template, trigger .. " accent")
  add("mw", trigger, (template:gsub("OPERAND", "${0:x}")) .. "$1", trigger .. " accent")
end
postfix([[%(,\.|\.,)]], "bold(OPERAND)", "Bold operand")

-- A digit directly after a plain variable starts an attachment. Further digits
-- stay in that attachment. Unknown names can be user-defined identifiers.
local indexed = "%(" .. nested_accent .. "|" .. accent_base .. "|" .. atom .. ")"
add("mrAw", "(" .. indexed .. ")[0-9]", function(match)
  local base, digit = match[1], match[0]:sub(-1)
  if operators[base] then return base .. " " .. digit end
  if known_operand(base) then return base .. "_" .. digit end
end, "Numeric subscript", -1)
add("mrAw", "(" .. indexed .. [[)_%(\(([0-9]+)\)|([0-9]))([0-9])]], function(match)
  if known_operand(match[1]) then
    return match[1] .. "_(" .. match[2] .. match[3] .. match[4] .. ")"
  end
end, "Continue numeric subscript", 1)

aliases("mAw", {
  { "xnn", "x_n" }, { "xii", "x_i" }, { "xjj", "x_j" }, { "xp1", "x_(n+1)" },
  { "ynn", "y_n" }, { "yii", "y_i" }, { "yjj", "y_j" },
  { "ooo", "infinity" }, { "xx", "times" }, { "cdot", "dot.op" },
  { "simm", "tilde" }, { "sim=", "tilde.eq" }, { "!>", "arrow.r.bar" }, { "=<", "arrow.l.double" },
  { "orr", "union" }, { "notin", "in.not" },
  { [[\\\]], "without" }, { "sub=", "subset.eq" }, { "sup=", "supset.eq" }, { "eset", "emptyset" },
  { "nexists", "exists.not" },
  { "LL", "cal(L)" }, { "HH", "cal(H)" }, { "CC", "bb(C)" },
  { "RR", "bb(R)" }, { "ZZ", "bb(Z)" }, { "NN", "bb(N)" }, { "QQ", "bb(Q)" },
})
-- Typst already interprets +-, -+, ..., ===, !=, >=, <=, >>, <<, <->, -> and =>.
-- It also provides deg, prop, exists, exp, log, ln, Re, Im, det and most trig names.
aliases("mAw", {
  { "arccsc", 'op("arccsc")' }, { "arcsec", 'op("arcsec")' }, { "arccot", 'op("arccot")' },
  { "dint", "integral_${0:0}^${1:1} ${2:f(x)} thin dif ${3:x}$4" },
  { "oint", "integral.cont_${0:C} ${1:f} thin dif ${2:s}$3" },
  { "iint", "integral.double_${0:D} ${1:f(x, y)} thin dif ${2:A}$3" },
  { "iiint", "integral.triple_${0:V} ${1:f(x, y, z)} thin dif ${2:V}$3" },
  { "oinf", "integral_0^infinity ${0:f(x)} thin dif ${1:x}$2" },
  { "parn", "frac(partial^${0:n} ${1:y}, partial ${2:x}^$0)$3" },
  { "ddt", "frac(dif, dif t)" },
})
add("mw", "dint", "integral_${0:0}^${1:1} ${2:f(x)} thin dif ${3:x}$4", "Definite integral")
add("mw", "infi", "integral_(-infinity)^infinity ${0:f(x)} thin dif ${1:x}$2", "Integral over the real line")
add("mw", "par", "frac(partial ${0:y}, partial ${1:x})$2", "Partial derivative")
add("mrAw", [[par([1-9])]], "frac(partial^[[0]] ${0:y}, partial ${1:x}^[[0]])$2", "Higher partial derivative")
add("mrw", [=[pa([[:alpha:]])([[:alpha:]])]=], "frac(partial [[0]], partial [[1]])", "Partial derivative of typed variables")

aliases("mv", {
  { "U", 'underbrace(${VISUAL})_("${0:label}")$1', "Underbrace selection" },
  { "O", 'overbrace(${VISUAL})^("${0:label}")$1', "Overbrace selection" },
  { "B", 'attach(${VISUAL}, b: "${0:label}")$1', "Annotate below selection" },
  { "C", "cancel(${VISUAL})", "Cancel selection" },
  { "K", "attach(cancel(${VISUAL}), tr: ${0:x})$1", "Cancel with annotation" },
  { "S", "sqrt(${VISUAL})", "Square root of selection" },
  { "(", "(${VISUAL})", "Parenthesize selection" },
  { "[", "[${VISUAL}]", "Wrap selection in brackets" },
  { "{", "{${VISUAL}}", "Wrap selection in braces" },
})

aliases("mAw", {
  { "kbt", "k_B T" }, { "msun", "M_⊙" }, { "o+", "plus.o" },
  { "ket", "lr(| ${0:psi} chevron.r)$1" },
  { "brk", "lr(chevron.l ${0:phi} mid(|) ${1:psi} chevron.r)$2" },
  { "cee", 'upright("${0:H}")_${1:2} + upright("${2:O}")_${3:2} -> upright("${4:H}")_${5:2} upright("${6:O}")$7', "Chemical reaction" },
  { "he4", 'attach("He", tl: 4, bl: 2)' }, { "he3", 'attach("He", tl: 3, bl: 2)' },
})
add("mw", "bra", "lr(chevron.l ${0:psi} |)$1", "Bra")

for _, matrix in ipairs({
  { "pmat pmatrix", "mat", "" }, { "bmat bmatrix", "mat", 'delim: "[", ' },
  { "Bmat Bmatrix", "mat", 'delim: "{", ' }, { "vmat vmatrix", "mat", 'delim: "|", ' },
  { "Vmat Vmatrix", "mat", 'delim: "‖", ' }, { "matrix", "mat", "delim: #none, " },
  { "array", "mat", "delim: #none, align: #left, " }, { "cases", "cases", "" },
}) do
  local names, call, args = unpack(matrix)
  for trigger in names:gmatch("%S+") do
    local options = trigger == "cases" or trigger:sub(-6) == "matrix" and trigger ~= "matrix"
    local cells = call == "cases" and '${0:x} & "${1:if positive}", ${2:y} & "otherwise"$3'
      or "${0:a}, ${1:b}; ${2:c}, ${3:d}$4"
    add(options and "nw" or "nAw", trigger, call .. "(" .. args .. cells .. ")")
    add(options and "Mw" or "MAw", trigger, call .. "(\n\t" .. args .. cells:gsub("; ", ";\n\t") .. "\n)")
  end
end
for _, trigger in ipairs({ "align", "aligned", "eqalign", "gather" }) do
  local equal = trigger == "gather" and " = " or " &= "
  local first = "${0:x}" .. equal .. "${1:y}"
  local second = "${2:z}" .. equal .. "${3:w}$4"
  add("nw", trigger, first .. " \\ " .. second, "Equation rows")
  add("Mw", trigger, first .. " \\\n" .. second, "Multiline equation rows")
end

aliases("mw", {
  { "norm", "abs(${0:x})$1", "Absolute value" }, { "Norm", "norm(${0:x})$1", "Norm" },
  { "ceil", "ceil(${0:x})$1" }, { "floor", "floor(${0:x})$1" },
  { "mod", "abs(${0:x})$1", "Absolute value" },
  { "lr||", "lr(‖${0:x}‖)$1", "Sized norm delimiters" },
})
aliases("mAw", {
  { "avg", "lr(chevron.l ${0:x} chevron.r)$1" },
  { "lra", "lr(chevron.l ${0:x} chevron.r)$1" },
  { "lr(", "lr((${0:x}))$1" }, { "lr{", "lr({${0:x}})$1" }, { "lr[", "lr([${0:x}])$1" },
  { "lr|", "lr(|${0:x}|)$1" }, { "lr‖", "lr(‖${0:x}‖)$1" },
})
aliases("m", {
  { "(", "(${0:x})$1" }, { "[", "[${0:x}]$1" }, { "{", "{${0:x}}$1" },
})

add("mAw", "tayl", "${0:f}(${1:x} + ${2:h}) = $0($1) + $0'($1) $2 + $0''($1) frac($2^2, 2!) + dots.h$3",
  "Taylor expansion")
local function identity(match)
  local size = tonumber(match[1])
  if not size or size < 1 or size > 12 then return end
  local rows = {}
  for row = 1, size do
    local cells = {}
    for col = 1, size do
      cells[col] = col == row and "1" or "0"
    end
    rows[row] = table.concat(cells, ", ")
  end
  return { rules.text_node("mat(" .. table.concat(rows, "; ") .. ")") }
end
add("mrAw", [[iden([1-9])]], identity, "Identity matrix (1–9)")
add("mrw", [[iden([0-9]+)]], identity, "Identity matrix (1–12)")

return pack
