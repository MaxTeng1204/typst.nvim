# Verification

Run the following checks from the repository root with Neovim 0.11 and current
stable. The runner executes every Lua test. Integrations that need a real
compiler, UI plugin or browser are opt-in. Test documents use temporary
directories. The intentionally invalid source in the compiler checks can print
an error about `missing_symbol`. The process exit code reports test success.

## Editor and compilers

```sh
export NVIM_LOG_FILE=/dev/null
nvim --clean --headless -l tests/run.lua
```

Add the Typst parser's runtime directory to exercise live input and screen
rendering. The typing check sends 600 characters to an embedded Neovim with
10,000 lines and reports elapsed time, including RPC and polling. It checks
input integrity and stalls. Timing varies by machine.

Set either or both executable paths to enable real tool checks. Adjust these
examples to your installation. Omit LuaSnip's directory for native snippets only.

```sh
export TYPST_TEST_TINYMIST="$HOME/.local/share/nvim/mason/bin/tinymist"
export TYPST_TEST_TYPST="$(command -v typst)"
nvim --clean --headless \
  --cmd 'set rtp+=~/.local/share/nvim/site rtp+=~/.local/share/nvim/lazy/LuaSnip' \
  -l tests/run.lua
```

These tests compile a 35-chapter document, check diagnostics and compare PDF
bytes after a failed build. With Tinymist, they verify citation lookup, LSP
reuse, unsaved chapter preview and pin changes through a test viewer. With
the CLI, they initialize a local template. No online package is needed.

GitHub Actions runs the bare, parser-only, and real-tool suites on Ubuntu
with both Neovim 0.11.0 and the current stable release. The parser and LuaSnip
use pinned commits. The real-tool suite verifies the release checksums for
Tinymist 0.15.14 and Typst 0.14.2. The workflow checks that the parser loads,
both compilers are executable, and LuaSnip loads before running tests in the
jobs that require them.

## Suite editing

Run the isolated input checks from the checkout with Neovim 0.11 and current
stable. Include the parser for automatic editing and screen checks. Omit the
site runtime path and use fresh Neovim data to check manual fallback.

```sh
test_data="$(mktemp -d)"
XDG_DATA_HOME="$test_data" NVIM_LOG_FILE=/dev/null nvim --clean --headless \
  --cmd 'set rtp+=~/.local/share/nvim/site' -l tests/suite.lua
```

For a hands-on check, launch a new, unsaved note from this checkout.

```sh
nvim --clean --cmd 'set rtp^=. rtp+=~/.local/share/nvim/site' "$(mktemp -d)/notes.typ"
```

1. Run `:Typst profile suite`. In Insert mode, type `mk`, pause, then type
   `@a` into the selected placeholder. Try `dm` on a blank line and type
   `@b` into its display equation. Try `@a` in prose to check that it stays literal.
2. Inside separate equations, type `x/y`, `//`, `par` followed by Tab,
   `dint`, and `iden4`. Check that slash stays native, placeholders can be
   filled and traversed with Tab, and the identity matrix has four rows.
3. On another line, enter `$ alpha + beta = gamma $`. Type quickly above
   and below it, including a newline, and check that the symbols stay steady.
   Move the Insert cursor onto the formula to reveal its source. Select
   `α` in the source of a math expression and press `S` to wrap it in `sqrt`.
4. Undo a recent expansion and check the original trigger. Run
   `:Typst suite disable` and check that Suite typing and contextual keys
   stop. Re-enable them with `:Typst suite enable`.

## Picker and renderer integrations


Use the relevant flags and installed plugin paths. Telescope needs Plenary
and fzf-lua needs fzf and access to a local Neovim socket. Each picker test
confirms and cancels a real selection and checks the callback window.

```sh
TYPST_TEST_SNACKS=1 TYPST_TEST_TELESCOPE=1 TYPST_TEST_FZF_LUA=1 \
  nvim --clean --headless --cmd 'set rtp^=.' \
  --cmd 'set rtp+=~/.local/share/nvim/lazy/snacks.nvim rtp+=~/.local/share/nvim/lazy/telescope.nvim' \
  --cmd 'set rtp+=~/.local/share/nvim/lazy/plenary.nvim rtp+=~/.local/share/nvim/lazy/fzf-lua' \
  -l tests/pickers_real.lua

TYPST_TEST_MARKVIEW=1 nvim --clean --headless --cmd 'set rtp^=.' \
  --cmd 'set rtp+=~/.local/share/nvim/site rtp+=~/.local/share/nvim/lazy/markview.nvim' \
  -l tests/markview.lua
```

## Browser synchronization

The optional browser test needs Tinymist, Node.js, Playwright Core and Google
Chrome. It serves a five-page document on loopback, asks the editor to scroll
to the last page, then double-clicks text there and checks the editor cursor.
Chrome runs headlessly with a temporary profile.

```sh
testdir="$(mktemp -d)"
npm install --prefix "$testdir" --ignore-scripts playwright-core
NODE_PATH="$testdir/node_modules" TYPST_TEST_BROWSER=1 \
  nvim --clean --headless --cmd 'set rtp^=.' -l tests/browser.lua
```

## Desktop viewer check

On each supported desktop, enable [viewer reload](../doc/preview.md#backends)
and open a disposable `main.typ` with Tinymist available.

1. Save a heading, then run `:Typst preview start skim` on macOS, replacing
   `skim` with `zathura` on Linux or `sumatra` on Windows.
2. Change the heading without saving. Confirm that the viewer updates the
   same PDF in one window after a pause and the source on disk stays unchanged.
3. Add `#missing_symbol()`. Confirm the last good PDF remains visible. Undo
   the error, edit the heading again and confirm that reload resumes.
4. Run `:Typst preview stop`. Check that further edits leave the PDF alone.
   Repeat with `preview.update` set to `"on_save"` and `"manual"`. Verify
   the respective triggers by saving and running `:Typst preview refresh`.

Record the OS, viewer and version alongside the result. The test viewer used
by the automated suite verifies PDF updates independently of desktop reload.
