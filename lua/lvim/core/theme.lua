local Log = require "lvim.core.log"

local M = {}

M.config = function()
  lvim.builtin.theme = {
    name = "lunar",
    lunar = {
      options = { -- currently unused
      },
    },
    tokyonight = {
      options = {
        on_highlights = function(hl, c)
          hl.IndentBlanklineContextChar = {
            fg = c.dark5,
          }
          hl["@constructor"] = {
            fg = c.blue1,
          }
          hl["@tag.delimiter"] = {
            fg = c.dark5,
          }
        end,
        style = "night", -- The theme comes in three styles, `storm`, a darker variant `night` and `day`
        transparent = lvim.transparent_window, -- Enable this to disable setting the background color
        terminal_colors = true, -- Configure the colors used when opening a `:terminal` in Neovim
        styles = {
          -- Style to be applied to different syntax groups
          -- Value is any valid attr-list value for `:help nvim_set_hl`
          comments = { italic = true },
          keywords = { italic = true },
          functions = {},
          variables = {},
          -- Background styles. Can be "dark", "transparent" or "normal"
          sidebars = "dark", -- style for sidebars, see below
          floats = "dark", -- style for floating windows
        },
        -- Set a darker background on sidebar-like windows. For example: `["qf", "vista_kind", "terminal", "packer"]`
        sidebars = {
          "qf",
          "vista_kind",
          "terminal",
          "packer",
          "spectre_panel",
          "NeogitStatus",
          "help",
        },
        day_brightness = 0.3, -- Brightness of Day style (0..1, dull to vibrant)
        hide_inactive_statusline = false, -- Hide inactive statuslines and draw a thin border instead
        dim_inactive = false, -- dims inactive windows
        lualine_bold = false, -- When `true`, section headers in the lualine theme will be bold
        use_background = true, -- light/dark/auto; auto follows vim.o.background
      },
    },
  }
end

local function find_theme_entry(colorscheme)
  local selected = lvim.builtin.theme.name
  if selected and vim.startswith(colorscheme, selected) and type(lvim.builtin.theme[selected]) == "table" then
    return selected, lvim.builtin.theme[selected]
  end
  for name, cfg in pairs(lvim.builtin.theme) do
    if type(cfg) == "table" and vim.startswith(colorscheme, name) then
      return name, cfg
    end
  end
  return nil, nil
end

M.setup = function()
  -- avoid running in headless mode since it's harder to detect failures
  if #vim.api.nvim_list_uis() == 0 then
    Log:debug "headless mode detected, skipping running setup for theme"
    return
  end

  local selected_theme, theme_cfg = find_theme_entry(lvim.colorscheme)
  if selected_theme and theme_cfg then
    local status_ok, plugin = pcall(require, selected_theme)
    if status_ok and type(plugin.setup) == "function" then
      pcall(plugin.setup, theme_cfg.options)
    end
  end

  local colors = vim.api.nvim_get_runtime_file(("colors/%s.*"):format(lvim.colorscheme), false)
  if #colors == 0 then
    Log:debug(string.format("Could not find '%s' colorscheme", lvim.colorscheme))
    return
  end

  vim.cmd.colorscheme(lvim.colorscheme)

  if package.loaded.lualine then
    require("lvim.core.lualine").setup()
  end
  if package.loaded.lir then
    require("lvim.core.lir").icon_setup()
  end
end

return M
