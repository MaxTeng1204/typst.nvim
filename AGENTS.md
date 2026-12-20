# typst.nvim

The owner approved implementation on 2026-12-20. Continue development against
the specification below. Keep the project private until the owner separately
authorizes publication. An existing Git remote does not confer that permission.

## Handoff for the next agent · 2026-12-20

**Start here.** Read this whole file before working, then run `git status --short
--branch` and inspect the files on disk. At handoff, the workspace root is the
repository, on `main` with no commits. All implementation files, this spec,
tests, docs and CI are **untracked**. A plain `git diff` will miss them. Preserve
them and any owner edits. Do not initialize a nested repository, clean the
working tree, change signing settings or push. An `origin` remote is configured.
Its visibility was not checked. An earlier signing attempt failed because the
SSH key was locked.

The plugin works locally. Milestones 0–5 have implementations and tests.
Milestone 6 is in progress. The requirements below remain the acceptance
criteria. Keep this handoff current as work proceeds.

### Where to work

| Area | Entry points and references |
|---|---|
| Loading and UI | `ftplugin/typst.lua` activates `lua/typst/init.lua`. See `commands.lua`, `picker.lua`, `statusline.lua` and `health.lua` in the same Lua directory. |
| Configuration and writing | `config.lua`, `project.lua`, `lsp.lua` and [project guide](doc/project.md). |
| Lecture editing | `context.lua`, `snippets.lua`, `math.lua` and [math guide](doc/math.md). |
| PDF and browser preview | `compile.lua`, `preview.lua` and [preview guide](doc/preview.md). |
| Academic workflow | `citations.lua`, [citation guide](doc/citations.md), `tests/fixtures/citations/`, `navigation.lua` and `integrations.lua`. |
| Verification | `tests/run.lua` runs the Lua test files. The GitHub Actions definition is local in `.github/workflows/test.yml`. |

The four GPT-6.2 Sol medium agents in the separate Herdr tab `typst.nvim`
finished their assignments and confirmed reading this file first. The names
were `typst-editor` (math), `typst-api` (config, project and LSP),
`typst-backend` (health, compiler and preview) and `typst-vcs` (CI and citations).
Their changes are already in this shared working tree. If continuing the
requested swarm, use the Herdr skill, verify `HERDR_ENV=1`, rediscover live
agents and read their state before dispatching. Give each agent disjoint files
and require this file as its first read. In this environment the `pcodex`
shell alias supported the requested model. The default work profile rejected it.

### Reproduce the checks

Run from the repository root. The first command opens a new note with the
plugin and the locally installed parser, if available.

```sh
nvim --clean --cmd 'set rtp^=. rtp+=~/.local/share/nvim/site' notes.typ
NVIM_LOG_FILE=/dev/null nvim --clean --headless -l tests/run.lua
```

In the note, run `:checkhealth typst` and `:Typst profile lecture`. In Insert
mode type `$ ;a`, pause, then type ` + ;b $`. Check the source, Normal-mode
symbols and Insert-mode reveal before saving. Without a parser use
`:Typst snippets`. Use `:Typst profile default` for manual expansion only.

Real-tool tests are opt-in. Set the following variables to available absolute
executable paths. Omit a missing tool's variable. Add the parser and optional
LuaSnip directories to the runtime path as appropriate for the machine.

```sh
export TYPST_TEST_TINYMIST="$HOME/.local/share/nvim/mason/bin/tinymist"
if command -v typst >/dev/null; then export TYPST_TEST_TYPST="$(command -v typst)"; fi
NVIM_LOG_FILE=/dev/null nvim --clean --headless \
  --cmd 'set rtp+=~/.local/share/nvim/site rtp+=~/.local/share/nvim/lazy/LuaSnip' \
  -l tests/run.lua
```

**Verified locally on macOS arm64.** The combined suite passed on Neovim
0.11.0 and 0.13.0 with isolated data, with the Typst parser, and with LuaSnip,
Tinymist 0.15.14 and Typst CLI 0.14.2. The older Neovim and CLI were temporary
test downloads. Do not depend on them remaining installed. Additional checks
covered a new unsaved lecture note, 600 input characters in a 10,000-line
buffer, a 35-chapter outline and PDF build, local template initialization,
real citation lookup, preservation of a good PDF after a failed compile, and
live refresh from an unsaved chapter using a test viewer. Tinymist served HTML
over loopback with the GUI opener replaced. Some checks used temporary scripts.

### Resume in this order

1. Finish the README and user-facing help. Cover local installation, a first
   note, commands and mappings, picker choice, statusline fields, navigation,
   figures, templates, package discovery and provider registration. Link the
   four guides. Verify examples against actual exports and command completion.
2. Extend repeatable integration coverage for the temporary checks above.
   Exercise real picker selection and cancellation with Snacks, Telescope and
   fzf-lua. Check existing mappings and renderer coexistence. Verify actual
   desktop reload with Skim, Zathura and SumatraPDF on their supported systems
   and browser source jumps in both directions. These GUI checks and hosted
   CI are still unverified.
3. Check project entry changes during an active preview. Currently the session
   follows the entry chosen at startup until restarted. Check stale callbacks
   and cleanup across pin changes, buffer switches and profile switches. Keep
   automatic editing conservative when input advances before expansion.
4. Rerun the suite with and without optional tools on both supported Neovim
   versions. Record concrete results and remaining gaps. Leave publication,
   licensing and release decisions to the owner.

## Project specification

## Product priorities

Build the Typst equivalent of VimTeX. Own the Typst-specific parts of writing,
editing, navigating, previewing and compiling documents. Use the user's editor
and tools for everything they already do well.

1. **Spontaneous notes first.** Run `nvim notes.typ` in an empty directory and
   start writing at lecture speed. A new, unsaved buffer must support editing
   and math snippets. No project initialization, course setup, directory layout,
   template, configuration file or running preview is required.
2. **Formal academic writing second.** Support papers, theses and books with
   reliable multi-file compilation, navigation, references and bibliographies.
   When the workflows conflict, keep the first one simple. Make the additional
   capabilities available as the document grows.

Exclude lecture management, automatic course or date-based file creation, a
dedicated sidebar, a file tree, a generic package manager and a drawing editor.
Provide searchable Typst navigation through the user's preferred interface.

## Runtime and dependencies

| Component | Role |
|---|---|
| Neovim 0.11+ | Required. Use its native LSP, Tree-sitter, snippets, diagnostics and UI APIs. |
| Tinymist | Strongly recommended for language intelligence, formatting, compilation, diagnostics, exports and browser preview. |
| Typst Tree-sitter parser | Strongly recommended for reliable context detection, structural editing, automatic snippets and inline math display. Use the installed parser directly. |
| Typst CLI | Optional for direct compilation and template initialization. |
| External PDF viewer | Optional for live PDF preview. |
| Other Neovim plugins | Optional integrations only. |

Recommend Tinymist plus the parser for the full writing experience. Require no
plugin manager, Mason, nvim-treesitter, completion plugin or external snippet
engine. Prefer established tools and keep the dependency list short.

Implement `:checkhealth typst` to report available tools, missing capabilities
and installation guidance. Missing tools must leave unrelated features usable.
Without Tinymist, retain local editing and offer direct compilation when the CLI
is present. Without a reliable parse, allow manual snippets and skip uncertain
automatic edits or rendering. Explain unavailable actions when invoked.

## Configuration and profiles

Lazy-load for Typst buffers. `require("typst").setup({})` provides everyday
defaults. Give each module an independent `enabled` switch, validated options
and documented defaults. Let users call individual APIs without activating
unrelated modules. Switching profiles must respect explicit user overrides.

| Behavior | `default` | `lecture` |
|---|---|---|
| Manual snippets | On | On |
| Automatic snippets and math transformations | Off | On |
| Inline math rendering | Off | On |
| Start preview when opening a file | Off | Off |
| LSP intelligence when available | On | On |

Support a persistent profile choice in setup, user-defined named profiles under
`profiles`, and runtime switching with `:Typst profile lecture` or
`:Typst profile default`. Allow automatic snippets to be toggled independently
at runtime and in configuration. Preview availability is separate from autostart.

Example configuration with explicit overrides

```lua
require("typst").setup({
  profile = "lecture",
  snippets = { enabled = true, auto = true, packs = { "math", "greek", "calculus" } },
  math = { enabled = true, reveal = "line" },
  preview = { enabled = true, backend = "skim", update = "on_type" },
  mappings = { enabled = true, prefix = "<localleader>t" },
})
```

## Editor integration and public API

- Reuse an existing Tinymist client and its settings. Use Neovim's native LSP
  setup when needed. Preserve existing highlighting, formatting preferences,
  completion, diagnostics, mappings, global options and window state.
- Keep actions buffer-local where appropriate. Offer configurable default
  mappings under `<localleader>t`, descriptive `<Plug>` mappings, optional
  which-key integration and a way to disable all defaults. Never overwrite user
  bindings or take over Tab from completion or another snippet engine.
- Provide a single `:Typst` command with argument completion. Include `preview`,
  `compile`, `outline`, `citations`, `snippets`, `template` and `profile`. Expose
  actions for preview start/stop, entry pin/unpin and snippet toggling.
- Honor configured `vim.ui.select` and `vim.notify` providers. Support Snacks,
  Telescope and fzf-lua pickers. Use LSP completion compatible with blink.cmp
  and nvim-cmp, and `vim.diagnostic` compatible with Trouble.
- Document public Lua entry points per module. The intended API includes
  `typst.preview.start()`, `typst.preview.stop()`, `typst.compile.pdf()`,
  `typst.project.get_root()`, `typst.context.in_math()` and
  `typst.snippets.register(...)` on `local typst = require("typst")`.
  Support custom snippet definitions and preview backends. Expose documented
  Neovim `User` events for important lifecycle changes such as compilation,
  preview and profile changes. Consumers should need no internal imports.
- Expose inexpensive cached statusline components for compilation state, word
  and page counts, math context, active profile and preview state. Allow
  unavailable values. Leave layout to the user, lualine or heirline.

## Fast mathematical editing

Use [Gilles Castel's workflow](https://castel.dev/post/lecture-notes-1/) and
[Obsidian LaTeX Suite](https://github.com/artisticat1/obsidian-latex-suite) as
behavioral references. Favor idiomatic Typst and a small set of predictable,
high-frequency triggers. Preserve useful native syntax such as fractions with
`/`. Avoid surprising transformations in ordinary writing.

- Use native Neovim snippet expansion by default. Share definitions with an
  optional LuaSnip adapter. Allow pack selection, disabling individual snippets,
  overriding triggers, registering custom snippets and escaping an expansion.
- Curate packs for common math, Greek letters and symbols, algebra, calculus,
  linear algebra, logic and sets, probability and statistics, physics, document
  structure, figures, tables, references, theorems, proofs and definitions.
  Keep specialized packs opt-in.
- Distinguish math, prose, Typst code, references, comments and raw blocks.
  Respect strings and embedded code inside math. Disable automatic expansion
  in comments and raw blocks by default. Handle unfinished expressions
  conservatively. Do not guess when context is ambiguous.
- Prioritize intuitive symbol shortcuts, superscripts and subscripts, postfix
  wrapping, balanced operand capture and placeholder navigation. Examples such
  as `;a` → `alpha`, `xhat` → `hat(x)` and `(a+b)sr` → `(a+b)^2` illustrate the
  intended behavior. Keep the trigger list configurable. An unwanted expansion
  must be immediately undoable back to the original input.

### Optional inline math display

Show readable Unicode symbols in Normal mode using native conceal or extmarks.
For example, display `$ alpha + beta = gamma $` as `α + β = γ`. Preserve the exact
source for editing, saving, copying and compilation. Keep complex expressions
readable as source when a faithful representation is unavailable.

Reveal the current line in Insert mode by default when rendering is enabled.
Offer whole-buffer reveal during insertion and an always-source option. Restore
the display on leaving Insert mode and clean up plugin-owned state on disable.
Allow other renderers such as Markview to own the display without overlap.
In-editor preview is limited to inline mathematics.

## Projects and compilation

Resolve the entry document in this order for compilation, diagnostics, preview
and project navigation, including when editing an included chapter.

1. Explicitly pinned entry file.
2. Declarative project configuration.
3. Existing Tinymist project information.
4. An unambiguous `main.typ` discovered in the project.
5. Current file for standalone writing.

Offer manual pinning and unpinning. Surface ambiguous candidates for selection.
Keep the chosen entry consistent across services and isolate separate projects.
Treat `main.typ` as a convention. A package manifest alone cannot identify the
document the author wants to compile.

Support an optional `.typst.nvim.toml` with a restricted, validated set of
declarative options. Respect user settings and resolve project paths relative
to the project. Never automatically execute project Lua or shell commands.

```toml
[project]
main = "thesis.typ"
output = "build"

[preview]
backend = "skim"

[editing]
profile = "thesis"

[bibliography]
files = ["references.bib"]
```

## Live preview

- Offer Tinymist browser preview and external PDF readers. Support Skim on
  macOS, Zathura on Linux, SumatraPDF on Windows and custom viewer commands
  configured by the user. Open the viewer once and update the same PDF.
  Document any viewer settings needed to reload changed files.
- Support manual refresh, refresh on save and refresh after a configurable
  typing pause. Default to the typing pause during active live preview. Make
  clear that PDF updates while typing can write output from unsaved edits.
- Support forward and inverse navigation where the backend provides it.
  Distinguish PDF reload from source synchronization in documentation and
  health checks. Keep the last successful preview usable on compilation errors.

## Academic writing

### First deliverable for citations

Prove the local bibliography workflow in a working prototype before building
global library features. Use a real `references.bib` and a document containing
`#bibliography("references.bib")`. The prototype passes when the author can

1. Invoke `:Typst citations` and search by citation key or title.
2. Choose a result through the existing picker or native fallback.
3. Insert the correct `@citation-key` at the cursor.
4. Receive citation completion while typing references.

Prefer Tinymist's citation data. Deduplicate key/title variants and distinguish
citations from document labels. Validate this workflow before assuming that
completion exposes a complete bibliography or detailed metadata.

### Expanded academic workflows

- Discover local BibLaTeX and Hayagriva YAML libraries. After the prototype,
  support configured global libraries such as Zotero Better BibTeX exports,
  author and year search, bibliographic previews and opening associated PDFs.
- Provide searchable project outlines, navigation among included files and
  headings, label lookup, cross-reference insertion, and navigation to figures,
  tables and equations. Support structural selection and editing of equations
  and Typst constructs. Use pickers for navigation.
- Select and initialize existing templates. Discover packages and insert
  versioned imports. Delegate package downloads to Typst.
- Insert figures with correct Typst syntax and relative paths. Integrate with
  existing clipboard image tools and configured external drawing tools.

## Verification and release criteria

Keep keystroke processing local and immediate. Never compile synchronously on
the editing thread or scan the full document on each keystroke. Cancel stale
requests where supported, ignore outdated results and stop unused background
work. Typing stalls and unexpected text transformations block release.

Use headless Neovim tests for repeatable behavior and real integrations for
workflows that depend on external processes or interactive display. Verify

- An empty directory, a new unsaved note and a large multi-file thesis.
- Neovim 0.11 and current stable, recommended tools present and missing,
  native fallbacks and existing plugin configurations.
- Profile changes, toggling, context boundaries, nested operands, escape and
  undo, source preservation, Insert-mode reveal and cleanup.
- Pinned, ambiguous and standalone entries, diagnostics, failed compilations,
  preview refresh modes and viewer behavior on supported platforms.
- The local citation prototype, picker fallback, API examples and responsiveness
  during continuous typing. Record which external integrations were tested.

## Delivery order

Each milestone must leave a usable increment for the owner to try. Document
its configuration, public API, commands, limitations and verification steps.

| Milestone | Deliverable |
|---|---|
| 0. Foundation | Module boundaries, configuration, health checks and test infrastructure. |
| 1. Writing | Tinymist integration, compilation, diagnostics, formatting and project detection. |
| 2. Mathematics | Context detection, snippets, lecture profile and optional inline display. |
| 3. Preview | Browser and PDF backends, live updates and supported synchronization. |
| 4. Academic writing | Local citation prototype first, then references, project navigation and expanded bibliography support. |
| 5. Integrations | Templates, figures, packages and statusline APIs. |
| 6. Release preparation | Documentation, compatibility and performance testing, public API stabilization. |
