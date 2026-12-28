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

Open `nvim notes.typ` and run `:checkhealth typst`. Try `:Typst snippets`
before saving, or save and run `:Typst preview` to open the browser.

[Getting started](doc/guide.md) · [Math shortcuts](doc/math.md) · [Command reference](doc/typst.txt) · [MIT license](LICENSE)
