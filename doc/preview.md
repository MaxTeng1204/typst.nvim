# Compilation and live preview

Use `:Typst compile` to compile the resolved project entry as a PDF. You can run
it from an included chapter. The PDF uses the entry’s name and is written beside
the entry or into the directory set by `[project].output` in
`.typst.nvim.toml`. A shared output directory preserves the entry's relative
directory. For example, `papers/main.typ` builds to `build/papers/main.pdf`
when output is `build`. A successful compilation replaces the previous PDF in one
rename. Compilation errors keep the last successful file available.

Tinymist is preferred. The plugin recognizes Tinymist on PATH or in Mason’s
standard bin directory and uses the executable and settings of an attached
Tinymist client where applicable. The Typst CLI can compile saved files without
Tinymist. Compiler diagnostics with source locations appear through Neovim’s
diagnostic API. If `pdfinfo` is available, the plugin also caches the PDF page
count after compilation.

## Starting and updating preview

- `:Typst preview` starts the configured backend. `:Typst preview start skim`
  selects a backend explicitly.
- `:Typst preview refresh` refreshes the active preview on demand.
- `:Typst preview sync` jumps from the editor cursor to the corresponding
  preview position when the backend supports it.
- `:Typst preview stop` stops the session and its updates. An external PDF
  viewer can keep displaying the last successful file.

`preview.enabled` defaults to `true`, `preview.backend` defaults to
`"browser"`, and `preview.autostart` defaults to `false`.
`preview.update = "on_type"` refreshes after a pause of `preview.delay`
milliseconds, 500 by default. PDF preview can write a PDF from unsaved edits
while leaving the Typst source files untouched. With only the Typst CLI, PDF
preview refreshes from saved files. Use `"on_save"` for saved-source updates or
`"manual"` for explicit refreshes. Tinymist may also observe changes to files
on disk, including files changed outside Neovim.

Chapters that resolve to the same entry share a preview. Independent notes
in the same directory have separate previews. If the first PDF build fails,
correct the error and run the preview command again.

An active session follows project pin and entry changes. When the resolved
entry changes, the preview opens the new PDF or browser URL with the same
backend. If unpinning leaves multiple possible entries, start preview again
to select one.

## Backends

Browser synchronization is tested with Tinymist and Chrome. Automated PDF
tests check updates with a test viewer. Desktop reload still needs manual
verification in Skim on macOS, Zathura on Linux and SumatraPDF on Windows.
See the [verification guide](../tests/README.md).

| Backend | Requirements and behavior |
|---|---|
| `browser` | Tinymist serves the document on an ephemeral loopback port. Supports editor-to-preview scrolling and returns to the source when you double-click rendered text. |
| `skim` | Install Skim on macOS and enable **Check for file changes** and **Reload automatically** in Skim’s preferences. |
| `zathura` | Install Zathura and a PDF plugin on Linux. Keep file monitoring enabled so the document reloads after changes. |
| `sumatra` | Install SumatraPDF on Windows or put the portable executable on PATH. Keep `ReloadModifiedDocuments` enabled in its advanced settings. |

The built-in PDF viewers open one file per session and reload that file after
successful compilations. They provide PDF reload. The built-in forward and
inverse source navigation uses the Tinymist browser backend.

## Lua API

```lua
local typst = require("typst")

typst.compile.pdf(0, function(path)
  vim.notify("Compiled " .. path)
end)
local status = typst.compile.status()
local pages = typst.compile.pages()

typst.preview.start()
typst.preview.refresh()
typst.preview.sync()
local preview_status = typst.preview.status()
typst.preview.stop()
```

`compile.pdf(buf?, callback?)` compiles asynchronously. The optional callback
receives the absolute PDF path on success. `compile.status(buf?)` returns
`"idle"`, `"compiling"`, `"success"`, or `"error"`.
`compile.pages(buf?)` returns a cached page count or `nil`.
`preview.start(backend?)` starts a session from the current buffer.
`preview.status(buf?)` returns `"stopped"`, `"starting"`, or the active
backend name. `preview.stop(buf?)` stops the current session, or the session
started from the specified buffer. An omitted or zero buffer number refers to
the current buffer.

Register a custom PDF viewer with an argument vector. The absolute PDF path is
appended to it and passed as a separate argument.

```lua
typst.preview.register("myviewer", { command = { "my-pdf-viewer", "--reuse" } })
typst.preview.start("myviewer")
```

For custom integration, register `open(path, jump, fail)` instead of
`command`. Its return value is the handle passed to the optional
`update(handle, path)`, `sync(handle, file, line, byte_column)`, and
`stop(handle)` functions. Call `jump(file, line, byte_column)` to request
inverse navigation within the project, or `fail(message)` for a launch failure.
Line and byte-column positions are zero-based. The registered hooks run in
Neovim’s main loop and should return promptly.

## User events

Read event data with the autocmd callback’s `args.data`.

| Event | When it fires | Data |
|---|---|---|
| `TypstCompileStarted` | A new compilation begins | `buf`, `entry`, `path` |
| `TypstCompileFinished` | A compilation succeeds or fails | The start fields plus `success` and optional `error` |
| `TypstPreviewStarted` | The session opens a viewer | `buf`, `entry`, `backend`, and `path` or `url` |
| `TypstPreviewUpdated` | A PDF is replaced or a browser refresh is sent | The same fields as the preview start event |
| `TypstPreviewStopped` | A session is stopped or its startup fails | The same fields where available |
