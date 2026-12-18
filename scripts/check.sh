#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

nvim --headless -u NONE -l tests/run.lua

VIMRUNTIME=$(nvim --clean --headless -c 'echo $VIMRUNTIME' -c q 2>&1)
export VIMRUNTIME
out=$(lua-language-server --check . --checklevel=Warning 2>&1)
if ! grep -q "no problems found" <<<"$out"; then
  printf '%s\n' "$out"
  exit 1
fi
echo "lua-language-server: no problems found"
