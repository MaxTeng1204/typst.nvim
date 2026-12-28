# Contributing to typst.nvim

## Report a problem

Try the [troubleshooting steps](doc/guide.md#troubleshooting) first. Include
a minimal Typst example, exact keystrokes, expected and actual behavior,
your profile, operating system, Neovim version and relevant results from
`:checkhealth typst`. Remove local paths, private references and credentials.

## Test a change

From the repository root, open a fresh note without your normal plugins.

```sh
nvim --clean --cmd 'set runtimepath^=.' notes.typ
```

Use `:Typst profile suite` to test automatic snippets. Add
`--cmd 'set runtimepath+=~/.local/share/nvim/site'` if your parser lives there.
Run the headless suite from the same directory.

```sh
nvim --clean --headless -l tests/run.lua
```

Keep changes focused. Add a regression test for bug fixes, update the
[guide](doc/guide.md) and [help](doc/typst.txt) for user-facing changes,
and report which versions and integrations you tested. See the
[verification guide](tests/README.md) for Neovim 0.11 and current stable,
the parser, compilers, pickers and preview. Use synthetic fixtures.

Contributions are distributed under the [MIT license](LICENSE).
