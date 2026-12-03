return {
  leader = "space",
  reload_config_on_save = true,
  colorscheme = "lunar",
  transparent_window = false,
  format_on_save = {
    ---@usage boolean: format on save (Default: false)
    enabled = false,
    ---@usage pattern string pattern used for the autocommand (Default: '*')
    pattern = "*",
    ---@usage timeout number timeout in ms for the format request (Default: 1000)
    timeout = 1000,
    ---@usage filter func to select client
    filter = require("lvim.lsp.utils").format_filter,
  },
  markdown_format_on_save = {
    ---@usage boolean: auto-format Markdown buffers on save (Default: true)
    enabled = true,
    ---@usage string[] filetypes to format on save
    filetypes = { "markdown", "markdown.mdx" },
    ---@usage string|string[] file patterns used for the BufWritePre autocommand
    pattern = { "*.md", "*.markdown", "*.mdx" },
    ---@usage number timeout in ms for formatting requests (Default: 2000)
    timeout = 2000,
    ---@usage number default print width when no project Prettier config is found (Default: 90)
    print_width = 90,
    ---@usage "always"|"never"|"preserve" default prose wrap when no project Prettier config is found (Default: "always")
    prose_wrap = "always",
    ---@usage boolean auto-register Prettier with none-ls when available (Default: true)
    register_prettier = true,
  },
  save_on_focus_change = {
    ---@usage boolean: auto-save modified file buffers on focus change (Default: true)
    enabled = true,
    ---@usage string|string[] pattern used for matching files to auto-save (Default: '*')
    pattern = "*",
    ---@usage string[] filetypes to exclude from auto-saving
    exclude_filetypes = {
      "gitcommit",
      "gitrebase",
      "hgcommit",
      "svn",
      "oil",
      "neo-tree",
      "NvimTree",
      "TelescopePrompt",
      "toggleterm",
      "alpha",
      "lazy",
      "mason",
      "qf",
      "help",
    },
  },
  session = {
    ---@usage boolean: automatically save and restore workspace sessions (Default: true)
    enabled = true,
    ---@usage boolean: auto-restore saved session on startup when launched with no file args (Default: true)
    auto_restore = true,
    ---@usage boolean: auto-save workspace session on exit (Default: true)
    auto_save = true,
    ---@usage boolean: save and reopen terminal buffers (Default: true)
    restore_terminals = true,
    ---@usage boolean: reopen file explorer (NvimTree) if it was open (Default: true)
    restore_explorer = true,
    ---@usage string|nil: directory where session files are stored (Default: <cache_dir>/sessions)
    dir = nil,
    ---@usage string[]: directories where automatic session save/restore is skipped
    exclude_dirs = { "~", "/", "/tmp" },
  },
  buffer_switcher = {
    ---@usage boolean: auto-confirm the hovered buffer after a slight delay when cycling with <C-Tab>/<C-S-Tab> (Default: true)
    auto_select = true,
    ---@usage number: delay in ms before auto-selecting the hovered buffer (Default: 500)
    auto_select_delay = 500,
  },
  keys = {},

  use_icons = true,
  icons = require "lvim.icons",

  builtin = {},

  plugins = {
    -- use config.lua for this not put here
  },

  lazy = {
    opts = {
      install = {
        missing = true,
        colorscheme = { "lunar", "habamax" },
      },
      ui = {
        border = "rounded",
      },
      root = require("lvim.utils").join_paths(get_runtime_dir(), "site", "pack", "lazy", "opt"),
      git = {
        timeout = 120,
      },
      lockfile = require("lvim.utils").join_paths(get_config_dir(), "lazy-lock.json"),
      performance = {
        rtp = {
          reset = false,
        },
      },
      defaults = {
        lazy = false,
        version = nil,
      },
      readme = {
        root = require("lvim.utils").join_paths(get_runtime_dir(), "lazy", "readme"),
      },
    },
  },

  autocommands = {},
  log = {
    ---@usage can be { "trace", "debug", "info", "warn", "error", "fatal" },
    level = "info",
    viewer = {
      ---@usage this will fallback on "less +F" if not found
      cmd = "lnav",
      layout_config = {
        ---@usage direction = 'vertical' | 'horizontal' | 'window' | 'float',
        direction = "horizontal",
        open_mapping = "",
        size = 40,
        float_opts = {},
      },
    },
    -- currently disabled due to instabilities
    override_notify = false,
  },
}
