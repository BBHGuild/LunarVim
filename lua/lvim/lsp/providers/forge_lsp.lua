local configs = require "lspconfig.configs"
local util = require "lspconfig.util"

local cmd = { "forge", "lsp", "--stdio" }
if vim.fn.executable "forge" ~= 1 then
  for _, candidate in ipairs { "~/.foundry/bin/forge", "~/.cargo/bin/forge" } do
    local expanded = vim.fn.expand(candidate)
    if vim.fn.executable(expanded) == 1 then
      cmd[1] = expanded
      break
    end
  end
end

local function get_root_dir(fname)
  return util.root_pattern("foundry.toml", "hardhat.config.js", "hardhat.config.ts", "remappings.txt", ".git")(fname)
    or vim.fs.dirname(fname)
    or vim.fn.getcwd()
end

if not configs.forge_lsp then
  configs.forge_lsp = {
    default_config = {
      cmd = cmd,
      filetypes = { "solidity" },
      root_dir = get_root_dir,
      settings = {},
    },
  }
end

return {
  cmd = cmd,
  filetypes = { "solidity" },
  root_dir = get_root_dir,
}
