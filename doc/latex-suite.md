# LaTeX Suite adaptation specification

This is an approved implementation target, with no claim that the features
below have shipped. The behavioral reference is
[artisticat1/obsidian-latex-suite at 6d70c748](https://github.com/artisticat1/obsidian-latex-suite/tree/6d70c7486634a23f6ce12ecea32ca51493c75058).
Use the pinned source when the README, DOCS and implementation differ. Implement
the workflows independently in Lua for Neovim 0.11+. Upstream code, configuration
and fixtures are reference data. Do not execute or copy them. Keep the existing
dependencies, privacy requirements and [project priorities](../AGENTS.md).

Each row below gives an upstream source path relative to the pinned tree and an
acceptance check. The IDs are for implementation and verification reports. An
equivalent passes when it delivers the stated editing outcome with Typst syntax
or the appropriate native editor control.

## Profiles, input and defaults

| ID | Upstream source | Target and acceptance |
|---|---|---|
| P1 | `src/settings/settings.ts`, `src/latex_suite.ts` | Leave `default`, `lecture`, existing user profiles and legacy packs unchanged. Add `suite` as an explicit opt-in inheriting lecture behavior, enabling the suite pack and suite editing actions. Extra actions and display options have independent switches. `suite` uses nonconflicting buffer-local shortcuts and the normal Insert-line reveal. Choosing `suite` opts into nonconflicting contextual keys including Tab. Other profiles require explicit opt-in. Preview never autostarts as a side effect. Compare effective config and mappings before and after each profile switch with explicit overrides. |
| P2 | `src/main.ts`, `src/settings/settings_tab*.ts`, `tests/settings.test.ts` | Use `setup`, user profiles, a native picker, help and `vim.notify` in place of an Obsidian settings pane, Electron editor and console. Show effective enabled features, trigger/action, context, source file, and parse or conflict errors. Support opening an explicitly configured definition or variables file for editing, reloading, restoring built-ins and clearing custom entries through config. Keep on-disk files under the author's control, with confirmation for any destructive editor action. Verify a file can be edited in Neovim, reloaded and used without restarting. |
| P3 | `src/settings/settings.ts`, `src/editor_context/options.ts`, `src/latex_suite.ts`, `DOCS.md` § IME keyboards | Default `snippets.ime = false` uses conservative input handling. Do not expand on dead keys, paste, completion insertion, intermediates of an identifiable composition, or a stale deferred edit. Opt-in `ime = true` may consider committed composition text if the UI can identify it safely. Document that terminals do not always expose composition events and retain manual triggers. Leave keyboard switching to the host or a trusted user autocmd observing math context. Verify non-ASCII input, combining characters, normal undo, paste and completion with both settings. No shell helper is needed. |
| P4 | `src/latex_suite.ts`, `DOCS.md` § Keymap order | Existing user mappings, an active completion menu and externally managed snippet sessions have precedence. In each mode an owned key is consumed only if an action succeeds. For collisions among eligible suite actions use empty-pair deletion, automatic snippet, explicit/manual snippet, own forward/back tabstop, fraction, enclosing-pair exit inside a structure, row/cell/structure exit, ordinary forward/reverse tab-out, then closing-delimiter overtype. Fallback is the original editor key. Test each collision and declined action in both Insert and Select mode as applicable. Never remap Tab or Enter globally. |
| P5 | `src/features/editor_commands.ts`, `DOCS.md` § Vim | Native Visual and Select modes provide the host's selection bridge, including `<C-g>`. Keep native modes, undo, repeat and macros. Expose visual actions through buffer-local `<Plug>` mappings, plus an opt-in Normal-mode math-row-below action analogous to `o`. An opt-in `o` binding behaves like original `o` elsewhere. Direct visual letters and delimiter keys require explicit opt-in because e.g. `U` changes case in Visual mode. Map only conflict-free keys. Test local/global and prefix collisions, active popup, native/LuaSnip ownership, profile change, and removal of only plugin-owned maps. |

Use the existing profile, attach/detach and command infrastructure. Keep
`snippets.enabled`, `snippets.auto`, `snippets.packs`, `snippets.engine`,
`mappings.enabled` and `math.reveal` semantics. A runtime toggle applies to the
current buffer using the existing configuration precedence. Setup and explicit
user overrides still win over profile defaults. A project's declarative
profile choice can select configured behavior. It cannot supply executable
definitions, add file roots or authorize an editor key override.

## Rule, context and file acceptance

| ID | Upstream source | Target and acceptance |
|---|---|---|
| R1 | `src/snippets/parse.ts`, `snippets.ts` and `sort.ts` in the same directory | Support a validated Suite rule with literal or regex `trigger`, `replacement`, `options`, `description`, `priority` (default 0, negatives allowed), `flags`, `triggerKey`, `triggerAfter`, `language`, `includedMacros`, `excludedMacros`, `excludedEnvironments`, `includedPaths`, `context`. Keep legacy `body`, `pack`, `auto`, `postfix`, `enabled` and replacement-by-pack-and-trigger. Suite definitions without a pack are custom and usable without selecting a pack. Use stable order by descending priority, longer eligible trigger, then definition order. Explicit user replacement/disable takes precedence over the same built-in rule in its scope. Unknown fields, invalid keys/patterns and impossible combinations report the field and source. Test duplicates, empty/zero-width typing triggers, case-sensitive ties and callback refusal. |
| R2 | `src/editor_context/options.ts`, `tests/context.test.ts`, `tests/mathjax-parser.test.ts` | Map `m` to Typst math, `M` to display and `n` to inline. Display is Typst's whitespace-delimited equation form, even on one line. `t` is prose, `T` text inside math, `c` fenced raw block and `C` inline raw. `language` matches a raw block's exact info tag. Options are a union of selected modes, `T` alone applies to math text in either equation form, and absence of a mode means any eligible context. `A` is automatic, `r` regex, `v` a nonempty selection, `w` both word boundaries and `U` explicit skip-undo behavior. Regex and visual are mutually exclusive. Recognize actual Typst math within content, headings, lists, quotes, and table cells. Do not classify escaped dollars, comments, strings, references, embedded code or ordinary raw text as math. Explicit raw rules may operate within their own scopes. Test both sides of delimiters, multiline comments and unfinished or ambiguous input. |
| R3 | `src/snippets/parse.ts`, `snippets.ts`, `src/features/run_snippets.ts`, `DOCS.md` § Regex snippets | Match a bounded suffix ending at the byte cursor. Optional literal or regex `triggerAfter` matches at the start of the right-hand text and consumes that match, with a combined validated range. `w` uses configurable delimiters or buffer boundaries and respects Unicode bytes. An escaped trigger is left literal. Use native Vim pattern capabilities with a documented dialect and examples for alternation, groups, anchors, lookaround or equivalent predicates, and multiline matching. Map `i/m/s/u` semantics where representable and diagnose unsupported expressions, including ECMAScript `v` set syntax. Offer explicit native classes or trusted Lua predicates for those expressions. No JS regex parser or runtime. Preserve capture order including suffix captures, full trigger as callback index 0, and named groups where the matcher can identify them. Test both anchors, right-side consumption and refusal across protected spans or an empty regex match. |
| R4 | `src/snippets/parse.ts`, `src/latex_suite.ts`, `DOCS.md` § Snippets | Automatic typing requires a text trigger and `snippets.auto`. Manual expansion by the default dispatch key uses a matching manual rule. A rule with a nonempty `triggerKey` and manual text trigger needs both. A dedicated key-only rule inserts at the cursor with a zero-length edit range. The dedicated key on an automatic rule invokes its key action without requiring the typed trigger. Empty keys are ignored. Visual rules use one direct character or a dedicated key and consume a selected range only. Infer a visual rule for an unambiguous `${VISUAL}` shorthand. Verify the same text can have an automatic form and a separate explicit expansion, and key-only actions never match ordinary typing. |
| R5 | `src/editor_context/default_text_areas.ts`, `src/snippets/environment.ts`, `tests/mathlessArgs.test.ts`, `tests/snippet-env.test.ts` | Scope to Typst syntax and argument roles. A bare name in a macro list means positional argument 0. `{ name = ..., arguments = { 0, 1 } }` matches those zero-based positions, omitted arguments match all. Match parsed enclosing native calls, delimiters and alignment regions for environment exclusions. Model text-in-math and restricted arguments separately, e.g. operator names, colors, unit or chemistry inputs and quoted text. Explicit inclusion can allow an opted-in rule in that exact restricted argument, but explicit exclusion or a hard protected boundary wins. Use the actual innermost matching scopes, not text that resembles a command. Test separate arguments, nested calls, a string with dollars, an inline math formula in content and compatible `context.at` results. |
| R6 | `src/snippets/parse.ts`, `src/latex_suite.ts`, `tests/snippets/{context-snippets,folder-snippets}.ts` | `includedPaths` may be a glob, an OR-list of globs, or one trusted Lua predicate. Use normalized project-relative paths or file-directory-relative paths for standalone files, with documented `**` and separator behavior. An unnamed buffer cannot satisfy a file glob. Re-evaluate only on attach, name/root change or definition reload. Trusted `context` predicates get node, buffer and classified context, combine by OR, and share results per keystroke for identical callbacks at the same context. Prefer predicates over importing Obsidian tags or metadata caches. Test tagged/header-based predicates, nested project isolation, rename and refusal/error without suppressing unrelated rules. |
| R7 | `src/snippets/luasnip_api/{index,node}.ts`, `src/snippets/parse.ts`, `DOCS.md` §§ Variables, Function snippets, Nodes | Suite replacement accepts a string, a list of nodes, or a trusted Lua callback returning either or declining with nil/false. Pass the matched trigger, regex match table, or visual selection as arg 1 and read-only-by-contract context as arg 2. `$0`, `$1`, `${0:value}` are zero-based Suite jumps, distinct from legacy LSP syntax. `[[0]]` is the first regex capture, not the full match. Append suffix captures after prefix captures. Node helpers insert text, a placeholder, or a numeric/named capture with a default. Expose wrapper/composition behavior through node lists. Expand trigger variables in both patterns, including `GREEK`, `SYMBOL`, `MORE_SYMBOLS` and `ACCENT`, retaining unknown variable text or diagnosing an invalid compiled pattern. Treat captures and selection as literal snippet text, including dollar signs, braces and backslashes. Test callback refusal/error, missing captures, named captures where supported and repeated placeholders. |
| R8 | `tests/snippet-tabstops.test.ts`, `src/snippets/{tabstop,snippet_management}.ts`, `src/snippets/codemirror/history.ts` | Use native snippets and the existing optional LuaSnip adapter. Jump next/previous through ascending Suite indices, link repeated indices, select defaults and finish after the final stop. Mirror text via the engine rather than add simultaneous Neovim cursors. Keep parent stops usable through nested expansion where supported or fall back safely without a corrupt session. Default undo restores typed trigger text with one undo, `U` explicitly allows the state before the final triggering key. Undo/redo must not leave stale extmarks or selection. Trimming trailing inline snippet whitespace is independently configurable and preserves placeholder ranges. Optional recursive expansion is off at depth 0, bounded when enabled, and stops on no change, cycle or failure. Test nested snippets, echoed fields, multiple stops, cursor movement, canceled sessions, undo/redo and both engines. |
| R9 | `src/features/run_snippets.ts`, `src/snippets/luasnip_api/node.ts`, `DOCS.md` § Visual snippets | Normalize a nonempty characterwise or linewise selection to a byte range. Supply `${VISUAL}` and `${VISUAL_ORIGINAL}` via capture helpers for normalized and exact selection. Preserve common indentation and Typst surrounding list or content structure when wrapping, with a conservative refusal for mixed scopes or discontinuous/blockwise selections. Never drop composite markers or rewrite unselected text. Native Neovim has one Visual selection, so repeat individual actions or let an external multi-cursor plugin own its selections. Verify reversed selection, Unicode endpoint, literal `$5`, multiline indentation and re-selection of a result with no placeholder. |
| R10 | `src/settings/file_watch.ts`, `src/settings/settings_tab2.ts`, `src/main.ts`, `DOCS.md` §§ Snippet files, Snippet variable files | Load explicit JSON files/directories from user setup through `snippets.files` and `snippets.variable_files`. Definition files hold lists of Suite rules, variable files are maps and accept bare and wrapped names. Resolve configured paths independently of per-buffer cwd, with `~` and absolute paths supported. Discover JSON under a configured directory in deterministic relative-path order without following symlinks outside it. Reject code, function fields in JSON, malformed mappings and excessive input. Merge variable defaults, files in configured order, then explicit setup variables. Apply file and setup rules after built-ins, and keep explicit runtime registrations across file reloads. Stage and validate a reload before swapping definitions, variables and derived mappings. On malformed writes retain the last good definitions and identify the source. Reload on relevant writes, including create/delete or replacement in configured directories, or by explicit command. Coalesce watcher events, close watchers when unused and keep file I/O off key handlers. Use native file editing/completion for path suggestion and quick syntax help. JS/default exports, executable Markdown, arbitrary vault traversal and resetting files on disk have no safe native import; use data conversion or trusted Lua in the user's config. Verify merging, rename, delete, invalid data, external paths, removal, and a malicious-looking JSON value that only remains data. |
| R11 | `src/api.d.ts`, `src/main.ts`, `src/snippets/luasnip_api/index.ts`, `DOCS.md` §§ Nodes, IME | Provide public registration, insertion, matching context, and per-buffer disable/cleanup through the existing module APIs. Expose math-context changes to trusted Lua via an event or callback for integration with native tooling, with transition deduplication and cleanup. Editable Typst function allowlists and custom argument scopes replace `ALL_MACROS` and `addMathlessMacros`. Declarative display maps replace `addRawConcealMaps`. CodeMirror views, transactions, language selection/debug objects and private test hooks map to buffer/Tree-sitter state, native dispatch and debug traces. They are not compatibility APIs. Test public access through `require("typst")`, passing a change through the snippet engine and disabling a buffer without changing another. |

### Shared interfaces

Implement phase one against the owner-coordinated interfaces. These are design
contracts, not commands or APIs available in the checkout today.

- `typst.snippet_rules.prepare(def, variables?)` validates and copies a
  definition, retaining fields and normalizing `auto`, `regex`, `visual`,
  `word`, `skip_undo`, priority and pack. `match(rule, prefix, suffix)`
  returns a match table with the matched cursor suffix as `match.after` or nil,
  full trigger text at `[0]`, captures at `[1..]`, and named groups where
  supported. The editor validates and consumes the extra suffix bytes and
  exposes the suffix match as `info.triggerAfter`. `render(rule, match, info)` returns an LSP snippet string
  or declines. Propagate callback errors to the protected caller.
- `typst.snippet_context.prepare(buf, rule)` evaluates file eligibility.
  `check(rule, buf, srow, scol, erow, ecol, cache, manual)` returns context or
  declines. Ranges are zero-based byte coordinates, end exclusive, with
  zero-length ranges valid for direct keys. Context carries `buf`, `row`,
  `col`, `node`, `ctx`, `path`, `range`, and `selection`/`original`
  for a visual action. Without a parser retain unscoped manual expansion
  and the existing picker. Do not silently relax a scoped edit.
- `typst.snippets.register(def)` retains legacy `body` and adds Suite
  `replacement`. `expand(key?)`, `visual(key, selection)` and
  `jump(direction)` return a handled boolean. Visual input has named byte
  coordinates `srow, scol, erow, ecol`, `text` and `original`. Re-export
  `text_node`, `tabstop_node`, `capture_node` and a table of `variables`.
  `typst.suite` returns the opt-in rule pack.
- `typst.snippet_files.load(options)` returns definitions and variables.
  `typst.snippet_keys.attach(buf, rules, options)` and `detach(buf)`
  manage buffer-local mappings and refresh on registration/reload. Config
  adds `snippets.definitions`, `variables`, `files`, `variable_files`,
  `tab` and `ime`. Keep the old fields and lifecycle.

Phase two extends the same contracts.

- `snippets.insert(spec)` takes an optional explicit byte range and a Suite
  replacement. Plain text transformations inside an active snippet may
  preserve its stops. `snippets.reload(buf?)` preserves the last valid
  snapshot on error. Use `snippet_files.watch(buf, options, callback)` and
  `detach(buf)` for watch ownership. `scopes.check` reads effective options
  through `cache.options`. `rules.match` can accept word delimiters as arg 4.
- Defaults for new snippet controls are `trim = true`, `recursion = 0`,
  `debug = "off"`, `word_delimiters = ""` (built-in boundaries), and empty
  `text_macros`, `restricted_macros`, `math_languages` and
  `typst_languages` user lists. The classifier retains its protected
  native defaults. The last two lists are explicit raw-language opt-ins.
- `require("typst").editing.run(action[, char])` dispatches `delete`,
  `fraction`, `inner`, `row`, `cell`, `exit`, `forward`, `backward`,
  `close` and `open_row`. Expose `editing.box()`, `select()` and `enlarge()`.
  The `editing.enabled` gate is off until opted into. Beneath that gate enable
  `matrix`, `tabout`, `auto_delete` and `enlarge`, keep `fraction` and
  `enlarge_space` false, and set `exit_at_edge = true`. Default fraction
  controls use `frac`, breaks `+-=,;&<>`, exclude `op`, and join with
  `dot`. Use `mat`, `cases` and `vec` in `matrix_names`, basic closing
  delimiters in `closers`, and `sum`, `integral`, `frac`, `product`,
  `union.big` and `sect.big` in `enlarge_triggers`.
- `editing.keys` accepts per-action Vim or equivalent CodeMirror-style key
  spellings. An empty string disables a binding. The suite uses
  `<Tab>`/`<S-Tab>` for shared dispatch, `<CR>`/`<S-CR>` for row/exit,
  `o` for row below, `<BS>` for pair deletion and `/` only with fraction
  wrapping enabled. The three snippet entry points use
  `<Plug>(TypstSnippetExpand)`, `<Plug>(TypstSnippetNext)` and
  `<Plug>(TypstSnippetPrev)`. Dispatch back to the native key on a miss.
- Extend `math` with `symbols`, `reveal_delay` (default 0 ms), `extended`,
  `brackets`, `highlight`, `dollars`, `popup`, `popup_above` (true),
  `popup_cursor` (`▶`), `popup_highlight` and `clickable`. Suite starts
  with extended rendering, bracket colors, pair and dollar highlights,
  and the inline inspector. Mouse navigation remains explicitly gated
  by `clickable` and the existing editor mouse setting.

## Structural editing and display acceptance

| ID | Upstream source | Native Typst behavior and acceptance |
|---|---|---|
| E1 | `src/features/autofraction.ts`, `README.md` § Auto-fraction, `src/settings/settings.ts` | Preserve native `a/b` and expose an explicit fraction action by default. The opt-in slash binding uses a selected numerator or captures the balanced operand immediately before the cursor, allowing nested delimiters. Stop at a newline, math boundary or configured breaking tokens. Allow configured glue tokens, exclusions by context and native fraction formatter. Emit native `(numerator)/($placeholder)` or `frac(numerator, denominator)` with a denominator stop and exit stop. Avoid redundant grouping only when semantics agree. Test `x`, nested `(a + b(c + d))`, selection, unary sign, empty/ambiguous operand, escaping, units and excluded positions. Undo restores the original typed slash or selection. |
| E2 | `src/editor_extensions/autoDelete$.ts`, `tests/autodelete$.test.ts`, `src/editor_extensions/highlight_dollar.ts` | An opt-in Backspace action deletes an isolated empty inline math pair (including any plugin-inserted empty scaffold) with the cursor in its interior. Preserve neighboring prose, indentation and marks. Leave a nonempty, unmatched, escaped or ambiguously paired delimiter to native deletion. Separately highlight actual matching math dollars, including an unambiguous empty pair. Verify mid-line and leading empty pairs, a nonempty formula, comments, raws and disabling either control. |
| E3 | `src/features/matrix_shortcuts.ts`, `src/features/editor_commands.ts`, `tests/matrixShortcuts.test.ts` | Enable configurable cell/row/exit actions for recognized `mat`, `vec`, `cases`, array/grid equivalents, aligned/gathered equations and opted-in equivalent calls. `mat` uses comma cells and semicolon rows, `vec`/`cases` use comma entries and Typst alignment uses `&` and an equation line break `\`. Preserve indentation and repeated alignment prefixes. In multiline structures go to the following logical row or past the closer, and in compact structures jump past the closer. A closer within a matrix cell takes precedence over adding a cell on a shared key. Exit/row/cell actions decline in text arguments, selections or unsupported layouts. Verify inline/multiline and nested calls, row-below fallback to native behavior, and asymmetric cells. |
| E4 | `src/features/tabout.ts`, `tests/tabout.test.ts`, `DOCS.md` § Keymap order | Provide forward and reverse jumps over parser-verified delimiters, groups and equation edges. Closers are configurable, including native absolute/norm/angle/floor/ceil delimiters and one-sided `lr`. A forward jump inside an enclosing pair exits that pair before a generic next closer. Reverse reaches the nearest opener or the beginning of the equation. Exit equations only when trivia remains to the relevant edge by default. Allow an option to relax that restriction. Optional overtype consumes only a typed matching closer immediately under the cursor. Test nested and mismatched pairs, one-sided delimiters, before/after equation whitespace, multiline matrices, selection and raw/code fallback. |
| E5 | `src/features/auto_enlarge_brackets.ts`, `tests/autoEnlargeBrackets.test.ts` | Offer a sized delimiter action for pairs enclosing a newly inserted tall construct such as `sum`, `integral`, `frac`, `product` or large set operators. Use native automatic delimiter sizing where it already yields the result. Add `lr` only for an eligible pair that needs explicit sizing. Configurable trigger set and spacing apply to inserted wrappers only. Respect already sized groups and skip nonenclosing or unrelated pairs, malformed input, math boundary dollars and syntactic braces. Test positive fraction/sum/integral, unrelated expansion, nested pair, already sized form, whitespace config and one undo for expansion plus sizing. |
| E6 | `src/features/editor_commands.ts`, `README.md` § Editor commands | Select the current equation's inner content with a dedicated action, preserving existing structural select. Exclude boundary dollars and scaffolding newlines. Box the inner content while preserving inline/display distinction, labels, indent and cursor/selection. Use native Typst layout, for example embedded `#box(stroke: .5pt, inset: 3pt)[$ x + y $]` as an atom where appropriate. Offer enable/disable/toggle for the upstream editing group (snippets, fraction, structure shortcuts, tab-out and resizing), and independent conceal toggle. No global setting changes. Verify command availability and primary buffer scope, math-only mutations, idempotent cleanup and nonmath refusal. |
| V1 | `src/editor_extensions/{conceal,conceal_fns,conceal_maps}.ts`, `tests/conceal.test.ts` | Extend inline renderable math with native glyphs for symbols/Greek, operator names, compact fractions, scripts, bar/dot/hat accents, mapped delimiters including `lr`, blackboard/script/fraktur and supported font modifiers, text, sets, bra-ket and safe styling. Offer override/disable maps for `cmd_symbols`, `not_remap`, `operators`, `fractions`, `greek`, `map_super`, `map_sub`, `bar`, `dot`, `hat`, `brackets`, `leftrightBrackets`, `mathbb`, `mathscrcal`, `mathfrak`, `function_macros` or documented native names mapped to those families. Use string overrides, explicit disable (false in Lua or null in JSON) and switches for operator/functions. Keep unsupported, ambiguous, or lossy expressions in source. Test an operator, a mapped fraction, composed accent, grapheme-aware attachment, text and color handling, disabled/overridden glyph, malformed input, and byte-for-byte source/copy/compile. Font support is a terminal or GUI setting. |
| V2 | `src/editor_extensions/conceal.ts`, `src/settings/settings.ts`, `tests/{conceal,excalidraw}.test.ts` | Keep current `line`, `buffer` and `source` modes. Add optional cursor-local reveal and a nonnegative dwell delay, cancelable on movement/focus/mode/disable. Never defer the Insert cursor line's source reveal. Presentation belongs to the active window and uses only plugin-owned decorations. Respect existing renderers including Markview and the user's conceal settings. Drawing/Canvas uses a focused real Typst buffer or split invoking the same renderer. No drawing model or global conceal toggles. Verify split focus, delayed cancellation, fresh and stale parse frames, resize, disabled renderer, other highlighters and repeated attach/detach. |
| V3 | `src/editor_extensions/highlight_brackets.ts`, `tests/highlight-brackets.test.ts` | Independently enable depth-based bracket color and adjacent/enclosing-pair emphasis, plus E2's math-delimiter pairing. Use configurable Neovim highlight groups and matched parsed nesting. Handle mixed sizes and nested groups, unmatched and one-sided forms conservatively, and leave literal text/escaped syntax alone. Verify siblings reuse depth colors, highlighting follows cursor and new parse, and colorscheme changes and detach remove only plugin-owned marks. |
| V4 | `src/editor_extensions/math_tooltip.ts`, `tests/math-tooltip.test.ts` | Provide an optional inline-equation inspector in a native floating window with above/below preference, source cursor indicator, optional pair emphasis and safe source jumps from mapped glyphs. Terminal floats display source or faithful glyphs. Complex typesetting and display equations use the existing explicit Tinymist/PDF preview and its supported source sync. Keep the float off in existing profiles and on in `suite` unless overridden, close on exit/window change, and suppress or reposition around completion, selection, mouse drag and constrained viewports. No Markdown Live Preview layer or DOM/MathJax runtime. Verify active note focus, inline equation in a narrow split or Typst table, resize and dismissal, keyed/click jump where the frontend supports mouse input, and no document mutation. |

For `forceMathLanguages` and `forceLatexLanguages`, use the native math
classifier plus explicit language-scoped raw snippets (R2) and trusted custom
context (R6). A raw `math` or `latex` fence still represents literal source in
Typst. Configurably scope helpers there only by explicit selection of that
language and keep its syntax separate. Do not reinterpret TeX dollar,
parenthesis, bracket or HTML wrappers as Typst or compile the raw text.
Markdown comments, callouts/tasks, HTML math wrappers, Canvas and Excalidraw
tests instead require containment in actual Typst syntax and views (R2, R9,
V2, V4). Developer parser/conceal/snippet log levels and load/reset notices
map to opt-in diagnostics in Neovim, with a quiet default and no per-key log
spam. Upstream obsolete-editor, mobile IME, and settings migration notices
map to capability reporting in `:checkhealth typst` and a migration guide
for trigger and data formats. Keep native terminology and use the editor's
standard messages rather than imitate browser settings or install fonts.

## Default snippet inventory

Cover every active family in `src/default_snippets.js`. Implement equivalent
actions in the suite pack and record a trigger-to-test mapping, including when
a native token already delivers the result. Typed abbreviations are automatic
only where the surrounding syntax is unambiguous. For ambiguous aliases, keep
an explicit binding or manual expansion available. Leave default and lecture
triggers, including their semicolon Greek aliases, intact. Use independent
rule IDs when a trigger intentionally has more than one scope or invocation.

| ID | Upstream lines and triggers | Native output and acceptance |
|---|---|---|
| S1 | `5–59` — `mk` in prose and math text, `dm`, inline/display `beg` | `mk` creates inline `$…$` with a stop. In text content nested inside math it can insert a native inline equation. In a literal string offer an explicit, safe conversion to content or decline without breaking the string. `dm` produces one whitespace-delimited Typst display equation, preserves list/quote indentation and refuses when it would capture trailing prose. `beg` starts a selected native wrapper or a user-defined math call, with multiline form in display math. No duplicate environment terminator exists in Typst. Test inline/display, empty/indented lines, a list continuation, trailing prose and a math-text case. |
| S2 | `67–90, 274–288` — `@a @b @g @G @d @D @e :e @z @t @T :t @i @k @l @L @s @S @u @U @o @O ome Ome`; Greek/symbol name fixups, their exponent and accent postfixes | Map the 24 aliases to the corresponding native symbol, with distinct lower/uppercase, epsilon and theta variants. Keep existing native names without adding a backslash. Apply postfixes to whole named symbols as well as letters, respecting optional separator spaces and token boundaries. Test every alias and do not rewrite a Typst `@reference` in prose, a native full symbol prefix, or chemistry/units text. |
| S3 | `93–118` — `text`, quote shorthand including line-start variant, `sr cb rd _ sts sq Nrt // ee invs`, `exp/log/ln conj Re Im bf rm det trace` | Use math strings/content for text, native attachments `x^2`, `x^3`, `x^(…)`, `x_(…)`, `x_("…")`, `sqrt`, `root(n, …)`, `frac`, `e^(…)`, inverse/conjugate attachments, and `bold`, `upright`, built-in operators or `op("Tr")`. Preserve literal quote, underscore and line-comment editing unless the explicit smart alias can be applied safely. A manual `//` fraction action remains available even when native Typst interprets it as a comment. Test placeholders and not expanding inside an already complete text segment. |
| S4 | `121–212` — postfix and standalone `hat bar dot ddot tilde und vec`, `cdot`, bold punctuation variants, `pmod`, simple/Greek/accented/nested-accent digit subscripts and continued subscripts, `xnn xii xjj xp1 ynn yii yjj` | Use native accents, `bold`, `dot(x)` for a single dot, `accent(x, "¨")` for a double dot, and native dot symbols for multiplication. Example `xhat` → `hat(x)`, `(a+b)sr` → `(a+b)^2`. Implement parenthesized modulo with a native operator. Append multi-digit subscripts to the same attachment, preserve digits in unit and chemistry scopes, and separate a known operator from an adjacent number only when needed. Test `x3`, adding `4`, `alpha3`, `dot(arrow(a))` with a multi-digit subscript, longest `ddot` versus `dot`, and the intended `xii` behavior regardless of the upstream leading backslash. |
| S5 | `215–266` — `ooo sum prod lim +- -+ ... nabl xx ** para deg === != >= <= >> << simm sim= prop <-> -> !> => =< and orr inn notin`, set-difference backslashes, `sub= sup= eset set`, (non)existence repair, `LL HH CC RR ZZ NN QQ` | Use native symbols and grouped operator templates. Keep Typst's valid operator spellings as typed where equivalent. Offer manual bound forms for sum/product and a limit template. Use `cal` and `bb` for alphabets, native unions/intersections, quantifiers, arrows, relations, degree and braces. Protect longer relation tokens and native prefixes. Existence text resolves to the intended token instead of splitting `xi` out of a larger identifier. Test each alias and both bound/unbound forms, literal punctuation and empty/all-symbol contexts. |
| S6 | `292–316` — `par parN parn paXY ddt int dint oint iint iiint oinf infi`, direct and inverse trigonometric names | Use `frac(partial y, partial x)`, repeated order fields, `dif`, native integral symbols and their limits/differentials. Keep `par`, captured `paXY` and plain-integral template available manually. Use native named functions or `op("arcsec")`-style operators when there is no native equivalent. Verify shared higher derivative index, integrand and differential stops, bounds/variant symbols, and continued ordinary Typst typing after a function name. |
| S7 | `319–324, 392–394` — `U O B C K S` and three visual bracket wraps | Wrap with `underbrace`, `overbrace`, `attach` below, `cancel`, annotated cancellation via `attach(cancel(x), tr: …)`, `sqrt`, and native grouped delimiters. Preserve the selected bytes and any surrounding indentation. Check every action with a selection, no-selection fallthrough, undo and user-map priority. |
| S8 | `328–345` — `kbt msun dag o+ ox bra ket brk outer pu cee he4 he3 iso` | Native constants such as `k_B T` and `M_⊙`, dagger and tensor/direct-sum operators. Build bra, ket and bra-ket with native sized angle/bar delimiters, e.g. `lr(angle.l x mid(bar.v) y angle.r)`, and link the state fields in outer products. For units expose editable value and upright unit with math spacing. For chemistry offer a native reaction/formula template with upright elements, subscripts, charge attachments and native arrows. Use `attach("He", tl: 4, bl: 2)`-style isotope notation. MathJax's unit/reaction mini-language is host-specific. Preserve the authoring workflow via native templates, including explicit registration of a user's own formatter. Test reaction and units syntax, isotope mass/number, linked quantum slots and that protective scopes keep the typed formula intact. |
| S9 | `351–382` — `pmat bmat Bmat vmat Vmat matrix cases array align` in inline and display math, plus environment names from `matrixShortcutsEnvNames` | Use `mat` with parentheses, square, brace, single-bar, double-bar or no delimiters (`delim: #none`), `cases`, native `&` aligned rows and gather-style unaligned rows. Offer aliases for upstream variants and preserve the multiline versus compact layouts. An array uses Typst matrix alignment, with native tables available through the existing document pack for non-math tabulation. Test each delimiter and row/cell motions from E3, with escaped punctuation and differently nested calls. |
| S10 | `385–402` — `avg norm Norm ceil floor mod`, Insert opener pairs `( [ {`, `lr( lr{ lr[ lr\| lra` | Use native angle delimiters, absolute value, norm, ceiling and floor, paired placeholders and `lr`. Supply single/double-bar variants and keep modulo operator distinct from absolute value. Let user autopair plugins own their mappings. Verify optional close overtype, correct exits and refusal when pairing is ambiguous. |
| S11 | `428–482` — suppression/spacing while typing known macro prefixes, `tayl`, `idenN` | Guard prefixes of known native names (plus explicit user names) and keep unknown identifiers intact unless a proven token boundary justifies spacing. Avoid upstream's backslash auto-insertion and global macro scan. Taylor uses linked `f/x/h` fields and a final stop. Identity matrix is computed locally with a validated positive, bounded dimension and valid `mat` rows, with refusal for zero and oversized requests. Test mixed prefixes, repeat-link updates and dimensions 1, 4 and out of range. |
| S12 | `61–64, 405–425, 484–532` — commented examples and hooks | Document optional source-preserving adaptations for smart dashes and writing a letter, Greek name or simple equation in prose as inline math. Keep these out of the active pack because Typst already interprets meaningful punctuation and notes should remain predictable. Document disabling a conceal map entry and a trusted context listener for external keyboard switching. No copied script or automatic shell execution. Verify the default pack leaves those prose examples alone. |

## Planned controls and examples

Extend the existing `:Typst` command with completion for actions under
`snippets` and `math`. Provide explicit actions for matching expansion,
placeholder next/previous, visual wrapping, fraction, structure cell/row/exit,
forward/reverse tab-out, inner-equation select, boxing and inline inspector.
Expose descriptive `<Plug>` mappings for the same actions. Reuse
`:Typst snippets [pick|expand|toggle|reload]` and expose editing the configured
JSON files through the native picker. Use `:Typst suite [enable|disable|toggle]`
for the editing group and `:Typst math [toggle|box|select]` for independent
inline display and equation actions. Status/help must
show which actions were disabled, skipped due to conflicts or unavailable
without a parser. The host command menu and which-key can use these same labels.

Example target configuration for an unsaved note in an empty directory.
`suite` sets `snippets.tab = true` for contextual Tab/Shift-Tab when those
keys are free. The default and lecture profiles keep it false. An explicit
`tab = false` disables the profile's default Tab mappings.

```lua
require("typst").setup({
  profile = "suite",
  snippets = {
    ime = false,
    files = { "~/.config/nvim/typst-snippets" },
    variable_files = { "~/.config/nvim/typst-variables.json" },
    definitions = {
      { trigger = "tw", replacement = "frac(${0:a}, ${1:b})$2", options = "m" },
      { triggerKey = "<M-r>", replacement = "sqrt(${VISUAL})", options = "mv",
        description = "Square root of selection" },
    },
  },
  math = { reveal = "line" },
})
```

The visual rule uses a dedicated key and a descriptive label.
With the suite profile, try `dm`, then `@t`, a manual `par` and a forward
placeholder jump. In ordinary prose `@t` should stay as entered. A standalone
JSON rule file contains a list such as
`[{"trigger":"sq","replacement":"sqrt($0)$1","options":"mA"}]`. A variables
file can be `{"BASIS":"e_1\\|e_2"}` using the documented native pattern dialect.
Provide examples of programmatic nodes and predicate callbacks in the Vim help
when those interfaces are available.

## Delivery and release checks

1. **Rules, scopes and lifecycle.** Implement and unit-test R1–R9 and the
   shared interfaces. Cover both engines, unknown parser contexts and stale
   callbacks. Implement explicit files, validated configuration, commands and
   key ownership under P1–P5 and R10–R11. Keep each change buildable with its
   own tests and the prior entry points.
2. **Pack and editing actions.** Build a fixture inventory keyed by S1–S12.
   Test each active upstream trigger, including contextual variants and
   deliberate native no-ops, plus a negative context for every family. Verify
   E1–E6 with actual input, text, cursor and undo assertions. Compile selected
   native outputs using Typst CLI or Tinymist when available. Run with only
   native editor features and with an existing completion and snippet setup.
3. **Display.** Cover V1–V4 with embedded UI tests checking actual frames,
   normal/insert focus, narrow splits, terminal-width glyphs and raw source.
   Keep the asynchronous renderer and changed-tree invalidation. Do not
   rescan the document or block on a parse per key. A stale parse cannot
   conceal changed or newly commented-out text. Check input loss and
   responsiveness against the existing large-buffer lecture test, with the
   suite enabled and separately with every optional display feature disabled.
4. **Integration and help.** Run the repository suite on Neovim 0.11 and
   current stable with and without the parser. Follow the
   [verification guide](../tests/README.md) for tool and UI integrations.
   Use native headless assertions for input and file reload, and real tests
   for Vim modes, optional plugins and clipboard/preview behavior where
   applicable. Include new unsaved notes and a large multi-file document with
   competing projects and user settings. Verify `:Typst` completion, help
   tags and public examples, then record each acceptance ID, fixture, tool
   version and any remaining external check. Publication remains an owner
   decision.
