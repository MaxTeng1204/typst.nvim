# typst.nvim

Write Typst in Neovim 0.11+. Expand math snippets, preview equations as you
write, and navigate chapters and citations from the same buffer.

![Typing math in Neovim and revealing the original Typst source](doc/media/math.gif)

## Install

[vim.pack](doc/guide.md#vimpack) · [mini.deps](doc/guide.md#minideps) · [vim-plug](doc/guide.md#vim-plug) · [packer.nvim](doc/guide.md#packernvim) · [Native packages](doc/guide.md#native-neovim-packages)

### lazy.nvim

This example enables automatic snippets and math display. Use `opts = {}`
for manual snippets only.

```lua
return {
  "MaxTeng1204/typst.nvim",
  ft = "typst",
  main = "typst",
  opts = { profile = "suite" },
}
```

Install the [Typst parser](https://github.com/uben0/tree-sitter-typst) for
automatic snippets and math display. Add [Tinymist](https://github.com/Myriad-Dreamin/tinymist/releases)
for completion, compilation and live browser preview.

## Getting started

1. Open `nvim notes.typ` and run `:checkhealth typst`.
2. With Suite and the parser, type `mk` in Insert mode, then `@a` over the selected `x`. Press Esc to see `α`.
3. Run `:write`, then `:Typst preview` to open the live browser preview with Tinymist.

## Math shortcuts

| Where | Type | Result |
|---|---|---|
| In prose | `mk` | Inline math |
| On a blank line | `dm` | Display math |
| Inside math | `;a`, `;b` | `alpha`, `beta` |
| Inside math | `xhat` | `hat(x)` |
| Inside math | `(a+b)sr` | `(a+b)^2` |

Press Esc then `u` to undo an unwanted expansion.

[All shortcuts](doc/math.md)

## Essential commands

| Command | Action |
|---|---|
| `:Typst snippets` | Pick a snippet, even before saving |
| `:Typst snippets toggle` | Toggle automatic expansion |
| `:Typst math toggle` | Toggle in-place math display |
| `:Typst compile` | Build a PDF |
| `:Typst outline` | Jump to a heading, figure or equation |
| `:Typst citations` | Find and insert a citation |

[Command reference](doc/typst.txt)

---

[User guide](doc/guide.md) · [MIT license](LICENSE)
