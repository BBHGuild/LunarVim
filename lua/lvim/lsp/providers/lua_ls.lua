local library = {
  vim.fn.expand "$VIMRUNTIME",
  get_lvim_base_dir(),
  "${3rd}/busted/library",
  "${3rd}/luassert/library",
  "${3rd}/luv/library",
}

local neodev_ok, neodev_config = pcall(require, "neodev.config")
if neodev_ok and neodev_config.types then
  table.insert(library, 3, neodev_config.types())
end

local default_workspace = {
  library = library,
  maxPreload = 5000,
  preloadFileSize = 10000,
}

local function add_packages_to_workspace(packages, config)
  local lua_settings = config.settings and config.settings.Lua
  local workspace = lua_settings and lua_settings.workspace
  if not workspace or not workspace.library then
    return
  end
  local runtimedirs = vim.api.nvim__get_runtime({ "lua" }, true, { is_lua = true })
  for _, v in pairs(runtimedirs) do
    for _, pack in ipairs(packages) do
      if v:match(pack) and not vim.tbl_contains(workspace.library, v) then
        table.insert(workspace.library, v)
      end
    end
  end
end

local opts = {
  on_new_config = function(new_config, _)
    local plugins = { "plenary.nvim", "telescope.nvim", "nvim-treesitter", "LuaSnip" }
    add_packages_to_workspace(plugins, new_config)
  end,
  settings = {
    Lua = {
      telemetry = { enable = false },
      runtime = {
        version = "LuaJIT",
        special = {
          reload = "require",
        },
      },
      diagnostics = {
        globals = { "vim", "lvim", "reload" },
      },
      workspace = default_workspace,
    },
  },
}

return opts
