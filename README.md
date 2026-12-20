# typst.nvim

Write Typst in Neovim 0.11+. Start with an unsaved lecture note, then use
the same commands to navigate a thesis, cite a paper or preview a chapter.

## Try a note

From this checkout, open a fresh buffer in a standalone temporary directory
without changing your Neovim config.

```sh
checkout="$PWD"
note_dir="$(mktemp -d)"
(
  cd "$note_dir" || exit
  TYPST_NVIM_CHECKOUT="$checkout" nvim --clean \
    --cmd 'lua vim.opt.runtimepath:prepend(vim.env.TYPST_NVIM_CHECKOUT)' notes.typ
)
```

1. Run `:Typst snippets` and choose **fraction**. Edit the placeholders with
   your usual snippet keys. Manual snippets work before the first save.
2. Run `:checkhealth typst` to see which tools are visible. A clean session
   can omit your usual parser directory. Add it with
   `:set rtp+=~/.local/share/nvim/site` if that's where your parser lives,
   then return to the note.
3. With the Typst parser installed, run `:Typst profile lecture`. On a new
   line type `$ ;a`, then ` + ;b $`. The source becomes `$ alpha + beta $`.
   In Normal mode you'll see `α + β`. Enter Insert mode to see the source again.
   Press `<Esc>u` immediately after an unwanted expansion to undo it.
4. Save the note. Run `:Typst preview` to open Tinymist's browser view or
   `:Typst compile` to write a PDF. Neither starts automatically by default.

## Install locally

Add the absolute path to the checkout to your `init.lua`. The filetype plugin
loads when you open a Typst buffer. Calling `setup` is optional.

```lua
local path = vim.fn.expand("~/src/typst.nvim")
vim.opt.runtimepath:prepend(path)
```

For built-in help, run `:lua vim.cmd.helptags(vim.fn.fnameescape(vim.fn.expand("~/src/typst.nvim/doc")))`
once, adjusting the path. Then use `:help typst.nvim`. With lazy.nvim you can
use a local plugin spec instead.

```lua
return {
  dir = vim.fn.expand("~/src/typst.nvim"),
  ft = "typst",
  main = "typst",
  opts = {},
}
```

### Recommended tools

Install [Tinymist](https://github.com/Myriad-Dreamin/tinymist/releases) on
`PATH` or through Mason for LSP completion, diagnostics, formatting, compilation
and browser preview. Existing Tinymist clients keep their settings.
Install the [Typst parser](https://github.com/uben0/tree-sitter-typst) on
your runtime path for automatic snippets, structural selection and inline
math. If available, use `:TSInstall typst`.

The [Typst CLI](https://github.com/typst/typst/releases) can compile saved
files without Tinymist and initializes templates. PDF readers, completion
plugins and external snippet engines are optional.

## Configure writing

The default profile enables manual snippets. The lecture profile adds automatic
expansion and inline symbols. Use `:Typst profile default` to switch back.
Explicit setup options win over profile settings. A buffer's `:Typst snippets toggle`
override lasts until the buffer is wiped or setup runs again.

```lua
local typst = require("typst")
typst.setup({
  profile = "lecture",
  profiles = {
    thesis = {
      snippets = { packs = { "math", "greek", "calculus", "references", "figures" } },
      preview = { update = "on_save" },
    },
  },
  math = { reveal = "line" },
  picker = "auto",
})
```

Use `math = { enabled = false }` if Markview handles math. The default picker
uses your `vim.ui.select`. Set `picker` to `"snacks"`, `"telescope"` or
`"fzf-lua"` to select an installed provider explicitly. See
[the help reference](doc/typst.txt) for all defaults, mappings and Lua APIs.

## Commands

In a Typst buffer, press Tab after `:Typst ` for completions. The six default
Normal-mode mappings use `<localleader>t` plus the key below. Set
`mappings = { enabled = false }` to keep just the commands and `<Plug>` mappings.
The plugin leaves Insert-mode Tab to your existing setup.

| Key | Command | Action |
|---|---|---|
| `s` | `:Typst snippets` | Insert a snippet from an enabled pack |
| `c` | `:Typst compile` | Build the entry PDF asynchronously |
| `p` | `:Typst preview` | Start live preview |
| `o` | `:Typst outline` | Jump to a file, heading, label, figure, table or equation |
| `b` | `:Typst citations` | Find a citation by key, title, author or year and insert it |
| `r` | `:Typst reference` | Pick a document label and insert an `@reference` |

- [Math editing](doc/math.md) covers `;a`, `xhat`, `(a+b)sr`, extra packs,
  custom triggers, LuaSnip and reveal options.
- [Projects and Tinymist](doc/project.md) covers `:Typst format`, `:Typst pin`,
  `:Typst unpin` and optional `.typst.nvim.toml` settings.
- [Compilation and preview](doc/preview.md) covers browser sync, Skim, Zathura,
  SumatraPDF and custom viewers. **Live PDF preview can write a PDF from
  unsaved changes** after a 500 ms pause. Use `preview.update = "on_save"`
  for saved-source updates.
- [Citations](doc/citations.md) covers local BibLaTeX and Hayagriva files,
  Better BibTeX exports, completion, metadata and opening attached PDFs.

For a longer document, try `:Typst outline heading methods` to filter headings
or `:Typst select` inside an equation followed by `c` to change it.
Use `:Typst figure img/plot.svg` for an existing image. `:Typst package`
inserts a versioned import and `:Typst template` initializes a new directory.
Both browse local packages by default. Add `online` to fetch the Typst Universe
index with curl.

## Verify

```sh
NVIM_LOG_FILE=/dev/null nvim --clean --headless -l tests/run.lua
```

See [integration tests](tests/README.md) for running with a parser, compilers,
pickers or a real browser. This checkout is under development.
