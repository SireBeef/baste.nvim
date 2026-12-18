if vim.g.loaded_baste then
  return
end
vim.g.loaded_baste = true

local registry = require("baste.registry")

vim.api.nvim_create_user_command("Baste", function(args)
  require("baste").command(args)
end, {
  nargs = "*",
  range = true,
  complete = function(lead)
    return vim.tbl_filter(function(name)
      return vim.startswith(name, lead)
    end, registry.commands())
  end,
})

for _, spec in ipairs(registry.list) do
  vim.keymap.set(spec.modes, registry.plug(spec.name), function()
    require("baste")[spec.name]()
  end, { desc = "baste: " .. spec.name:gsub("_", "-") })
end
