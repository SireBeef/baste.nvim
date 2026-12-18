# Changelog

All notable changes to this project are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project follows [Semantic Versioning](https://semver.org/).

The version lives in `require("baste").version`. A test checks that the newest entry below matches it.

## [0.0.1] - 2026-12-17

### Added

- A side pane that shows Claude's proposed changes as a live three-way diff against the buffer you are typing in.
- `:Baste ask`, `check`, `next`, `files`, `sync`, `close`, `reset` and `demo`, with matching `<Plug>(baste-...)` maps and default keys under `<leader>b`.
- Hunk motions `]c`, `[c`, `]f` and `[f` that chain to your own mappings.
- Multi-file change sets, with the winbar listing files that still have pending changes.
- Automatic rewrite of a hunk's target after you diverge from it and pause.
- Read-only exploration of the project by Claude (`Read`, `Grep`, `Glob`).
- An offline demo, `:Baste demo`.
- `:checkhealth baste` and `:help baste`.
- A replaceable backend through `backend.request`.

[0.0.1]: https://github.com/SireBeef/baste.nvim/releases/tag/v0.0.1
