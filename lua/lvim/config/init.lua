local utils = require "lvim.utils"
local Log = require "lvim.core.log"
local uv = vim.uv or vim.loop

local M = {}
local user_config_dir = get_config_dir()
local user_config_file = utils.join_paths(user_config_dir, "config.lua")

local RELOADABLE_CORE_MODULES = {
  "lvim.core.autocmds",
  "lvim.core.commands",
  "lvim.core.navigation",
  "lvim.core.split-winbar",
  "lvim.core.markdown_format",
}

---Get the full path to the user configuration file
---@return string
function M:get_user_config_path()
  return user_config_file
end

local function init_lvim_tables(use_reload)
  local loader = use_reload and reload or require

  lvim = vim.deepcopy(loader "lvim.config.defaults")

  loader("lvim.keymappings").load_defaults()

  local builtins = loader "lvim.core.builtins"
  builtins.config { user_config_file = user_config_file }

  local lvim_lsp_config = loader "lvim.lsp.config"
  lvim.lsp = vim.deepcopy(lvim_lsp_config)

  lvim.builtin.luasnip = {
    sources = {
      friendly_snippets = true,
    },
  }

  lvim.builtin.bigfile = {
    active = true,
    config = {},
  }
end

--- Initialize lvim default configuration and variables
function M:init()
  init_lvim_tables(false)

  local settings = require "lvim.config.settings"
  settings.load_defaults()

  local autocmds = require "lvim.core.autocmds"
  autocmds.load_defaults()
end

--- Override the configuration with a user provided one
---@param config_path? string The path to the configuration overrides
---@param load_opts? { abort_on_error?: boolean }
---@return boolean, string?
function M:load(config_path, load_opts)
  local autocmds = reload "lvim.core.autocmds"
  config_path = config_path or self:get_user_config_path()
  local load_err = nil
  local ok, err = pcall(dofile, config_path)
  if not ok then
    if utils.is_file(config_path) then
      load_err = err
      vim.schedule(function()
        Log:warn("Invalid configuration: " .. tostring(err))
      end)
      if load_opts and load_opts.abort_on_error then
        return false, tostring(err)
      end
    else
      vim.schedule(function()
        vim.notify_once(
          string.format("User-configuration not found. Creating an example configuration in %s", config_path)
        )
      end)
      local config_name = uv.os_uname().version:match "Windows" and "config_win" or "config"
      local example_config = join_paths(get_lvim_base_dir(), "utils", "installer", config_name .. ".example.lua")
      vim.fn.mkdir(vim.fs.dirname(config_path), "p")
      uv.fs_copyfile(example_config, config_path)
    end
  end

  Log:set_level(lvim.log.level)

  autocmds.define_autocmds(lvim.autocommands)

  vim.g.mapleader = (lvim.leader == "space" and " ") or lvim.leader

  reload("lvim.keymappings").load(lvim.keys)

  if lvim.transparent_window then
    autocmds.enable_transparent_mode()
  else
    autocmds.disable_transparent_mode()
  end

  if lvim.reload_config_on_save then
    autocmds.enable_reload_config_on_save()
  else
    autocmds.disable_reload_config_on_save()
  end

  autocmds.configure_save_on_focus_change()
  require("lvim.core.markdown_format").configure()
  require("lvim.core.session").configure()

  return load_err == nil, load_err
end

local function emit_reload_feedback(msg, hl, is_error)
  local has_ui = #vim.api.nvim_list_uis() > 0
  if has_ui then
    pcall(vim.cmd, "redraw")
  end

  -- Record once in :messages
  vim.api.nvim_echo({ { msg, hl } }, true, {})

  if has_ui then
    if is_error then
      vim.notify(msg, vim.log.levels.ERROR, { title = "LunarVim" })
    end
    -- Re-echo (without duplicating :messages) after which-key popup close and
    -- ColorScheme redraws finish flushing the command line.
    vim.defer_fn(function()
      if vim.api.nvim_get_mode().mode == "n" then
        vim.api.nvim_echo({ { msg, hl } }, false, {})
      end
    end, 80)
  end
end

--- Reload LunarVim core modules, user config, keymaps, commands, which-key, plugins, and theme.
function M:reload()
  vim.schedule(function()
    local started_ns = uv and uv.hrtime and uv.hrtime() or 0

    local prev_lvim = vim.deepcopy(lvim)
    local prev_wk = prev_lvim and prev_lvim.builtin and prev_lvim.builtin.which_key or nil
    local prev_session_state = nil
    if package.loaded["lvim.core.session"] and package.loaded["lvim.core.session"]._get_state then
      prev_session_state = package.loaded["lvim.core.session"]._get_state()
    end
    local prev_mru_state = nil
    if package.loaded["lvim.core.navigation"] then
      if package.loaded["lvim.core.navigation"]._cancel_buffer_switcher then
        package.loaded["lvim.core.navigation"]._cancel_buffer_switcher()
      end
      if package.loaded["lvim.core.navigation"]._get_mru_state then
        prev_mru_state = package.loaded["lvim.core.navigation"]._get_mru_state()
      end
    end

    reload("lvim.utils.hooks").run_pre_reload()

    init_lvim_tables(true)

    for _, mod in ipairs(RELOADABLE_CORE_MODULES) do
      reload(mod)
    end

    local navigation = require "lvim.core.navigation"
    if prev_mru_state and navigation._restore_mru_state then
      navigation._restore_mru_state(prev_mru_state)
    end
    navigation.setup_mru()

    local session = reload "lvim.core.session"
    if prev_session_state and session._restore_state then
      session._restore_state(prev_session_state)
    end

    local load_ok, load_err = M:load(nil, { abort_on_error = true })
    if not load_ok then
      lvim = prev_lvim
      emit_reload_feedback("✗ LunarVim: Reload failed — " .. tostring(load_err), "ErrorMsg", true)
      return
    end

    local autocmds = require "lvim.core.autocmds"
    autocmds.configure_format_on_save()

    local commands = require "lvim.core.commands"
    commands.load(commands.defaults)

    require("lvim.core.split-winbar").setup()
    require("lvim.core.markdown_format").register_prettier()

    if package.loaded["which-key"] and lvim.builtin.which_key and lvim.builtin.which_key.active then
      local wk_mod = require "lvim.core.which-key"
      if prev_wk then
        wk_mod.clear_mappings(prev_wk.mappings, prev_wk.opts)
        wk_mod.clear_mappings(prev_wk.vmappings, prev_wk.vopts)
      end
      wk_mod.setup()
    end

    local plugins = reload "lvim.plugins"
    local plugin_loader = reload "lvim.plugin-loader"
    if package.loaded["lazy"] then
      local ok_pl, pl_err = pcall(plugin_loader.reload, { plugins, lvim.plugins })
      if not ok_pl then
        Log:warn("Plugin reload warning: " .. tostring(pl_err))
      end
    end

    reload("lvim.core.theme").setup()
    reload("lvim.utils.hooks").run_post_reload()

    local elapsed_ms = 0
    if started_ns > 0 and uv and uv.hrtime then
      elapsed_ms = math.max(1, math.floor(((uv.hrtime() - started_ns) / 1e6) + 0.5))
    end
    local msg = elapsed_ms > 0
        and string.format("✓ LunarVim: Configuration reloaded (%dms)", elapsed_ms)
      or "✓ LunarVim: Configuration reloaded successfully!"
    emit_reload_feedback(msg, "DiagnosticOk", false)
  end)
end

return M
