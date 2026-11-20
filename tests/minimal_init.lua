local uv = vim.uv or vim.loop
local path_sep = uv.os_uname().version:match "Windows" and "\\" or "/"
local base_dir = vim.env.LUNARVIM_BASE_DIR
if not base_dir or base_dir == "" then
  local script_path = debug.getinfo(1, "S").source:sub(2)
  base_dir = vim.fn.fnamemodify(script_path, ":p:h:h")
  vim.env.LUNARVIM_BASE_DIR = base_dir
end
local tests_dir = base_dir .. path_sep .. "tests"

vim.opt.rtp:append(tests_dir)
vim.opt.rtp:append(base_dir)

require("lvim.bootstrap"):init(base_dir)

-- NOTE: careful about name collisions
-- see https://github.com/nvim-lualine/lualine.nvim/pull/621
require "tests.lvim.helpers"
