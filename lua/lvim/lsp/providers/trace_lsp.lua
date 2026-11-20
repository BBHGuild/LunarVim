local configs = require "lspconfig.configs"
local util = require "lspconfig.util"

local cmd = { "trace-lsp", "--stdio" }
local cargo_bin = vim.fn.expand "~/.cargo/bin/trace-lsp"
if vim.fn.executable "trace-lsp" ~= 1 and vim.fn.executable(cargo_bin) == 1 then
  cmd[1] = cargo_bin
end

local function get_root_dir(fname)
  return util.root_pattern(".git", "foundry.toml")(fname) or vim.fs.dirname(fname) or vim.fn.getcwd()
end

if not configs.trace_lsp then
  configs.trace_lsp = {
    default_config = {
      cmd = cmd,
      filetypes = { "evm_trace", "trace" },
      root_dir = get_root_dir,
      settings = {},
    },
  }
end

return {
  cmd = cmd,
  filetypes = { "evm_trace", "trace" },
  root_dir = get_root_dir,
}
