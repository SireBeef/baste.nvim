# Architecture

`baste` shows Claude's proposed changes as a live three-way diff in a side pane while you type them yourself. Claude bastes the change in place as a proposal, and every edit goes in through your keyboard. You configure the plugin through `setup(opts)`. The version is `require("baste").version`, and a test checks it against `CHANGELOG.md`.

## Layout

- `plugin/baste.lua`: registers `:Baste` and the `<Plug>(baste-...)` maps from the registry. It never calls `setup`.
- `lua/baste/`: the plugin. `scripts/`: `gen_doc.lua` (docs and types) and `check.sh` (tests plus a zero-warning language-server run). `tests/`: run with `nvim --headless -u NONE -l tests/run.lua`. `doc/baste.txt`: `:help baste`. `.github/workflows/`: CI (`scripts/check.sh` on Neovim stable and nightly) and the luarocks release on `v*` tags.

## Modules

- `init.lua`: `version`, `setup(opts)` and the public API, one wrapper per registry entry. Calling an action before `setup` runs `setup({ keys = false })` first.
- `registry.lua`: the one action table: name, modes, parameters and a one-line description. It drives `:Baste`, the `<Plug>` maps, the API, the keys that map them and the generated `baste.API` type.
- `config.lua`: the option schema as ordered groups, validation, `setup` and `get()`. The table `get()` returns is built once by `setup` and never changed.
- `types.lua`: LuaCATS types for the options and for `baste.API`, generated from the schema and the registry by `scripts/gen_doc.lua`.
- `actions.lua`: what a key press, command or API call does. Plain functions that read `config.get()`.
- `events.lua`: reactions to typing, saving and cursor moves in a watched buffer.
- `autocmds.lua`: the augroup. The global `BufEnter`/`WinEnter` handler, and per-buffer watch and unwatch, which also attach and remove the motion maps.
- `keymaps.lua`: the global maps from `keys`, and the buffer-local motions (`]c [c ]f [f`) that chain to your own mapping.
- `session.lua`: sends requests, applies replies, and runs the rewrite loop. Every live request is a job in the change set, and cancelling a job kills it.
- `state.lua`: change sets, one constructor, and the derived status text. A change set has no demo-only fields.
- `core.lua`: pure three-way merge, hunk states, edit application and navigation. `render` only reads; `mark_saved` and `prune_saved` update which done hunks were saved.
- `edits.lua`: parses Claude's reply (`FILE:`, `COMMENT:`, find and replace blocks) with a small state machine.
- `prompts.lua`: prompt templates, overridable by string or function.
- `backend/claude.lua`: the `claude` CLI call, with a per-project session id and a queue that runs one request at a time.
- `buffers.lua`: paths, project root and buffer reads.
- `range.lua`: the selection or enclosing function for `check`.
- `ui/pane.lua`: the pane's windows and buffers, painting, follow and indicators.
- `ui/view.lua`: refresh (render and paint), winbar text, and pane open and close for the current window.
- `ui/signs.lua`, `ui/highlights.lua`: sign column markers and theme-derived highlight groups.
- `demo.lua`: the offline demo, its data and its backend. It installs that backend as `backend.request`, answers only for its own root and passes every other request to the backend that was configured.
- `health.lua`: `:checkhealth baste`, which also prints the version.

## Decisions

- Loading has no side effects. Autocmds, maps and highlights are created by `setup`, and the global autocmd returns at once when no change set exists. All other handlers are buffer-local and exist only for buffers in a change set.
- Config is read-only by convention. A proxy would break `pairs` and `vim.deepcopy` in LuaJIT. Wrong types error with the option path, and unknown options warn.
- `setup()` with no options maps the `<leader>b...` keys and the buffer-local motions. `keys = false` maps nothing and any single key can be `false`. `<Plug>` maps always exist. `:Baste` works without `setup` on defaults and maps no keys.
- A buffer is watched once, when its file joins the change set or its buffer is entered, and unwatched when the set closes. `refresh` only paints.
- One cancellation mechanism: a request is a job in `cs.jobs`, and a reply runs only while its job is still there. `reset` and `close` kill every job, so a dead request never holds the project queue.
- `backend.request` replaces the Claude call. Tests and the demo use it as the seam, and it lets people plug another backend.
- `done = "immediately"` marks matched hunks saved on every change, so they disappear without a save.
- The winbar shows the comment that came with the latest suggestion, cut to 60 characters.
- Highlights use `default = true`, so your own colors win and survive `:colorscheme`.
- Option docs, the README defaults and the LuaCATS types (options and `baste.API`) are generated from the schema and the registry. A test fails when any is stale: run `nvim --headless -u NONE -l scripts/gen_doc.lua`.

- `.luarc.json` declares `vim` a global and adds `$VIMRUNTIME/lua` as a library, so the language server works with or without `VIMRUNTIME` set. `scripts/check.sh` sets it.

## Rejected

- A central store with a reducer and subscribed UI. It adds a layer that is unusual in Lua plugins, and the pure core already makes state changes testable.
