rockspec_format = "3.0"
package = "baste.nvim"
version = "scm-1"

source = {
  url = "git+https://github.com/SireBeef/baste.nvim.git",
}

description = {
  summary = "Claude proposes changes as a live three-way diff in a side pane. You type every one yourself.",
  detailed = [[
baste.nvim shows the changes Claude proposes next to the code you are editing
and keeps the diff live as you type. Claude never edits your files.
]],
  homepage = "https://github.com/SireBeef/baste.nvim",
  license = "MIT",
  labels = { "neovim", "plugin", "claude", "ai" },
}

dependencies = {}

build = {
  type = "builtin",
  copy_directories = { "doc", "plugin" },
}
