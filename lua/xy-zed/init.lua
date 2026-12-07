local M = {}
local theme = require "xy-zed.theme"
local palette = require "xy-zed.palette"

M.config = {
  variant = nil,
}

---Set ANSI terminal colors based on current palette variant
---@param c table
local function set_terminal_colors(c)
  local term = c.terminal
  if not term then
    return
  end
  vim.g.terminal_color_0 = term.black
  vim.g.terminal_color_1 = term.red
  vim.g.terminal_color_2 = term.green
  vim.g.terminal_color_3 = term.yellow
  vim.g.terminal_color_4 = term.blue
  vim.g.terminal_color_5 = term.magenta
  vim.g.terminal_color_6 = term.cyan
  vim.g.terminal_color_7 = term.white
  vim.g.terminal_color_8 = term.bright_black
  vim.g.terminal_color_9 = term.bright_red
  vim.g.terminal_color_10 = term.bright_green
  vim.g.terminal_color_11 = term.bright_yellow
  vim.g.terminal_color_12 = term.bright_blue
  vim.g.terminal_color_13 = term.bright_magenta
  vim.g.terminal_color_14 = term.bright_cyan
  vim.g.terminal_color_15 = term.bright_white
end

---Build a lualine theme table for the given variant (or active vim.o.background)
---@param variant? "dark"|"light"
---@return table
function M.lualine(variant)
  local c = palette.get(variant)
  local bg_b = c.bg_statusline_alt or c.bg_surface

  local function mode(bg)
    return {
      a = { fg = c.bg, bg = bg, gui = "bold" },
      b = { fg = c.fg, bg = bg_b },
      c = { fg = c.fg_sidebar, bg = c.bg_statusline },
    }
  end

  return {
    normal = mode(c.accent),
    insert = mode(c.green),
    visual = mode(c.keyword),
    command = mode(c.yellow),
    replace = mode(c.red),
    terminal = mode(c.cyan),
    inactive = {
      a = { fg = c.fg_gutter, bg = c.bg_statusline },
      b = { fg = c.fg_gutter, bg = c.bg_statusline },
      c = { fg = c.fg_inactive, bg = c.bg_statusline },
    },
  }
end

---Load the xy-zed colorscheme
---@param variant? "dark"|"light"
function M.load(variant)
  if vim.g.colors_name then
    vim.cmd "hi clear"
  end

  local resolved = variant or M.config.variant
  local colors_name
  if resolved == "light" then
    vim.o.background = "light"
    colors_name = variant and "xy-zed-light" or "xy-zed"
  elseif resolved == "dark" then
    vim.o.background = "dark"
    colors_name = variant and "xy-zed-dark" or "xy-zed"
  else
    colors_name = "xy-zed"
    resolved = vim.o.background == "light" and "light" or "dark"
  end

  if vim.fn.exists "syntax_on" == 1 then
    vim.cmd "syntax reset"
  end

  vim.o.termguicolors = true
  vim.g.colors_name = colors_name

  local c = palette.get(resolved)
  set_terminal_colors(c)
  theme.set_highlights(resolved)

  -- Always invalidate dynamic auto-detect lualine theme so next load reflects active variant
  package.loaded["lualine.themes.xy-zed"] = nil

  if package.loaded["lvim.core.lualine.components"] then
    pcall(require("lvim.core.lualine.components").refresh_highlights)
  end

  if package.loaded["bufferline.highlights"] and package.loaded["bufferline.config"] then
    pcall(function()
      local bl_hl = require "bufferline.highlights"
      local bl_cfg = require "bufferline.config"
      local updated = bl_cfg.update_highlights()
      if updated and updated.highlights and updated.highlights.buffer_selected then
        updated.highlights.buffer_selected.bg = c.bg_tab_selected
        updated.highlights.buffer_selected.underline = true
        updated.highlights.buffer_selected.sp = c.accent
      end
      bl_hl.reset_icon_hl_cache()
      bl_hl.set_all(updated)
    end)
  end

  if package.loaded["lualine"] then
    pcall(function()
      require("lualine").refresh()
    end)
  end
end

---Configure xy-zed options without eagerly loading the colorscheme
---@param opts? table
function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})
end

return M
