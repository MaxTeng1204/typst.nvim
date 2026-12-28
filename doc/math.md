# Typst math editing and snippet reference

Open a new `.typ` file and run `:Typst snippets` to choose a snippet from any
enabled pack. The picker works in unsaved buffers and uses the configured
picker. Choose a snippet to expand it at the cursor with Neovim’s native
placeholders. Built-in math snippets add `$ ... $` delimiters outside equations
and omit them when the Typst parser recognizes the cursor as being inside math.

## Profiles

- `default` — manual snippet picker (`math`, `greek`, `calculus` packs).
- `lecture` — adds automatic snippets (`snippets.auto = true`) and basic
  math display (`math.enabled = true`).
- `suite` — inherits `lecture`, enables the `suite` pack, contextual
  buffer-local `<Tab>`/`<S-Tab>` (`snippets.tab = true`), visual wrapper keys
  (`snippets.visual_keys = true`), structural math editing (`editing.enabled = true`),
  and extended math display (`extended`, `brackets`, `highlight`,
  `dollars`).

Use `:Typst profile lecture` or `:Typst profile suite` to switch at runtime,
`:Typst snippets toggle` to toggle automatic expansion for the current buffer,
and `:Typst suite enable|disable|toggle|status` for the Suite editing group.
Explicit `setup()` options take precedence over profile defaults.

```lua
require("typst").setup({
  profile = "suite",
  snippets = {
    enabled = true,
    auto = true,
    packs = { "math", "greek", "calculus", "suite" },
    engine = "native", -- or "luasnip"
  },
  math = { enabled = true, reveal = "line" },
})
```

The Typst Tree-sitter parser is required for automatic expansion, context-scoped
rules, structural editing, and math display. Comments, raw blocks, strings,
references, and embedded code are left untouched by default. Prefix a trigger
with `\` (such as `\;a` or `\@a`) to leave it literal. Press `<Esc>u`
immediately after an unwanted expansion to undo back to the original input.
Native `/` fractions are preserved unless you opt into `editing.fraction = true`.

---

## Built-in snippet packs

### Enabled by default (`math`, `greek`, `calculus`)

| Pack | Trigger | Mode | Output (inside math) |
|---|---|---|---|
| `math` | `equation` | Manual | `x = y` |
| `math` | `fraction` | Manual | `a / b` |
| `math` | `;r` | Auto | `sqrt(x)` |
| `math` | `hat` | Auto postfix | `hat(operand)` (e.g. `xhat` → `hat(x)`) |
| `math` | `sr` | Auto postfix | `operand^2` (e.g. `(a+b)sr` → `(a+b)^2`) |
| `math` | `sp` | Auto postfix | `operand^(n)` |
| `math` | `sb` | Auto postfix | `operand_(i)` |
| `greek` | `greek` | Manual | `alpha` |
| `greek` | `;a`, `;b`, `;g`, `;d`, `;e` | Auto | `alpha`, `beta`, `gamma`, `delta`, `epsilon` |
| `greek` | `;l`, `;m`, `;p`, `;s`, `;t`, `;w` | Auto | `lambda`, `mu`, `pi`, `sigma`, `theta`, `omega` |
| `calculus` | `integral` | Manual | `integral_a^b f(x) dif x` |
| `calculus` | `limit` | Manual | `lim_(x -> a) f(x)` |
| `calculus` | `;i` | Auto | `integral_a^b f(x) dif x` |
| `calculus` | `;j` | Auto | `sum_i=0^n a_i` |

Legacy postfix operands can be a single ASCII letter, a number, or a balanced
parenthesized or bracketed group on the same line.

### Opt-in built-in packs

Add any pack name below to `snippets.packs`.

| Pack | Trigger | Mode | Output |
|---|---|---|---|
| `symbols` | `;oo` | Auto | `infinity` |
| `symbols` | `;->` | Auto | `arrow.r` |
| `symbols` | `;+-` | Auto | `plus.minus` |
| `algebra` | `abs` | Manual | `abs(x)` |
| `algebra` | `polynomial` | Manual | `a x^2 + b x + c` |
| `linear-algebra` | `matrix` | Manual | `mat(a, b; c, d)` |
| `linear-algebra` | `vector` | Manual | `vec(x, y)` |
| `logic` | `forall` | Manual | `forall x, P(x)` |
| `sets` | `set` | Manual | `lr({ x \| P(x) })` |
| `probability` | `conditional` | Manual | `P(A \| B)` |
| `statistics` | `expectation` | Manual | `E[X]` |
| `physics` | `units` | Manual | `v thin "m/s"` |
| `document` | `heading` | Manual | `= Heading` |
| `figures` | `figure` | Manual | `#figure(image("path"), caption: [Caption])` |
| `tables` | `table` | Manual | `#table(columns: 2, [A], [B], [C], [D])` |
| `references` | `reference` | Manual | `@key` |
| `references` | `label` | Manual | `<key>` |
| `theorems` | `theorem` | Manual | `#block[*Theorem.* Statement]` |
| `proofs` | `proof` | Manual | `#block[_Proof._ Argument #sym.square.filled]` |
| `definitions` | `definition` | Manual | `#block[*Definition.* Term: Meaning]` |

---

## Suite snippet pack (`pack = "suite"`)

Enabled automatically by `:Typst profile suite` (or by adding `"suite"` to
`snippets.packs`).

**Mode legend:** **Auto** expands immediately on typing (at word boundaries
unless noted); **Manual** expands on `<Tab>` (when `snippets.tab = true`) or
`:Typst snippets expand`; **Visual** wraps the active selection in Visual or
Select mode (`snippets.visual_keys = true`, or via `<Plug>(TypstSnippetVisual-<key>)`).

### Equations and environments

| Trigger | Scope | Mode | Output |
|---|---|---|---|
| `mk` | Prose | Auto | `$x$` |
| `mk` | Content inside math | Auto | `$x$` (declines inside literal strings) |
| `dm` | Prose (no trailing text) | Auto | Multiline `$\nx\n$` preserving list/quote indent |
| `beg` | Inline math | Auto | `abs(x)` (editable function name and body) |
| `beg` | Display math | Auto | Multiline `abs(\n\tx\n)` |

### Greek letters (math)

| Trigger | Mode | Output |
|---|---|---|
| `@a`, `@b`, `@g`, `@G` | Auto | `alpha`, `beta`, `gamma`, `Gamma` |
| `@d`, `@D`, `@e`, `:e` | Auto | `delta`, `Delta`, `epsilon`, `epsilon.alt` |
| `@z`, `@t`, `@T`, `:t` | Auto | `zeta`, `theta`, `Theta`, `theta.alt` |
| `@i`, `@k`, `@l`, `@L` | Auto | `iota`, `kappa`, `lambda`, `Lambda` |
| `@s`, `@S`, `@u`, `@U` | Auto | `sigma`, `Sigma`, `upsilon`, `Upsilon` |
| `@o`, `@O` | Auto | `omega`, `Omega` |
| `ome`, `Ome` | Manual | `omega`, `Omega` |

### Powers, roots, fractions, text and styles (math)

Postfix rules below accept a single letter, number, Greek/symbol name, accented
atom (up to two levels), or parenthesized group, with optional space before the
suffix (e.g. `alpha sr` → `alpha^2`, `hat(x)invs` → `hat(x)^(-1)`).

| Trigger | Mode | Output |
|---|---|---|
| `<op>sr` | Auto postfix | `<op>^2` |
| `<op>cb` | Auto postfix | `<op>^3` |
| `<op>rd` | Auto postfix | `<op>^(n)` |
| `<op>invs` | Auto postfix | `<op>^(-1)` |
| `<op>conj` | Auto postfix | `<op>^*` |
| `<op>sts` | Auto postfix | `<op>_("text")` |
| `<op>dag` | Auto postfix | `<op>^dagger` |
| `//` | Auto (any boundary) | `frac(a, b)` |
| `<N>rt` (e.g. `3rt`) | Auto | `root(N, x)` |
| `ee` | Auto | `e^(x)` |
| `bf` | Auto | `bold(x)` |
| `rm` | Auto | `upright(x)` |
| `trace` | Manual | `op("Tr")` |
| `pmod` | Auto | `(op("mod") n)` |
| `sq` | Manual | `sqrt(x)` |
| `frac` | Manual | `frac(a, b)` |
| `text`, `"` | Manual | `"text"` |
| `_` | Manual | `_(i)` |

Automatic postfixes leave common words such as `what`, `that`, `chat` and
`fund` unchanged. In Suite, separate the operand and trigger with a space
to request the accent explicitly, e.g. `w hat` → `hat(w)`.

### Accents and bold (math)

| Trigger | Auto postfix | Manual standalone |
|---|---|---|
| `hat` | `<op>hat` → `hat(<op>)` | `hat(x)` |
| `bar` | `<op>bar` → `bar(<op>)` | `bar(x)` |
| `dot` | `<op>dot` → `dot(<op>)` | `dot(x)` |
| `ddot` | `<op>ddot` → `accent(<op>, "¨")` | `accent(x, "¨")` |
| `tilde` | `<op>tilde` → `tilde(<op>)` | `tilde(x)` |
| `und` | `<op>und` → `underline(<op>)` | `underline(x)` |
| `vec` | `<op>vec` → `arrow(<op>)` | `arrow(x)` |
| `,.`, `.,` | `<op>,.` / `<op>.,` → `bold(<op>)` | — |

### Subscripts (math)

| Trigger | Mode | Output |
|---|---|---|
| `<var><d>` (e.g. `x3`, `alpha2`) | Auto | `<var>_<d>` (for known operators like `sin2` → `sin 2`) |
| `<var>_<d><d2>` / `<var>_(<digits>)<d2>` | Auto | Continues multi-digit subscript (`x_3` + `4` → `x_(34)`) |
| `xnn`, `xii`, `xjj`, `xp1` | Auto | `x_n`, `x_i`, `x_j`, `x_(n+1)` |
| `ynn`, `yii`, `yjj` | Auto | `y_n`, `y_i`, `y_j` |

### Symbols, relations, logic, sets and alphabets (math)

Native Typst tokens (`+-`, `-+`, `...`, `===`, `!=`, `>=`, `<=`, `>>`, `<<`,
`<->`, `->`, `=>`, `deg`, `prop`, `exists`, `exp`, `log`, `ln`, `Re`, `Im`,
`det`, and standard trig names) already work directly as typed.

| Trigger | Mode | Output |
|---|---|---|
| `ooo` | Auto | `infinity` |
| `xx` | Auto | `times` |
| `cdot` | Auto | `dot.op` |
| `simm`, `sim=` | Auto | `tilde`, `tilde.eq` |
| `!>`, `=<` | Auto | `arrow.r.bar`, `arrow.l.double` |
| `and` | Manual | `inter` |
| `orr` | Auto | `union` |
| `inn` | Manual | `in` |
| `notin` | Auto | `in.not` |
| `\\\` | Auto | `without` |
| `sub=`, `sup=` | Auto | `subset.eq`, `supset.eq` |
| `eset` | Auto | `emptyset` |
| `set` | Manual | `lr({ x })` |
| `nexists` | Auto | `exists.not` |
| `LL`, `HH` | Auto | `cal(L)`, `cal(H)` |
| `CC`, `RR`, `ZZ`, `NN`, `QQ` | Auto | `bb(C)`, `bb(R)`, `bb(Z)`, `bb(N)`, `bb(Q)` |
| `nabl`, `para`, `setminus` | Manual | `nabla`, `parallel`, `without` |

### Calculus, derivatives and inverse trig (math)

| Trigger | Mode | Output |
|---|---|---|
| `dint` | Auto & Manual | `integral_0^1 f(x) thin dif x` |
| `oint` | Auto | `integral.cont_C f thin dif s` |
| `iint` | Auto | `integral.double_D f(x, y) thin dif A` |
| `iiint` | Auto | `integral.triple_V f(x, y, z) thin dif V` |
| `oinf` | Auto | `integral_0^infinity f(x) thin dif x` |
| `parn` | Auto | `frac(partial^n y, partial x^n)` (linked order `n`) |
| `par1`..`par9` | Auto | `frac(partial^N y, partial x^N)` |
| `ddt` | Auto | `frac(dif, dif t)` |
| `arccsc`, `arcsec`, `arccot` | Auto | `op("arccsc")`, `op("arcsec")`, `op("arccot")` |
| `tayl` | Auto | `f(x + h) = f(x) + f'(x) h + f''(x) frac(h^2, 2!) + dots.h` (linked `f`, `x`, `h`) |
| `par` | Manual | `frac(partial y, partial x)` |
| `pa<X><Y>` (e.g. `pafx`) | Manual | `frac(partial X, partial Y)` |
| `int`, `integral` | Manual | `integral f(x) thin dif x` |
| `infi` | Manual | `integral_(-infinity)^infinity f(x) thin dif x` |
| `sum` | Manual | `sum_(i=1)^N ` |
| `prod` | Manual | `product_(i=1)^N ` |
| `lim` | Manual | `lim_(n -> infinity) ` |

### Physics, quantum and chemistry (math)

| Trigger | Mode | Output |
|---|---|---|
| `kbt`, `msun` | Auto | `k_B T`, `M_⊙` |
| `o+` | Auto | `plus.o` |
| `ox` | Manual | `times.o` |
| `ket` | Auto | `lr(\| psi chevron.r)` |
| `brk` | Auto | `lr(chevron.l phi mid(\|) psi chevron.r)` |
| `outer` | Manual | `lr(\| psi chevron.r) lr(chevron.l psi \|)` (linked state) |
| `bra` | Manual | `lr(chevron.l psi \|)` |
| `pu` | Manual | `1 thin "m/s"` |
| `cee` | Auto | `upright("H")_2 + upright("O")_2 -> upright("H")_2 upright("O")` |
| `he4`, `he3` | Auto | `attach("He", tl: 4, bl: 2)`, `attach("He", tl: 3, bl: 2)` |
| `iso` | Manual | `attach("He", tl: 4, bl: 2)` (editable mass, number, element) |

### Matrices, cases and aligned equations (math)

All matrix and alignment snippets expand to a compact single-line form in inline
math and an indented multiline form in display math.

| Trigger | Mode | Output |
|---|---|---|
| `pmat` / `pmatrix` | Auto / Manual | `mat(a, b; c, d)` |
| `bmat` / `bmatrix` | Auto / Manual | `mat(delim: "[", a, b; c, d)` |
| `Bmat` / `Bmatrix` | Auto / Manual | `mat(delim: "{", a, b; c, d)` |
| `vmat` / `vmatrix` | Auto / Manual | `mat(delim: "\|", a, b; c, d)` |
| `Vmat` / `Vmatrix` | Auto / Manual | `mat(delim: "‖", a, b; c, d)` |
| `matrix` | Auto | `mat(delim: #none, a, b; c, d)` |
| `array` | Auto | `mat(delim: #none, align: #left, a, b; c, d)` |
| `iden1`..`iden9` | Auto | N×N identity `mat(...)` |
| `iden1`..`iden12` | Manual | N×N identity `mat(...)` |
| `cases` | Manual | `cases(x & "if positive", y & "otherwise")` |
| `align`, `aligned`, `eqalign` | Manual | `x &= y \ z &= w` |
| `gather` | Manual | `x = y \ z = w` |

### Delimiters and brackets (math)

| Trigger | Mode | Output |
|---|---|---|
| `avg`, `lra` | Auto | `lr(chevron.l x chevron.r)` |
| `lr(`, `lr[`, `lr{`, `lr\|`, `lr‖` | Auto | `lr((x))`, `lr([x])`, `lr({x})`, `lr(\|x\|)`, `lr(‖x‖)` |
| `lr\|\|` | Manual | `lr(‖x‖)` |
| `norm`, `mod` | Manual | `abs(x)` |
| `Norm` | Manual | `norm(x)` |
| `ceil`, `floor` | Manual | `ceil(x)`, `floor(x)` |
| `(`, `[`, `{` | Manual | `(x)`, `[x]`, `{x}` |

### Visual wrappers (Visual / Select mode inside math)

| Key | `<Plug>` target | Output |
|---|---|---|
| `U` | `<Plug>(TypstSnippetVisual-U)` | `underbrace(SEL)_("label")` |
| `O` | `<Plug>(TypstSnippetVisual-O)` | `overbrace(SEL)^("label")` |
| `B` | `<Plug>(TypstSnippetVisual-B)` | `attach(SEL, b: "label")` |
| `C` | `<Plug>(TypstSnippetVisual-C)` | `cancel(SEL)` |
| `K` | `<Plug>(TypstSnippetVisual-K)` | `attach(cancel(SEL), tr: x)` |
| `S` | `<Plug>(TypstSnippetVisual-S)` | `sqrt(SEL)` |
| `(`, `[`, `{` | `<Plug>(TypstSnippetVisual-( / [ / {)` | `(SEL)`, `[SEL]`, `{SEL}` |

---

## Custom snippets, JSON files and Lua API

Register or override legacy or Suite snippets in Lua:

```lua
local t = require("typst")
-- Disable or override a built-in trigger
t.snippets.register({ pack = "greek", trigger = ";a", enabled = false })
t.snippets.register({ pack = "greek", trigger = ";z", body = "zeta", auto = true })

-- Register a Suite rule (zero-based $0, $1 stops; [[0]] first regex capture)
t.snippets.register({
  trigger = "tw",
  replacement = "frac(${0:a}, ${1:b})$2",
  options = "m",
})
```

You can also load explicit JSON rule files and variable files via `setup()`:

```lua
require("typst").setup({
  profile = "suite",
  snippets = {
    files = { "~/.config/nvim/typst-snippets" },
    variable_files = { "~/.config/nvim/typst-variables.json" },
  },
})
```

Run `:Typst snippets edit` to open a configured file and `:Typst snippets reload`
to reload without restarting (malformed writes keep the last valid snapshot).
Suite rule `options` flags: `m` math, `n` inline math, `M` display math, `t`
prose, `T` text in math, `c` raw block, `C` inline raw, `A` automatic, `r`
regex, `v` visual, `w` word boundaries, `U` skip undo break.

---

## In-editor math display

With the parser available, `math.enabled = true` renders inline equations and
display blocks in place. In the Suite profile, type `dm`, replace the selected
`x` with `alpha + beta`, then press Escape. The middle line shows `α + β`
between the two `$` lines. Enter Insert mode to edit the original source.

Each supported row renders independently. Indentation, alignment markers and
line breaks stay visible. Complex expressions such as matrices stay in source
form. Copying, saving and compiling always use the original Typst text.

- `math.extended = true` (default in `suite`) adds Greek variants, extended
  symbols, named operators, mapped fractions (`1/2` → `½`), Unicode sub/super
  scripts (`x_0^2` → `x₀²`), combining accents (`hat(x)` → `x̂`), font modifiers
  (`bb(R)` → `ℝ`, `cal(L)` → `ℒ`, `frak(g)` → `𝔤`), `lr(...)`, and math text.
- `math.symbols = { alpha = "A", beta = false }` overrides or disables specific
  glyphs.
- `math.reveal` supports `"line"` (default), `"cursor"` (only the formula at
  the cursor), `"buffer"`, and `"source"`. `math.reveal_delay` sets an optional
  Normal-mode dwell delay in ms (Insert-mode reveal is never deferred).
- `math.brackets`, `math.highlight`, and `math.dollars` enable depth-based
  bracket colors (`TypstMathBracket1`–`4`), enclosing pair emphasis
  (`TypstMathBracketMatch`), and matching `$` highlights (`TypstMathDollar`).
- Set `math.enabled = false` to let another renderer such as Markview own math
  display.

Run the headless checks with the Typst parser on the runtime path:

```sh
NVIM_LOG_FILE=/dev/null nvim --clean --headless -n -i NONE \
  --cmd 'set rtp^=.' --cmd 'set rtp+=~/.local/share/nvim/site' \
  -l tests/run.lua
```
