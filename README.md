# baste.nvim

Claude proposes the change. You type it.

## Why "baste"

Before a tailor sews a seam, they baste it: long, loose stitches that hold the pieces where they belong. The basting shows exactly where the seam goes. Then the tailor sews the real seam along that line and pulls the basting out. Nothing of it stays in the finished garment, and it never cut into the cloth.

When an AI writes your code, it cuts into you. What it takes is the skill and understanding you would have built by writing the code yourself. Each accepted patch takes a little more, and you don't notice until you reach for that skill and find less of it than you remember.

baste lets Claude do the basting. It reads your project, plans the change, and lays it out beside your code as a live diff. You sew the seam: every character goes in through your hands, and the proposal comes out once you have typed it. The finished code is all your stitches, and you keep the skill that made them.

baste is for engineers who want the help and want to stay good at the work.

## How it feels

You ask for a change and carry on in your own buffer. A pane beside your code shows where the file should end up, as a live diff against what you have typed so far. The pane never takes focus and follows your cursor, so the next line you need sits beside the line you are on. New lines show green, changed lines blue with the changed words marked, and removals as struck-through virtual lines. As you type, hunks you have matched dim and drop away when you save. If you take a different route, the hunk turns amber. After a short pause Claude rewrites only that hunk's target so it builds on what you wrote.

```
 your buffer                       |  baste  parser.lua  │  2 pending · 0 diverged · 1 done
                                   |  also: render.lua 3 · config.lua 1
 local function parse(line)        |  ▲ 1 change above (line 4)
   local key, val = line:match(    |  local function parse(line)
     "^(%w+)=(.*)$")               |    local key, val = line:match("^(%w+)%s*=%s*(.*)$")
   return key, val|                |    return key, vim.trim(val)
 end                               |  ▼ 2 changes below (line 31)
```

Changes can span several files. The winbar lists what still waits in the others, and `]f` takes you there.

## Requirements

- Neovim 0.11 or newer. baste uses `vim.text.diff` when it exists and falls back to `vim.diff`.
- The [Claude Code](https://docs.claude.com/en/docs/claude-code) CLI (`claude`) on your `PATH`, signed in.
- Git is optional. baste uses the git root as the project root and falls back to the current directory.

`:Baste demo` runs an offline walk-through that needs neither the network nor Claude.

## Install

With Neovim 0.12 `vim.pack`:

```lua
vim.pack.add({ "https://github.com/SireBeef/baste.nvim" })
require("baste").setup()
```

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "SireBeef/baste.nvim",
  opts = {},
}
```

With [rocks.nvim](https://github.com/nvim-neorocks/rocks.nvim):

```vim
:Rocks install baste.nvim
```

## Quick start

1. Run `:Baste demo`. It shows the pane on sample files and needs no network.
2. Open a file in a project and press `<leader>ba`. Type your goal and press Enter.
3. Type the change shown in the pane. Press `]c` to jump to the next hunk that is not done.
4. Run `:checkhealth baste` if something does not start.

## Keys and commands

| Key | Command | Does |
| --- | --- | --- |
| `<leader>ba` | `:Baste ask [goal]` | Ask for a change. |
| `<leader>bc` | `:Baste check` | Improve the function under the cursor or the selection. Also works as `:'<,'>Baste check`. |
| `<leader>bn` | `:Baste next` | Next step toward the current goal. |
| `<leader>bf` | `:Baste files` | Pick a file from the change set. |
| `<leader>bs` | `:Baste sync` | Redraw the pane now. |
| `<leader>bq` | `:Baste close` | Close the change set and the pane. |
| | `:Baste reset` | Start a fresh Claude conversation for this project. |
| | `:Baste demo` | Run the offline walk-through. |
| `]c` `[c` | | Next and previous hunk that is not done. |
| `]f` `[f` | | Next and previous file with pending changes. |

The motions are buffer-local while a change set touches the file. Otherwise your own `]c` and `[c` run.

Signs in your buffer: `▸` pending, `≠` diverged, `✓` done until you save.

Every action also has a `<Plug>` map that exists without `setup`: `<Plug>(baste-ask)`, `<Plug>(baste-check)`, `<Plug>(baste-next)`, `<Plug>(baste-files)`, `<Plug>(baste-sync)`, `<Plug>(baste-close)`, `<Plug>(baste-reset)`, `<Plug>(baste-demo)`, `<Plug>(baste-next-hunk)`, `<Plug>(baste-prev-hunk)`, `<Plug>(baste-next-file)` and `<Plug>(baste-prev-file)`.

## Options

`setup()` with no options maps the keys above. `keys = false` maps nothing, and you can set any single key to `false`. A wrong option type raises an error that names the option path, and an unknown option warns. Without `setup`, `:Baste` works on the defaults and maps no keys.

All options with their defaults. Pass only what you want to change.

<!-- generated:begin -->
```lua
require("baste").setup({
  backend = {
    -- Command that starts Claude Code. The prompt and flags are appended to
    -- it.
    cmd = { "claude" },
    -- Read-only tools Claude may use while exploring the project.
    tools = { "Read", "Grep", "Glob" },
    -- Let Claude read the project with `tools` before it proposes edits.
    explore = true,
    -- Most lines of each file sent in a prompt, centred on the cursor.
    context_lines = 400,
    -- Replace the Claude call. Receives cmd, prompt, opts, on_done and kind,
    -- and returns a job with a kill method.
    request = nil,
  },
  prompts = {
    -- Opening paragraph shared by every prompt.
    intro = nil,
    -- Paragraph that tells Claude to read the project first. Dropped when
    -- backend.explore is false.
    explore = nil,
    -- The edit-block format Claude must reply in.
    format = nil,
    -- Whole prompt for an ask.
    ask = nil,
    -- Whole prompt for the next step toward the goal.
    next = nil,
    -- Whole prompt for improving a selection or function.
    check = nil,
    -- Whole prompt for rewriting one diverged hunk.
    rewrite = nil,
  },
  pane = {
    -- Where the pane opens next to the current window. One of right, left,
    -- bottom.
    position = "right",
    -- Fraction of the screen width (height for bottom) when 1 or less,
    -- otherwise columns (rows).
    size = 0.45,
    -- Scroll the pane to the row that matches your cursor line.
    follow_cursor = true,
    -- Show how many changes wait above and below the pane view.
    indicators = true,
  },
  rewrite = {
    -- Ask Claude to rewrite a hunk's target after you diverge from it and
    -- pause.
    enabled = true,
    -- Pause in milliseconds before a diverged hunk is rewritten.
    delay_ms = 1500,
  },
  -- Debounce in milliseconds between typing and the pane redraw.
  render_ms = 100,
  -- When a hunk you matched disappears: on save, or at once. One of
  -- until_save, immediately.
  done = "until_save",
  signs = {
    -- Sign for a hunk you have not touched. Set signs = false for none.
    pending = "▸",
    -- Sign for a hunk where you went your own way.
    diverged = "≠",
    -- Sign for a hunk that matches the target.
    done = "✓",
  },
  -- Highlight attributes by group name. They are merged over the
  -- theme-derived defaults and survive :colorscheme.
  highlights = {},
  keys = {
    -- Ask for a change.
    ask = "<leader>ba",
    -- Improve the function under the cursor or the selection (normal and
    -- visual).
    check = "<leader>bc",
    -- Next step toward the current goal.
    next = "<leader>bn",
    -- Pick a file from the change set.
    files = "<leader>bf",
    -- Redraw the pane now.
    sync = "<leader>bs",
    -- Close the change set and the pane.
    close = "<leader>bq",
    -- Next hunk that is not done. Buffer-local, chained to your own mapping.
    next_hunk = "]c",
    -- Previous hunk that is not done.
    prev_hunk = "[c",
    -- Next file with pending changes. Buffer-local, chained to your own
    -- mapping.
    next_file = "]f",
    -- Previous file with pending changes.
    prev_file = "[f",
  },
})
```
<!-- generated:end -->

Regenerate with `nvim --headless -u NONE -l scripts/gen_doc.lua`. A test fails when this block or `doc/baste.txt` is stale.

## Highlight groups

Defaults derive from your colorscheme and use `default = true`, so your own `:highlight` commands win and survive `:colorscheme`. Override any of them through the `highlights` option.

`BasteAdded`, `BasteChanged`, `BasteChangedWord`, `BasteDiverged`, `BasteDivergedWord`, `BasteDone`, `BasteIndicator`, `BasteRemoved`, `BasteSignPending`, `BasteSignDiverged`, `BasteSignDone`.

## Help and health

- `:help baste` has the full reference.
- `:checkhealth baste` checks your Neovim version, the `claude` command and your options, and prints the baste version.

## Permissions and privacy

baste runs `claude` in your project root, with the read-only tools `Read`, `Grep` and `Glob`. Claude can read files in that root so it can propose changes that fit your code. With `backend.explore = false` it reads only the files baste sends in the prompt. It never edits files and never runs commands. The only way text enters your files is your own typing.

baste uses your existing Claude Code login. It stores no credentials and talks to nothing except the `claude` CLI. Set `backend.request` to use a different backend.

## Development

```sh
bash scripts/check.sh
```

This runs the tests (`nvim --headless -u NONE -l tests/run.lua`) and a zero-warning `lua-language-server` check. Both need Neovim 0.11 or newer, and the second needs `lua-language-server` on your `PATH`. `ARCHITECTURE.md` describes the modules and the decisions behind them. `CHANGELOG.md` lists releases.

## License

MIT. See `LICENSE`.
