local M = {}
local components = require "lvim.core.lualine.components"

local styles = {
  lvim = nil,
  default = nil,
  none = nil,
}

styles.none = {
  style = "none",
  options = {
    theme = "auto",
    globalstatus = true,
    icons_enabled = lvim.use_icons,
    component_separators = { left = "", right = "" },
    section_separators = { left = "", right = "" },
    disabled_filetypes = {},
  },
  sections = {
    lualine_a = {},
    lualine_b = {},
    lualine_c = {},
    lualine_x = {},
    lualine_y = {},
    lualine_z = {},
  },
  inactive_sections = {
    lualine_a = {},
    lualine_b = {},
    lualine_c = {},
    lualine_x = {},
    lualine_y = {},
    lualine_z = {},
  },
  tabline = {},
  extensions = {},
}

styles.default = {
  style = "default",
  options = {
    theme = "auto",
    globalstatus = true,
    icons_enabled = lvim.use_icons,
    component_separators = {
      left = lvim.icons.ui.DividerRight,
      right = lvim.icons.ui.DividerLeft,
    },
    section_separators = {
      left = lvim.icons.ui.BoldDividerRight,
      right = lvim.icons.ui.BoldDividerLeft,
    },
    disabled_filetypes = {},
  },
  sections = {
    lualine_a = { "mode" },
    lualine_b = { "branch" },
    lualine_c = { "filename" },
    lualine_x = { "encoding", "fileformat", "filetype" },
    lualine_y = { "progress" },
    lualine_z = { "location" },
  },
  inactive_sections = {
    lualine_a = {},
    lualine_b = {},
    lualine_c = { "filename" },
    lualine_x = { "location" },
    lualine_y = {},
    lualine_z = {},
  },
  tabline = {},
  extensions = {},
}

local lvim_sections = {
  lualine_a = {
    components.mode,
  },
  lualine_b = {
    components.branch,
  },
  lualine_c = {
    components.diff,
    components.python_env,
  },
  lualine_x = {
    components.diagnostics,
    components.lsp,
    components.spaces,
    components.filetype,
  },
  lualine_y = {
    components.location,
  },
  lualine_z = {
    components.progress,
  },
}

styles.lvim = {
  style = "lvim",
  options = {
    theme = "auto",
    globalstatus = true,
    icons_enabled = lvim.use_icons,
    component_separators = { left = "", right = "" },
    section_separators = { left = "", right = "" },
    disabled_filetypes = { statusline = { "alpha" } },
  },
  sections = lvim_sections,
  inactive_sections = lvim_sections,
  tabline = {},
  extensions = {},
}

function M.get_style(style)
  local style_keys = vim.tbl_keys(styles)
  if not vim.tbl_contains(style_keys, style) then
    local Log = require "lvim.core.log"
    Log:error(
      string.format('Invalid lualine style "%s", options are: "%s"', tostring(style), table.concat(style_keys, '", "'))
    )
    Log:debug '"lvim" style is applied.'
    style = "lvim"
  end

  return vim.deepcopy(styles[style])
end

function M.resolve_theme(color_name)
  local color_template = color_name or vim.g.colors_name or lvim.colorscheme
  if not color_template or color_template == "" then
    return "auto"
  end

  local ok_loader, loader = pcall(require, "lualine.utils.loader")
  if ok_loader then
    local theme_supported, template = pcall(loader.load_theme, color_template)
    if theme_supported and type(template) == "table" then
      return color_template
    end
    return "auto"
  end

  if #vim.api.nvim_get_runtime_file("lua/lualine/themes/" .. color_template .. ".lua", false) > 0 then
    return color_template
  end
  return "auto"
end

function M.update()
  local user_theme = lvim.builtin.lualine.options and lvim.builtin.lualine.options.theme
  local auto_managed = user_theme == nil or user_theme == M._last_auto_theme

  local style = M.get_style(lvim.builtin.lualine.style)
  lvim.builtin.lualine = vim.tbl_deep_extend("keep", lvim.builtin.lualine, style)

  if auto_managed then
    local resolved = M.resolve_theme()
    lvim.builtin.lualine.options.theme = resolved
    M._last_auto_theme = resolved
  else
    M._last_auto_theme = nil
  end
end

function M.sync_theme()
  if not M._last_auto_theme or lvim.builtin.lualine.options.theme ~= M._last_auto_theme then
    return nil
  end
  local resolved = M.resolve_theme()
  if resolved == M._last_auto_theme then
    return nil
  end
  lvim.builtin.lualine.options.theme = resolved
  M._last_auto_theme = resolved
  return resolved
end

return M
