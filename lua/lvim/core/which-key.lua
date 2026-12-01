local M = {}

local function jump_diagnostic(count)
  if vim.diagnostic.jump then
    vim.diagnostic.jump { count = count, float = true }
  elseif count > 0 then
    vim.diagnostic.goto_next { float = true }
  else
    vim.diagnostic.goto_prev { float = true }
  end
end

local function get_nvim_log_path()
  local env_log = vim.env.NVIM_LOG_FILE
  if env_log and env_log ~= "" then
    return env_log
  end
  return vim.fs.joinpath(vim.fn.stdpath "log", "log")
end

M.config = function()
  lvim.builtin.which_key = {
    ---@usage disable which-key completely [not recommended]
    active = true,
    on_config_done = nil,
    setup = {
      plugins = {
        marks = false, -- shows a list of your marks on ' and `
        registers = false, -- shows your registers on " in NORMAL or <C-r> in INSERT mode
        spelling = {
          enabled = true,
          suggestions = 20,
        }, -- use which-key for spelling hints
        -- the presets plugin, adds help for a bunch of default keybindings in Neovim
        -- No actual key bindings are created
        presets = {
          operators = false, -- adds help for operators like d, y, ...
          motions = false, -- adds help for motions
          text_objects = false, -- help for text objects triggered after entering an operator
          windows = false, -- default bindings on <c-w>
          nav = false, -- misc bindings to work with windows
          z = false, -- bindings for folds, spelling and others prefixed with z
          g = false, -- bindings for prefixed with g
        },
      },
      -- add operators that will trigger motion and text object completion
      -- to enable all native operators, set the preset / operators plugin above
      operators = { gc = "Comments" },
      key_labels = {
        -- override the label used to display some keys. It doesn't effect WK in any other way.
        -- For example:
        -- ["<space>"] = "SPC",
        -- ["<cr>"] = "RET",
        -- ["<tab>"] = "TAB",
      },
      icons = {
        breadcrumb = lvim.icons.ui.DoubleChevronRight, -- symbol used in the command line area that shows your active key combo
        separator = lvim.icons.ui.BoldArrowRight, -- symbol used between a key and it's label
        group = lvim.icons.ui.Plus, -- symbol prepended to a group
      },
      popup_mappings = {
        scroll_down = "<c-d>", -- binding to scroll down inside the popup
        scroll_up = "<c-u>", -- binding to scroll up inside the popup
      },
      window = {
        border = "single", -- none, single, double, shadow
        position = "bottom", -- bottom, top
        margin = { 1, 0, 1, 0 }, -- extra window margin [top, right, bottom, left]
        padding = { 2, 2, 2, 2 }, -- extra window padding [top, right, bottom, left]
        winblend = 0,
      },
      layout = {
        height = { min = 4, max = 25 }, -- min and max height of the columns
        width = { min = 20, max = 50 }, -- min and max width of the columns
        spacing = 3, -- spacing between columns
        align = "left", -- align columns left, center or right
      },
      ignore_missing = true, -- enable this to hide mappings for which you didn't specify a label
      hidden = { "<silent>", "<cmd>", "<Cmd>", "<CR>", "call", "lua", "^:", "^ " }, -- hide mapping boilerplate
      show_help = true, -- show help message on the command line when the popup is visible
      show_keys = true, -- show the currently pressed key and its label as a message in the command line
      triggers = "auto", -- automatically setup triggers
      -- triggers = {"<leader>"} -- or specify a list manually
      triggers_blacklist = {
        -- list of mode / prefixes that should never be hooked by WhichKey
        -- this is mostly relevant for key maps that start with a native binding
        -- most people should not need to change this
        i = { "j", "k" },
        v = { "j", "k" },
      },
      -- disable the WhichKey popup for certain buf types and file types.
      -- Disabled by default for Telescope
      disable = {
        buftypes = {},
        filetypes = { "TelescopePrompt" },
      },
    },

    opts = {
      mode = "n", -- NORMAL mode
      prefix = "<leader>",
      buffer = nil, -- Global mappings. Specify a buffer number for buffer local mappings
      silent = true, -- use `silent` when creating keymaps
      noremap = true, -- use `noremap` when creating keymaps
      nowait = true, -- use `nowait` when creating keymaps
    },
    vopts = {
      mode = "v", -- VISUAL mode
      prefix = "<leader>",
      buffer = nil, -- Global mappings. Specify a buffer number for buffer local mappings
      silent = true, -- use `silent` when creating keymaps
      noremap = true, -- use `noremap` when creating keymaps
      nowait = true, -- use `nowait` when creating keymaps
    },
    -- NOTE: Prefer using : over <cmd> as the latter avoids going back in normal-mode.
    -- see https://neovim.io/doc/user/map.html#:map-cmd
    vmappings = {
      ["/"] = { "<Plug>(comment_toggle_linewise_visual)", "Comment toggle linewise (visual)" },
      l = {
        name = "LSP",
        a = { "<cmd>lua vim.lsp.buf.code_action()<cr>", "Code Action" },
      },
      g = {
        name = "Git",
        r = { ":Gitsigns reset_hunk<cr>", "Reset Hunk" },
        s = { ":Gitsigns stage_hunk<cr>", "Stage Hunk" },
      },
    },
    mappings = {
      [";"] = { "<cmd>Alpha<CR>", "Dashboard" },
      ["q"] = { "<cmd>confirm q<CR>", "Quit" },
      ["/"] = { "<Plug>(comment_toggle_linewise_current)", "Comment toggle current line" },
      ["c"] = { "<cmd>BufferKill<CR>", "Close Buffer" },
      ["f"] = {
        function()
          require("lvim.core.navigation").find_files()
        end,
        "Find File",
      },
      ["h"] = { "<cmd>nohlsearch<CR>", "No Highlight" },
      ["e"] = {
        function()
          require("lvim.core.navigation").toggle_explorer()
        end,
        "Explorer",
      },
      ["r"] = { "<cmd>LvimReload<CR>", "Reload Configuration" },
      ["R"] = { "<cmd>LvimReload<CR>", "Reload Configuration" },
      b = {
        name = "Buffers",
        j = { "<cmd>BufferLinePick<cr>", "Jump" },
        f = {
          function()
            require("lvim.core.navigation").open_buffer_picker()
          end,
          "Find",
        },
        b = { "<cmd>BufferLineCyclePrev<cr>", "Previous" },
        n = { "<cmd>BufferLineCycleNext<cr>", "Next" },
        c = { "<cmd>BufferKill<cr>", "Close Buffer" },
        r = { "<cmd>TerminalRename<cr>", "Rename Terminal" },
        W = { "<cmd>noautocmd w<cr>", "Save without formatting (noautocmd)" },
        e = {
          "<cmd>BufferLinePickClose<cr>",
          "Pick which buffer to close",
        },
        h = { "<cmd>BufferLineCloseLeft<cr>", "Close all to the left" },
        l = {
          "<cmd>BufferLineCloseRight<cr>",
          "Close all to the right",
        },
        D = {
          "<cmd>BufferLineSortByDirectory<cr>",
          "Sort by directory",
        },
        L = {
          "<cmd>BufferLineSortByExtension<cr>",
          "Sort by language",
        },
      },
      d = {
        name = "Debug",
        t = { "<cmd>lua require'dap'.toggle_breakpoint()<cr>", "Toggle Breakpoint" },
        b = { "<cmd>lua require'dap'.step_back()<cr>", "Step Back" },
        c = { "<cmd>lua require'dap'.continue()<cr>", "Continue" },
        C = { "<cmd>lua require'dap'.run_to_cursor()<cr>", "Run To Cursor" },
        d = { "<cmd>lua require'dap'.disconnect()<cr>", "Disconnect" },
        g = { "<cmd>lua require'dap'.session()<cr>", "Get Session" },
        i = { "<cmd>lua require'dap'.step_into()<cr>", "Step Into" },
        o = { "<cmd>lua require'dap'.step_over()<cr>", "Step Over" },
        u = { "<cmd>lua require'dap'.step_out()<cr>", "Step Out" },
        p = { "<cmd>lua require'dap'.pause()<cr>", "Pause" },
        r = { "<cmd>lua require'dap'.repl.toggle()<cr>", "Toggle Repl" },
        s = { "<cmd>lua require'dap'.continue()<cr>", "Start" },
        q = { "<cmd>lua require'dap'.close()<cr>", "Quit" },
        U = { "<cmd>lua require'dapui'.toggle({reset = true})<cr>", "Toggle UI" },
      },
      p = {
        name = "Plugins",
        i = { "<cmd>Lazy install<cr>", "Install" },
        s = { "<cmd>Lazy sync<cr>", "Sync" },
        S = { "<cmd>Lazy home<cr>", "Status" },
        c = { "<cmd>Lazy clean<cr>", "Clean" },
        u = { "<cmd>Lazy update<cr>", "Update" },
        p = { "<cmd>Lazy profile<cr>", "Profile" },
        l = { "<cmd>Lazy log<cr>", "Log" },
        d = { "<cmd>Lazy debug<cr>", "Debug" },
      },
      g = {
        name = "Git",
        g = {
          function()
            require("lvim.core.terminal").lazygit_toggle()
          end,
          "Lazygit",
        },
        G = {
          function()
            require("lvim.core.terminal").lazygit_toggle { use_root = true }
          end,
          "Lazygit (workspace root)",
        },
        j = { "<cmd>lua require 'gitsigns'.nav_hunk('next', {navigation_message = false})<cr>", "Next Hunk" },
        k = { "<cmd>lua require 'gitsigns'.nav_hunk('prev', {navigation_message = false})<cr>", "Prev Hunk" },
        l = { "<cmd>lua require 'gitsigns'.blame_line()<cr>", "Blame" },
        L = { "<cmd>lua require 'gitsigns'.blame_line({full=true})<cr>", "Blame Line (full)" },
        p = { "<cmd>lua require 'gitsigns'.preview_hunk()<cr>", "Preview Hunk" },
        r = { "<cmd>lua require 'gitsigns'.reset_hunk()<cr>", "Reset Hunk" },
        R = { "<cmd>lua require 'gitsigns'.reset_buffer()<cr>", "Reset Buffer" },
        s = { "<cmd>lua require 'gitsigns'.stage_hunk()<cr>", "Stage Hunk" },
        u = {
          "<cmd>lua require 'gitsigns'.undo_stage_hunk()<cr>",
          "Undo Stage Hunk",
        },
        o = { "<cmd>Telescope git_status<cr>", "Open changed file" },
        b = { "<cmd>Telescope git_branches<cr>", "Checkout branch" },
        c = { "<cmd>Telescope git_commits<cr>", "Checkout commit" },
        C = {
          "<cmd>Telescope git_bcommits<cr>",
          "Checkout commit(for current file)",
        },
        d = {
          "<cmd>lua require('lvim.core.gitsigns').toggle_diff('HEAD')<cr>",
          "Git Diff",
        },
      },
      k = {
        name = "Keys",
        a = { name = "Alt" },
        c = { name = "Ctrl" },
        k = { "<cmd>Telescope keymaps<cr>", "All Keymaps" },
      },
      l = {
        name = "LSP",
        a = { "<cmd>lua vim.lsp.buf.code_action()<cr>", "Code Action" },
        d = { "<cmd>Telescope diagnostics bufnr=0 theme=get_ivy<cr>", "Buffer Diagnostics" },
        w = { "<cmd>Telescope diagnostics<cr>", "Diagnostics" },
        f = { "<cmd>lua require('lvim.lsp.utils').format()<cr>", "Format" },
        i = { "<cmd>LspInfo<cr>", "Info" },
        I = { "<cmd>Mason<cr>", "Mason Info" },
        j = {
          function()
            jump_diagnostic(1)
          end,
          "Next Diagnostic",
        },
        k = {
          function()
            jump_diagnostic(-1)
          end,
          "Prev Diagnostic",
        },
        l = { "<cmd>lua vim.lsp.codelens.run()<cr>", "CodeLens Action" },
        q = { "<cmd>lua vim.diagnostic.setloclist()<cr>", "Quickfix" },
        r = { "<cmd>lua vim.lsp.buf.rename()<cr>", "Rename" },
        s = { "<cmd>Telescope lsp_document_symbols<cr>", "Document Symbols" },
        S = {
          "<cmd>Telescope lsp_dynamic_workspace_symbols<cr>",
          "Workspace Symbols",
        },
        e = { "<cmd>Telescope quickfix<cr>", "Telescope Quickfix" },
      },
      L = {
        name = "LunarVim",
        c = {
          function()
            vim.cmd.edit(get_config_dir() .. "/config.lua")
          end,
          "Edit config.lua",
        },
        d = { "<cmd>LvimDocs<cr>", "View LunarVim's docs" },
        f = {
          "<cmd>lua require('lvim.core.telescope.custom-finders').find_lunarvim_files()<cr>",
          "Find LunarVim files",
        },
        g = {
          "<cmd>lua require('lvim.core.telescope.custom-finders').grep_lunarvim_files()<cr>",
          "Grep LunarVim files",
        },
        k = { "<cmd>Telescope keymaps<cr>", "View LunarVim's keymappings" },
        i = {
          "<cmd>lua require('lvim.core.info').toggle_popup(vim.bo.filetype)<cr>",
          "Toggle LunarVim Info",
        },
        I = {
          "<cmd>lua require('lvim.core.telescope.custom-finders').view_lunarvim_changelog()<cr>",
          "View LunarVim's changelog",
        },
        l = {
          name = "Logs",
          d = {
            function()
              require("lvim.core.terminal").toggle_log_view(require("lvim.core.log").get_path())
            end,
            "view default log",
          },
          D = {
            function()
              vim.cmd.edit(require("lvim.core.log").get_path())
            end,
            "Open the default logfile",
          },
          l = {
            function()
              require("lvim.core.terminal").toggle_log_view(vim.lsp.get_log_path())
            end,
            "view lsp log",
          },
          L = {
            function()
              vim.cmd.edit(vim.lsp.get_log_path())
            end,
            "Open the LSP logfile",
          },
          n = {
            function()
              require("lvim.core.terminal").toggle_log_view(get_nvim_log_path())
            end,
            "view neovim log",
          },
          N = {
            function()
              vim.cmd.edit(get_nvim_log_path())
            end,
            "Open the Neovim logfile",
          },
        },
        r = { "<cmd>LvimReload<cr>", "Reload LunarVim's configuration" },
        u = { "<cmd>LvimUpdate<cr>", "Update LunarVim" },
      },
      s = {
        name = "Search",
        b = { "<cmd>Telescope git_branches<cr>", "Checkout branch" },
        c = { "<cmd>Telescope colorscheme<cr>", "Colorscheme" },
        f = {
          function()
            local ok, builtin = pcall(require, "telescope.builtin")
            if ok then
              require("lvim.core.navigation").focus_main_window()
              builtin.find_files()
            else
              vim.notify("Telescope is not available", vim.log.levels.WARN)
            end
          end,
          "Find File",
        },
        h = { "<cmd>Telescope help_tags<cr>", "Find Help" },
        H = { "<cmd>Telescope highlights<cr>", "Find highlight groups" },
        M = { "<cmd>Telescope man_pages<cr>", "Man Pages" },
        r = {
          function()
            require("lvim.core.navigation").recent_files()
          end,
          "Open Recent File",
        },
        R = { "<cmd>Telescope registers<cr>", "Registers" },
        t = {
          function()
            require("lvim.core.navigation").live_grep()
          end,
          "Text",
        },
        k = { "<cmd>Telescope keymaps<cr>", "Keymaps" },
        C = { "<cmd>Telescope commands<cr>", "Commands" },
        l = { "<cmd>Telescope resume<cr>", "Resume last search" },
      },
      T = {
        name = "Treesitter",
        i = { ":TSConfigInfo<cr>", "Info" },
      },
      w = {
        name = "Window",
        w = { "<cmd>w!<cr>", "Save" },
        h = { "<C-w>h", "Move to left window" },
        j = { "<C-w>j", "Move to lower window" },
        k = { "<C-w>k", "Move to upper window" },
        l = { "<C-w>l", "Move to right window" },
        n = { "<C-w>w", "Cycle to next window" },
        p = { "<C-w>p", "Previous window" },
        s = { "<cmd>split<cr>", "Split horizontal" },
        v = { "<cmd>vsplit<cr>", "Split vertical" },
        c = { "<cmd>close<cr>", "Close window" },
        o = { "<cmd>only<cr>", "Close other windows" },
        ["="] = { "<C-w>=", "Balance windows" },
      },
    },
  }
end

local function collect_leaf_lhs(tbl, prefix, out)
  if type(tbl) ~= "table" then
    return
  end
  for k, v in pairs(tbl) do
    if type(k) == "string" and k ~= "name" and type(v) == "table" then
      local lhs = prefix .. k
      if v[1] ~= nil and v.name == nil then
        out[#out + 1] = lhs
      else
        collect_leaf_lhs(v, lhs, out)
      end
    end
  end
end

---Clear previously registered which-key leaf mappings before re-registering on reload.
---@param prev_mappings table?
---@param prev_opts table?
M.clear_mappings = function(prev_mappings, prev_opts)
  if type(prev_mappings) ~= "table" then
    return
  end
  local mode = (type(prev_opts) == "table" and prev_opts.mode) or "n"
  local prefix = (type(prev_opts) == "table" and prev_opts.prefix) or "<leader>"
  local buffer = type(prev_opts) == "table" and prev_opts.buffer or nil
  local del_opts = buffer and { buffer = buffer } or nil
  local leaves = {}
  collect_leaf_lhs(prev_mappings, prefix, leaves)
  for _, lhs in ipairs(leaves) do
    pcall(vim.keymap.del, mode, lhs, del_opts)
  end
end

local MODIFIER_MODE_ORDER = { "n", "t", "i", "x" }
local MODIFIER_MODE_LABELS = {
  n = "Normal",
  t = "Terminal",
  i = "Insert",
  x = "Visual",
}

local SPECIAL_KEY_MAP = {
  bslash = { trigger = "\\", display = "\\" },
  space = { trigger = "<Space>", display = "Space" },
  tab = { trigger = "<Tab>", display = "Tab" },
  up = { trigger = "<Up>", display = "Up" },
  down = { trigger = "<Down>", display = "Down" },
  left = { trigger = "<Left>", display = "Left" },
  right = { trigger = "<Right>", display = "Right" },
}

local SKIPPED_SPECIAL_KEYS = {
  esc = true,
  ["s-tab"] = true,
}

local function is_builtin_default_map(km)
  local desc = type(km.desc) == "string" and km.desc or ""
  local rhs = type(km.rhs) == "string" and km.rhs or ""
  if desc:match "^:help%s" or desc:match "%-default$" or rhs:match "^:help%s" then
    return true
  end
  if rhs:match "^<Plug>" or (type(km.lhs) == "string" and km.lhs:match "^<Plug>") then
    return true
  end
  return false
end

local function parse_modifier_lhs(lhs)
  if type(lhs) ~= "string" then
    return nil
  end
  local mod, body = lhs:match "^<([MmAaCc])%-(.-)>$"
  if not mod or not body or body == "" or body:find "[<>]" then
    return nil
  end

  local group = (mod == "C" or mod == "c") and "c" or "a"
  local lower_body = body:lower()
  if SKIPPED_SPECIAL_KEYS[lower_body] then
    return nil
  end

  local special = SPECIAL_KEY_MAP[lower_body]
  if special then
    return group, special.trigger, special.display
  end

  if #body == 1 then
    if group == "c" and body:match "^%u$" then
      local lc = body:lower()
      return group, lc, lc
    end
    return group, body, body
  end

  return nil
end

local function format_fallback_desc(km)
  if type(km.desc) == "string" and vim.trim(km.desc) ~= "" then
    return vim.trim(km.desc)
  end
  if type(km.rhs) == "string" and vim.trim(km.rhs) ~= "" then
    return vim.trim(km.rhs)
  end
  return "Custom shortcut"
end

local function collapse_digit_entries(entries)
  local prefix = nil
  for d = 1, 9 do
    local entry = entries[tostring(d)]
    if not entry then
      return
    end
    local base = entry.desc:match "^(.-)%s*%d+$"
    if not base or base == "" then
      return
    end
    if prefix == nil then
      prefix = base
    elseif prefix ~= base then
      return
    end
  end

  local first = entries["1"]
  first.display = "1..9"
  first.desc = prefix
  for d = 2, 9 do
    entries[tostring(d)] = nil
  end
end

---Dynamically populate `<leader>ka` (Alt) and `<leader>kc` (Ctrl) from live keymaps.
---Preserves user-defined entries and filters out Neovim built-in defaults.
---@param mappings table?
M.populate_modifier_menus = function(mappings)
  if type(mappings) ~= "table" or type(mappings.k) ~= "table" then
    return
  end

  local targets = {
    a = type(mappings.k.a) == "table" and mappings.k.a or nil,
    c = type(mappings.k.c) == "table" and mappings.k.c or nil,
  }
  if not targets.a and not targets.c then
    return
  end

  local collected = { a = {}, c = {} }
  for _, mode in ipairs(MODIFIER_MODE_ORDER) do
    for _, km in ipairs(vim.api.nvim_get_keymap(mode)) do
      if not is_builtin_default_map(km) then
        local group, trigger, display = parse_modifier_lhs(km.lhs)
        if group and targets[group] then
          local existing = collected[group][trigger]
          local desc = format_fallback_desc(km)
          if not existing then
            collected[group][trigger] = {
              display = display,
              desc = desc,
              has_desc = type(km.desc) == "string" and vim.trim(km.desc) ~= "",
              mode = mode,
              has_normal = mode == "n",
              rhs = km.rhs,
              callback = km.callback,
            }
          elseif not existing.has_desc and type(km.desc) == "string" and vim.trim(km.desc) ~= "" then
            existing.desc = desc
            existing.has_desc = true
          end
        end
      end
    end
  end

  for _, group in ipairs { "a", "c" } do
    local target = targets[group]
    if target then
      local entries = collected[group]
      collapse_digit_entries(entries)
      local mod_label = group == "a" and "Alt" or "Ctrl"
      for trigger, entry in pairs(entries) do
        if target[trigger] == nil then
          local key_label = mod_label .. "+" .. entry.display
          local label = key_label .. " · " .. entry.desc
          local action
          if entry.has_normal then
            action = entry.callback or entry.rhs
          else
            local mode_name = MODIFIER_MODE_LABELS[entry.mode] or entry.mode
            action = function()
              vim.notify(string.format("Use %s in %s mode: %s", key_label, mode_name, entry.desc), vim.log.levels.INFO)
            end
          end
          if action ~= nil then
            target[trigger] = { action, label }
          end
        end
      end
    end
  end
end

M.setup = function()
  local which_key = require "which-key"

  which_key.setup(lvim.builtin.which_key.setup)

  local opts = lvim.builtin.which_key.opts
  local vopts = lvim.builtin.which_key.vopts

  local mappings = lvim.builtin.which_key.mappings
  local vmappings = lvim.builtin.which_key.vmappings

  M.populate_modifier_menus(mappings)

  which_key.register(mappings, opts)
  which_key.register(vmappings, vopts)

  if lvim.builtin.which_key.on_config_done then
    lvim.builtin.which_key.on_config_done(which_key)
  end
end

return M
