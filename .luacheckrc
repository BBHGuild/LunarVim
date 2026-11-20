---@diagnostic disable
-- vim: ft=lua tw=80

stds.nvim = {
  globals = {
    "lvim",
    "reload",
    "vim",
  },
  read_globals = {
    "jit",
    "join_paths",
    "get_runtime_dir",
    "get_config_dir",
    "get_cache_dir",
    "get_lvim_base_dir",
    "require_clean",
    "require_safe",
  },
}
std = "lua51+nvim"

files["tests/**/*_spec.lua"].std = "lua51+nvim+busted"

-- Don't report unused self arguments of methods.
self = false

-- Rerun tests only if their modification time changed.
cache = true

ignore = {
  "631", -- max_line_length
  "212/_.*", -- unused argument, for vars with "_" prefix
}
