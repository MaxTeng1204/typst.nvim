# Typst projects and Tinymist

A named `.typ` buffer works on its own, including before its first save.
The nearest enclosing `.typst.nvim.toml`, `typst.toml`, or `.git` marks a
project root. In the absence of a marker, the plugin uses an enclosing Tinymist
workspace, an ancestor containing `main.typ`, or the buffer's directory.
A Typst package manifest marks a boundary between projects.

Compilation, preview, and navigation can use `typst.project.entry(buf, callback)`
to resolve the same entry. Resolution uses a session pin, `project.main` from
the project file, an entry path exposed by an attached Tinymist client's
configuration, a discovered `main.typ`, then the current file. Only a
`main.typ` in the current directory or an ancestor qualifies. Pin the entry
if your chapters live in a sibling directory. When several entries qualify,
the picker offers the current file as well. A standalone choice applies to
that file. A main document choice applies within the nearest qualifying
directory. Discovery skips hidden directories, symlink
directories, nested projects, and `project.output`. Discovery runs in batches
and caches the results for the project. Writing a `main.typ` or project marker
inside Neovim refreshes discovery.

Use `typst.project.pin(path)` to select an entry for the current project.
Pass a path relative to the project root or an absolute path within it.
Omit the path to pin the current buffer. `typst.project.unpin()` clears the pin
and any remembered picker choice for the current project. A named unsaved
buffer can serve as its own entry. If a pinned or configured entry is missing,
the plugin reports the path when an entry is requested. Set
`project = { enabled = false }` to use the current file as the entry and its
directory as the root.

## Project file

Place `.typst.nvim.toml` in the project root.

```toml
[project]
main = "thesis.typ"
output = "build"

[preview]
backend = "skim"

[editing]
profile = "thesis"

[bibliography]
files = ["references.bib", "extra.bib"]
```

These four sections and their shown keys form the supported TOML subset.
Use single- or double-quoted, single-line strings and an array of quoted paths
for `bibliography.files`. Arrays may span lines and include a trailing comma.
Use `#` for line comments. The plugin resolves paths against the project root,
rejects paths that escape it, and reports malformed files. Saving the project
file in Neovim applies changed profile and module settings to attached buffers,
including hidden buffers. A save leaves buffers with unchanged settings alone.
The project file contains only data.

`editing.profile` selects a built-in or user-defined profile when setup has
no explicit profile and the session has no runtime selection. Explicit setup
options also override project viewer and bibliography settings. A buffer-local
snippet toggle takes effect immediately and lasts until the buffer is wiped
or setup runs again.

## Lua

- `typst.project.get_root(buf?)` returns the absolute root for the buffer.
- `typst.project.options(buf?)` returns the parsed project sections with
  absolute paths. Treat the returned table as read-only.
- `typst.project.entry(buf, callback)` passes an absolute file path to
  `callback` after discovery or picker selection succeeds. It receives no path
  on cancellation or failure. The callback may run asynchronously.
- `typst.config.get(buf?)` returns the resolved settings for a buffer.
  `typst.profile(name)` selects and applies the session profile, `typst.config.names()`
  lists available profiles, and `typst.toggle()` toggles automatic snippets in
  the current buffer. Treat the resolved settings as read-only.

## Tinymist

The plugin reuses a Tinymist client attached to the buffer and honors a user
enabled native LSP configuration. It otherwise starts Tinymist through Neovim's
native LSP client when available on `PATH` or in Mason's bin directory.
An existing client keeps its settings. The plugin-started default enables
Typstyle formatting. `typst.lsp.format()` requests asynchronous formatting
from an attached Tinymist client that advertises it. Diagnostics use Neovim's
native LSP integration.

Tinymist's `pinMain` command applies to a whole client. The plugin sends the
resolved entry when that client serves only the matching project and clears
a pin it set when the entry returns to the standalone fallback. Shared
Tinymist clients may retain their own entry behavior across project roots.

The configuration, project, and LSP tests were run on Neovim 0.11.0 and 0.13.0.
Tinymist 0.15.14 was exercised on both with a named unsaved buffer, including
diagnostics, formatting, pinning, unpinning, and buffer unload.
