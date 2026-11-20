local M = {}

function M.config()
  lvim.builtin.autopairs = {
    active = true,
    on_config_done = nil,
    ---@usage  modifies the function or method delimiter by filetypes
    map_char = {
      all = "(",
      tex = "{",
    },
    ---@usage check bracket in same line
    enable_check_bracket_line = false,
    ---@usage check treesitter
    check_ts = true,
    ts_config = {
      lua = { "string", "source" },
      javascript = { "string", "template_string" },
      java = false,
    },
    disable_filetype = { "TelescopePrompt", "spectre_panel" },
    ---@usage disable when recording or executing a macro
    disable_in_macro = false,
    ---@usage disable  when insert after visual block mode
    disable_in_visualblock = false,
    disable_in_replace_mode = true,
    ignored_next_char = string.gsub([[ [%w%%%'%[%"%.] ]], "%s+", ""),
    enable_moveright = true,
    ---@usage add bracket pairs after quote
    enable_afterquote = true,
    ---@usage trigger abbreviation
    enable_abbr = false,
    ---@usage switch for basic rule break undo sequence
    break_undo = true,
    map_cr = true,
    ---@usage map the <BS> key
    map_bs = true,
    ---@usage map <c-w> to delete a pair if possible
    map_c_w = false,
    ---@usage Map the <C-h> key to delete a pair
    map_c_h = false,
    ---@usage  change default fast_wrap
    fast_wrap = {
      map = "<M-e>",
      chars = { "{", "[", "(", '"', "'" },
      pattern = string.gsub([[ [%'%"%)%>%]%)%}%,] ]], "%s+", ""),
      offset = 0, -- Offset from pattern match
      end_key = "$",
      keys = "qwertyuiopzxcvbnmasdfghjkl",
      check_comma = true,
      highlight = "Search",
      highlight_grey = "Comment",
    },
  }
end

local function on_confirm_done(...)
  require("nvim-autopairs.completion.cmp").on_confirm_done()(...)
end

M.setup = function()
  local status_ok, autopairs = pcall(require, "nvim-autopairs")
  if not status_ok then
    return
  end

  local cfg = lvim.builtin.autopairs
  autopairs.setup {
    check_ts = cfg.check_ts,
    enable_check_bracket_line = cfg.enable_check_bracket_line,
    ts_config = cfg.ts_config,
    disable_filetype = cfg.disable_filetype,
    disable_in_macro = cfg.disable_in_macro,
    disable_in_visualblock = cfg.disable_in_visualblock,
    disable_in_replace_mode = cfg.disable_in_replace_mode,
    ignored_next_char = cfg.ignored_next_char,
    enable_moveright = cfg.enable_moveright,
    enable_afterquote = cfg.enable_afterquote,
    enable_abbr = cfg.enable_abbr,
    break_undo = cfg.break_undo,
    map_cr = cfg.map_cr,
    map_bs = cfg.map_bs,
    map_c_w = cfg.map_c_w,
    map_c_h = cfg.map_c_h,
    fast_wrap = cfg.fast_wrap,
  }

  if cfg.on_config_done then
    cfg.on_config_done(autopairs)
  end

  pcall(function()
    local cmp = require "cmp"
    cmp.event:off("confirm_done", on_confirm_done)
    cmp.event:on("confirm_done", on_confirm_done)
  end)
end

return M
