# Typst math editing

Open a new `.typ` file and run `:Typst snippets` to choose an equation,
fraction, Greek letter or integral. The picker works in unsaved buffers and
uses the configured picker. Choose a snippet to expand it at the cursor with
Neovim’s native placeholders. Built-in math snippets add math delimiters
outside equations and omit the delimiters when the Typst parser recognizes
the cursor as being inside an equation.

The `default` profile enables the manual picker. Run `:Typst profile lecture`
to also enable automatic snippets and inline math display. Use
`:Typst snippets toggle` to toggle automatic expansion in the current buffer.
Explicit setup options take precedence over profile defaults.

```lua
require("typst").setup({
  profile = "lecture",
  snippets = {
    enabled = true,
    auto = true,
    packs = { "math", "greek", "calculus", "linear-algebra" },
    engine = "native",
  },
  math = { enabled = true, reveal = "line" },
})
```

Set `engine = "luasnip"` to expand the same bodies with an installed LuaSnip.
Use your snippet engine’s cursor-jump mappings for placeholders.

## Automatic snippets

The Typst Tree-sitter parser is required for automatic editing. Expansion runs
while typing in recognized math, including simple equations whose closing
`$` has yet to be entered. Ambiguous syntax, comments, raw text, references,
strings and embedded code are left as typed. The manual picker is available
without a parser.

| Trigger | Result |
|---|---|
| `;a`, `;b`, `;g`, `;d`, `;e` | `alpha`, `beta`, `gamma`, `delta`, `epsilon` |
| `;l`, `;m`, `;p`, `;s`, `;t`, `;w` | `lambda`, `mu`, `pi`, `sigma`, `theta`, `omega` |
| `;r` | Square root with an editable radicand |
| `xhat`, `(a+b)sr` | `hat(x)`, `(a+b)^2` |
| `xsp`, `xsb` | Superscript and subscript with editable placeholders |
| `;i`, `;j` | Integral and sum with editable placeholders |
| `;oo`, `;->`, `;+-` | Infinity, right arrow and plus-minus from the optional `symbols` pack |

Postfix operands can be a single ASCII letter, a number, or a balanced
parenthesized or bracketed group on the same line. Add a backslash before a
trigger such as `\;a`, or before a postfix operand such as `\xhat`, to leave
it as typed. Immediately after automatic expansion, press `<Esc>u` to
restore the original input. The slash retains its Typst fraction behavior.

Enable additional packs by name in `snippets.packs`. Optional packs are
`symbols`, `algebra`, `linear-algebra`, `logic`, `sets`, `probability`,
`statistics`, `physics`, `document`, `figures`, `tables`, `references`,
`theorems`, `proofs` and `definitions`.

## Lua API

```lua
local snippets = require("typst.snippets")
snippets.pick()
snippets.register({ pack = "greek", trigger = ";a", enabled = false })
snippets.register({ pack = "greek", trigger = ";z", body = "alpha", auto = true })
```

`register(def)` replaces the definition with the same pack and trigger.
The pack must be enabled to use the snippet. Custom bodies use LSP snippet
syntax and insert exactly the provided body. Use `\$` in the snippet body
for a literal math delimiter. Set `auto = true` to opt a definition into
automatic math expansion. With `postfix = true`, put `{{operand}}` in the
body to insert the captured operand. During manual selection it becomes an
editable `x` placeholder. Automatic triggers fire as soon as they match,
so use triggers without an enabled trigger as a prefix.

`require("typst.context").in_math()` reports whether the current cursor is
within recognized math. The plugin attaches and detaches the editing features
as configuration changes. For manual lifecycle management, use
`snippets.attach(buf)` and `snippets.detach(buf)`, or the equivalent
functions from `require("typst.math")`.

## Inline display

With the parser available, the renderer displays supported single-line
formulas such as `$ alpha + beta = gamma $` as `α + β = γ`. Formulas with
fractions, attachments, embedded code or other unsupported constructs stay in
source form. Unicode display leaves the file, clipboard text and compilation
input in their original Typst form. Display padding keeps text after an
equation at its original screen column.

`math.reveal = "line"` reveals the current line in Insert mode. Use
`"buffer"` to reveal the whole buffer during insertion or `"source"` to
always show source. Set `math.enabled = false` to let a renderer such as
Markview handle the display.

Run the headless checks with the Typst parser on the runtime path.

```sh
NVIM_LOG_FILE=/dev/null nvim --clean --headless -n -i NONE \
  --cmd 'set rtp^=.' --cmd 'set rtp+=~/.local/share/nvim/site' \
  -l tests/run.lua
```
