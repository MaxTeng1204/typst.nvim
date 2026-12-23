# Citations

Declare your local bibliography in the Typst source.

```typst
#bibliography("references.bib")
```

In a Typst buffer, run `:Typst citations` and choose an entry. Picker rows show
the citation key, title, author and year when available. With a native numbered
picker, choose **Search citations…** and enter part of any of those fields.
Selection inserts an `@key` at the cursor or replaces the reference under it.
If you change windows, buffers, cursor position or text before confirming,
run the picker again at the intended location.
Keys that require escaping use Typst's `#cite(label(...))` form.

- `:Typst citations info` shows the selected entry's bibliographic metadata
  through the configured notification provider.
- `:Typst citations open` opens the selected entry's first readable local PDF
  using Neovim's file opener. Relative attachment paths are resolved from the
  bibliography file. Better BibTeX `file` fields can include the PDF MIME type
  and a description.
- With Tinymist, use your LSP completion UI or Neovim's `CTRL-X CTRL-O` after
  typing `@`. The picker also uses Tinymist when the cursor is on a reference.
- Neovim's `CTRL-X CTRL-U` completes citation keys from cached bibliography
  files. typst.nvim installs this fallback when the buffer's `completefunc` is
  empty. It refreshes on buffer entry and save. Unchanged libraries reuse
  their parsed entries based on file size and modification time.

## Libraries

The picker also searches user-configured libraries such as Zotero Better
BibTeX exports.

```lua
require("typst").setup({
  citations = {
    enabled = true,
    files = { "~/Library/Bibliographies/references.bib" },
  },
})
```

`enabled` defaults to `true` and `files` defaults to an empty list. Relative
paths in this list are relative to the project root. Project-specific libraries
can be listed in `.typst.nvim.toml`.

```toml
[bibliography]
files = ["references.bib", "reading-list.yml"]
```

The fallback reads literal paths in `#bibliography` calls and follows literal
`#include` paths within the project. It reads `.bib`, `.yaml` and `.yml`.
The active document's bibliography takes precedence over extra libraries for
duplicate keys. Typst still needs a key in its own declared bibliography to
compile the citation.

Fallback metadata covers ordinary BibLaTeX entries with literal fields and
Hayagriva entries with simple scalar, list and block fields. Use Tinymist for
references in computed bibliography expressions. BibLaTeX string macros and
cross-references, general YAML anchors and aliases, and Zotero storage
identifiers are outside the fallback's coverage.

## Lua API

```lua
local citations = require("typst").citations
citations.pick()  -- Select and insert
citations.info()  -- Select and display metadata
citations.open()  -- Select and open a PDF
```

`attach(buf)` and `detach(buf)` manage the buffer-local completion fallback
and pending citation requests. typst.nvim normally calls them during its buffer
lifecycle.

## Verification

`tests/fixtures/citations/main.typ` declares a real `references.bib` with two
entries and has a separate document label. The tests invoke `:Typst citations`
through the native picker fallback, search by title, insert the matching key
and accept a citation through Insert-mode completion. They also cover
Hayagriva metadata, expanded library search, duplicate keys and local PDF
path resolution using an intercepted file opener.

```sh
NVIM_LOG_FILE=/dev/null nvim --clean --headless -l tests/run.lua
NVIM_LOG_FILE=/dev/null TYPST_TEST_TINYMIST="$HOME/.local/share/nvim/mason/bin/tinymist" \
  nvim --clean --headless --cmd 'set runtimepath^=.' -l tests/citations.lua
```

The suite passed on Neovim 0.11.0 and 0.13.0. Tinymist 0.15.14 returned
separate key and title items and an ordinary label for the fixture. The
live-server picker reduced those results to the two citation keys and inserted
the selected key. PDF resolution was tested headlessly.
