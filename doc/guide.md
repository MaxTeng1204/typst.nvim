# Using typst.nvim

[Install](#install) · [First note](#write-your-first-note) · [Profiles](#choose-a-profile) · [Commands](#everyday-commands) · [Projects](#write-a-paper) · [Troubleshooting](#troubleshooting)

## Install

Neovim 0.11 or newer is the only requirement for manual snippets. Choose
one installation method. Editing features activate when you open a Typst file.
The examples use the Suite profile for automatic snippets and math display.
For manual snippets, omit the `require("typst").setup(...)` call or use
`opts = {}` with lazy.nvim.

### lazy.nvim

Use the [README configuration](../README.md#lazynvim) for Suite.
To work on a local checkout, replace
the repository name with `dir = vim.fn.expand("~/src/typst.nvim")`.
If the local checkout has no help tags, run `:helptags ~/src/typst.nvim/doc`
once. Open a Typst file and use `:help typst.nvim` for the full reference.

### vim.pack

On Neovim 0.12 or newer, add this to `init.lua`. Restart Neovim and confirm
the installation when prompted.

```lua
vim.pack.add({ "https://github.com/MaxTeng1204/typst.nvim" })
require("typst").setup({ profile = "suite" })
```

### mini.deps

Add this after `require("mini.deps").setup()` in `init.lua`. Restart Neovim
to install the plugin.

```lua
MiniDeps.add("MaxTeng1204/typst.nvim")
require("typst").setup({ profile = "suite" })
```

### vim-plug

Add this line between `call plug#begin()` and `call plug#end()` in `init.vim`.

```vim
Plug 'MaxTeng1204/typst.nvim'
```

Reload your configuration and run `:PlugInstall`. After installation, add
this line below `call plug#end()` and restart Neovim.

```vim
lua require("typst").setup({ profile = "suite" })
```

### packer.nvim

Inside your existing `require("packer").startup(function(use) ... end)` block,
add this declaration. Reload the configuration, run `:PackerSync` and restart
Neovim once it finishes.

```lua
use({
  "MaxTeng1204/typst.nvim",
  config = function()
    require("typst").setup({ profile = "suite" })
  end,
})
```

### Native Neovim packages

Run these commands in Neovim with Git installed. Choose a destination that
doesn't already exist.

```vim
:let dest = stdpath('data') .. '/site/pack/plugins/start/typst.nvim'
:execute '!git clone https://github.com/MaxTeng1204/typst.nvim ' .. shellescape(dest)
:execute 'helptags ' .. fnameescape(dest .. '/doc')
```

Restart Neovim. The default profile works without a setup call. To select a
different profile at startup, put this in your `init.lua` after the clone.

```lua
vim.cmd.packadd("typst.nvim")
require("typst").setup({ profile = "suite" })
```

### Tools

| To use | Install |
|---|---|
| Automatic snippets, math rendering and structural editing | [Typst Tree-sitter parser](https://github.com/uben0/tree-sitter-typst). Use `:TSInstall typst` if your setup provides it. |
| Completion, diagnostics, formatting, PDF builds and browser preview | [Tinymist](https://github.com/Myriad-Dreamin/tinymist/releases) on your PATH or via `:MasonInstall tinymist`. An existing client is reused. |
| Saved-file compilation without Tinymist, or template initialization | [Typst CLI](https://github.com/typst/typst/releases) on your PATH |
| External PDF preview | [Viewer setup and reload instructions](preview.md#backends) |

Run `:checkhealth typst` after installing tools. No completion plugin, snippet
engine or package manager is required.

## Write your first note

1. Open `nvim notes.typ` in an empty directory. Run `:Typst snippets`, pick
   **fraction** and fill the placeholders, using Tab to move between them.
   Press Escape to return to Normal mode. This works before the first save.
2. With the parser installed, run `:Typst profile suite`. In Insert mode on a
   blank line, type `dm`. Replace the selected `x` with `alpha + beta` and
   press Escape. You should see `α + β` between the two dollar signs.
3. Enter Insert mode on that line to edit the original text. Try `mk` in
   prose outside the display equation for inline math. Inside math, `;a`
   expands to `alpha`, `xhat` to `hat(x)`, and `(a+b)sr` to `(a+b)^2`.
   Immediately press `Esc` then `u` to undo an unwanted expansion.
4. Save with `:write`. With Tinymist installed, run `:Typst preview` for live
   browser updates. Run `:Typst compile` with Tinymist or the Typst CLI for a
   PDF. Neither starts automatically by default.

![Display math switches between Unicode and editable Typst](media/display.gif)

## Choose a profile

| Profile | Manual snippets | Automatic snippets | Math display | Contextual Tab and structural editing |
|---|---|---|---|---|
| `default` | Yes | Off | Off | Off |
| `lecture` | Yes | On | Basic | Off |
| `suite` | Yes | On | Extended | On where keys are free |

Use `:Typst profile` to see the active profile and `:Typst profile lecture`
to switch for this session. Explicit setup options override profile defaults.
For Suite rendering with manual expansion and your own Tab mappings, use
these options in lazy.nvim or pass the table to `require("typst").setup()`.

```lua
opts = {
  profile = "suite",
  snippets = { auto = false, tab = false },
}
```

Suite requests buffer-local Tab and Shift-Tab only where available. Existing
mappings take priority. Run `:Typst suite status` to see skipped keys.
Use `:Typst snippets toggle` to switch automatic expansion for this buffer
until it is wiped, setup runs again or Suite is enabled or disabled for the
buffer. Use `:Typst math toggle` for the display. If another renderer owns
math, set `math = { enabled = false }`.

See [math and snippets](math.md) for all triggers, custom rules and LuaSnip,
and [Neovim help](typst.txt) for custom profiles and the Lua API.

## Everyday commands

Press Tab after `:Typst ` for completions. Default Normal mode mappings use
`<localleader>t` plus the suffix below. With the default local leader,
`\tp` starts preview. Set `mappings = { enabled = false }` to disable defaults.

| Suffix | Command | Action |
|---|---|---|
| `s` | `:Typst snippets` | Pick a snippet |
| `c` | `:Typst compile` | Build a PDF |
| `p` | `:Typst preview` | Start live preview |
| `o` | `:Typst outline` | Find a heading, figure, table or equation |
| `b` | `:Typst citations` | Insert a citation |
| `r` | `:Typst reference` | Insert a label reference |

Browser preview updates after a 500 ms typing pause by default. Run
`:Typst preview sync` to jump to the cursor, double-click rendered text to
return to its source, or run `:Typst preview stop` to end the session.
**Live PDF preview with Tinymist can write unsaved edits to the PDF.** Use
`preview = { update = "on_save" }` to refresh from saved files. PDF preview
using only the Typst CLI refreshes from saved files.

![Tinymist renders a note and updates the browser after editing](media/preview.gif)

## Write a paper

Open a chapter and use `:Typst pin main.typ` to select the entry relative to
the project root. Use `:Typst unpin` to restore discovery. For a permanent
choice, set `project.main` in [the project file](project.md).

Add `#bibliography("references.bib")` to the document. Use `:Typst citations`
to find a paper and insert its key. Try `:Typst outline heading methods` to
jump to a section, or `:Typst reference` to insert a label. The default
picker uses `vim.ui.select`. Set `picker` to `"snacks"`, `"telescope"` or
`"fzf-lua"` to select an installed provider.

![Selecting a citation and navigating headings in Neovim](media/navigation.gif)

Use `:Typst figure img/plot.svg` for an existing image. `:Typst package`
inserts a versioned import and `:Typst template` initializes a new directory.
Both browse local packages by default. Add `online` to fetch the Typst Universe
index with curl.

[Library formats and PDFs](citations.md) · [Project discovery](project.md) · [Preview backends](preview.md)

## Troubleshooting

- **Missing command** — Open a `.typ` file, check `:set filetype?` reports
  `typst`, and verify the plugin is on `:set runtimepath?`.
- **Source stays visible** — Check `:checkhealth typst` and `:Typst profile`.
  Leave Insert mode. Unsupported expressions stay in source form.
- **Unexpected Tab behavior** — Run `:verbose imap <Tab>` and
  `:Typst suite status` to identify which mapping is active.
- **Wrong preview document** — Check the project entry, then run
  `:Typst pin` in the intended document and restart preview.
- **Something else** — Check `:messages` and follow the
  [bug reporting guide](../CONTRIBUTING.md).

## Acknowledgments

[VimTeX](https://github.com/lervag/vimtex) inspired the project workflow.
[Gilles Castel’s lecture notes](https://castel.dev/post/lecture-notes-1/)
inspired the math shortcuts. Suite adapts the editing behavior of
[artisticat1’s Obsidian LaTeX Suite](https://github.com/artisticat1/obsidian-latex-suite/tree/6d70c7486634a23f6ce12ecea32ca51493c75058)
(MIT) to Typst. The [feature matrix](latex-suite.md) tracks the adaptation.
