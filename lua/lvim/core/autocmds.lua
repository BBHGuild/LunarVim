local M = {}
local Log = require "lvim.core.log"
local uv = vim.uv or vim.loop

local SAVE_ON_FOCUS_CHANGE_GROUP = "lvim_save_on_focus_change"
local saving_bufs = {}
local quitting_bufs = {}
local exiting = false

--- Load the default set of autogroups and autocommands.
function M.load_defaults()
  local definitions = {
    {
      "TextYankPost",
      {
        group = "_general_settings",
        pattern = "*",
        desc = "Highlight text on yank",
        callback = function()
          (vim.hl or vim.highlight).on_yank { higroup = "Search", timeout = 100 }
        end,
      },
    },
    {
      "FileType",
      {
        group = "_hide_dap_repl",
        pattern = "dap-repl",
        command = "set nobuflisted",
      },
    },
    {
      "FileType",
      {
        group = "_filetype_settings",
        pattern = { "lua" },
        desc = "fix gf functionality inside .lua files",
        callback = function()
          ---@diagnostic disable: assign-type-mismatch
          -- credit: https://github.com/sam4llis/nvim-lua-gf
          vim.opt_local.include = [[\v<((do|load)file|require|reload)[^''"]*[''"]\zs[^''"]+]]
          vim.opt_local.includeexpr = "substitute(v:fname,'\\.','/','g')"
          vim.opt_local.suffixesadd:prepend ".lua"
          vim.opt_local.suffixesadd:prepend "init.lua"

          for _, path in pairs(vim.api.nvim_list_runtime_paths()) do
            vim.opt_local.path:append(path .. "/lua")
          end
        end,
      },
    },
    {
      "FileType",
      {
        group = "_buffer_mappings",
        pattern = {
          "qf",
          "help",
          "man",
          "floaterm",
          "lspinfo",
          "lir",
          "lsp-installer",
          "null-ls-info",
          "tsplayground",
          "DressingSelect",
          "Jaq",
        },
        callback = function()
          vim.keymap.set("n", "q", "<cmd>close<cr>", { buffer = true })
          vim.opt_local.buflisted = false
        end,
      },
    },
    {
      "VimResized",
      {
        group = "_auto_resize",
        pattern = "*",
        command = [[
          let _auto_resize_current_tab = tabpagenr()
          tabdo wincmd =
          execute 'tabnext' _auto_resize_current_tab
        ]],
      },
    },
    {
      "FileType",
      {
        group = "_filetype_settings",
        pattern = "alpha",
        callback = function()
          vim.cmd [[
            set nobuflisted
          ]]
        end,
      },
    },
    {
      "FileType",
      {
        group = "_filetype_settings",
        pattern = "lir",
        callback = function()
          vim.opt_local.number = false
          vim.opt_local.relativenumber = false
        end,
      },
    },
    {
      "ColorScheme",
      {
        group = "_lvim_colorscheme",
        callback = function()
          if lvim.builtin.breadcrumbs.active then
            require("lvim.core.breadcrumbs").get_winbar()
          end
          local statusline_hl = vim.api.nvim_get_hl(0, { name = "StatusLine", link = false })
          local cursorline_hl = vim.api.nvim_get_hl(0, { name = "CursorLine", link = false })
          local normal_hl = vim.api.nvim_get_hl(0, { name = "Normal", link = false })
          local is_light = vim.o.background == "light"
          local copilot_fg = is_light and "#1a7f37" or "#6CC644"
          local git_fg = is_light and "#9a6700" or "#E8AB53"
          vim.api.nvim_set_hl(0, "CmpItemKindCopilot", { fg = copilot_fg })
          vim.api.nvim_set_hl(0, "CmpItemKindTabnine", { fg = is_light and "#8250df" or "#CA42F0" })
          vim.api.nvim_set_hl(0, "CmpItemKindCrate", { fg = is_light and "#bc4c00" or "#F64D00" })
          vim.api.nvim_set_hl(0, "CmpItemKindEmoji", { fg = is_light and "#9a6700" or "#FDE030" })
          vim.api.nvim_set_hl(0, "SLCopilot", { fg = copilot_fg, bg = statusline_hl.bg })
          vim.api.nvim_set_hl(0, "SLGitIcon", { fg = git_fg, bg = cursorline_hl.bg })
          vim.api.nvim_set_hl(0, "SLBranchName", { fg = normal_hl.fg, bg = cursorline_hl.bg })
          vim.api.nvim_set_hl(0, "SLSeparator", { fg = cursorline_hl.fg, bg = statusline_hl.bg })
        end,
      },
    },
    { -- taken from AstroNvim
      "BufEnter",
      {
        group = "_dir_opened",
        nested = true,
        callback = function(args)
          local bufname = vim.api.nvim_buf_get_name(args.buf)
          if require("lvim.utils").is_directory(bufname) then
            vim.api.nvim_del_augroup_by_name "_dir_opened"
            vim.api.nvim_exec_autocmds("User", { pattern = "DirOpened" })
            vim.api.nvim_exec_autocmds(args.event, { buffer = args.buf, data = args.data })
          end
        end,
      },
    },
    { -- taken from AstroNvim
      { "BufRead", "BufWinEnter", "BufNewFile" },
      {
        group = "_file_opened",
        nested = true,
        callback = function(args)
          local buftype = vim.api.nvim_get_option_value("buftype", { buf = args.buf })
          local bufname = vim.api.nvim_buf_get_name(args.buf)
          if not (bufname == "" or buftype == "nofile") then
            vim.api.nvim_del_augroup_by_name "_file_opened"
            vim.api.nvim_exec_autocmds("User", { pattern = "FileOpened" })
            require("lvim.lsp").setup()
          end
        end,
      },
    },
  }

  M.define_autocmds(definitions)
  M.configure_save_on_focus_change()
  require("lvim.core.markdown_format").configure()
  require("lvim.core.session").configure()
  require("lvim.core.navigation").setup_mru()
  require("lvim.core.split-winbar").setup()
end

local get_format_on_save_opts = function()
  local defaults = require("lvim.config.defaults").format_on_save
  -- accept a basic boolean `lvim.format_on_save=true`
  if type(lvim.format_on_save) ~= "table" then
    return defaults
  end

  return {
    pattern = lvim.format_on_save.pattern or defaults.pattern,
    timeout = lvim.format_on_save.timeout or defaults.timeout,
    filter = lvim.format_on_save.filter or defaults.filter,
  }
end

function M.enable_format_on_save()
  local opts = get_format_on_save_opts()
  vim.api.nvim_create_augroup("lsp_format_on_save", { clear = true })
  vim.api.nvim_create_autocmd("BufWritePre", {
    group = "lsp_format_on_save",
    pattern = opts.pattern,
    callback = function(args)
      local buf = args.buf
      if vim.api.nvim_buf_is_valid(buf) and vim.b[buf]._lvim_formatted_in_write then
        return
      end
      require("lvim.lsp.utils").format { bufnr = buf, timeout_ms = opts.timeout, filter = opts.filter }
      if vim.api.nvim_buf_is_valid(buf) then
        vim.b[buf]._lvim_formatted_in_write = true
        vim.schedule(function()
          if vim.api.nvim_buf_is_valid(buf) then
            vim.b[buf]._lvim_formatted_in_write = nil
          end
        end)
      end
    end,
  })
  vim.api.nvim_create_autocmd("BufWritePost", {
    group = "lsp_format_on_save",
    pattern = opts.pattern,
    callback = function(args)
      if vim.api.nvim_buf_is_valid(args.buf) then
        vim.b[args.buf]._lvim_formatted_in_write = nil
      end
    end,
  })
  Log:debug "enabled format-on-save"
end

function M.disable_format_on_save()
  M.clear_augroup "lsp_format_on_save"
  Log:debug "disabled format-on-save"
end

function M.configure_format_on_save()
  if type(lvim.format_on_save) == "table" and lvim.format_on_save.enabled then
    M.enable_format_on_save()
  elseif lvim.format_on_save == true then
    M.enable_format_on_save()
  else
    M.disable_format_on_save()
  end
end

function M.toggle_format_on_save()
  local exists, autocmds = pcall(vim.api.nvim_get_autocmds, {
    group = "lsp_format_on_save",
    event = "BufWritePre",
  })
  if not exists or #autocmds == 0 then
    M.enable_format_on_save()
  else
    M.disable_format_on_save()
  end
end

local function get_save_on_focus_change_opts()
  local defaults = require("lvim.config.defaults").save_on_focus_change
  if type(lvim.save_on_focus_change) ~= "table" then
    return defaults
  end

  return {
    pattern = lvim.save_on_focus_change.pattern or defaults.pattern,
    exclude_filetypes = lvim.save_on_focus_change.exclude_filetypes or defaults.exclude_filetypes,
  }
end

local function compile_pattern_matcher(pattern)
  if pattern == nil or pattern == "*" then
    return nil
  end

  local patterns = type(pattern) == "table" and pattern or { pattern }
  if #patterns == 0 then
    return nil
  end

  local compiled = {}
  for _, pat in ipairs(patterns) do
    if type(pat) == "string" then
      if pat == "*" or pat == "" then
        return nil
      end
      local ok, rx = pcall(vim.regex, vim.fn.glob2regpat(pat))
      if ok and rx then
        compiled[#compiled + 1] = {
          regex = rx,
          match_full_path = pat:find("/", 1, true) ~= nil,
        }
      end
    end
  end

  if #compiled == 0 then
    return nil
  end

  return function(path)
    local normalized = path:gsub("\\", "/")
    local basename = vim.fs.basename(normalized)
    for _, entry in ipairs(compiled) do
      local target = entry.match_full_path and normalized or basename
      if entry.regex:match_str(target) ~= nil then
        return true
      end
    end
    return false
  end
end

local function make_filetype_lookup(filetypes)
  local lookup = {}
  if type(filetypes) ~= "table" then
    return lookup
  end
  for _, ft in ipairs(filetypes) do
    if type(ft) == "string" and ft ~= "" then
      lookup[ft] = true
    end
  end
  return lookup
end

local function can_save_buffer(bufnr, excluded_filetypes, pattern_matcher)
  if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) or not vim.api.nvim_buf_is_loaded(bufnr) then
    return false
  end

  if vim.b[bufnr].lvim_disable_save_on_focus_change then
    return false
  end

  local bo = vim.bo[bufnr]
  if not bo.modified or bo.buftype ~= "" or bo.readonly or not bo.modifiable then
    return false
  end

  if excluded_filetypes[bo.filetype] then
    return false
  end

  local name = vim.api.nvim_buf_get_name(bufnr)
  if name == "" or name:match "^[%a][%w%+%-%.]*://" then
    return false
  end

  if pattern_matcher and not pattern_matcher(name) then
    return false
  end

  local stat = uv.fs_stat(name)
  if stat then
    if stat.type == "directory" or vim.fn.filewritable(name) ~= 1 then
      return false
    end
  else
    local parent = vim.fs.dirname(name)
    if not parent or parent == "" or vim.fn.filewritable(parent) ~= 2 then
      return false
    end
  end

  return true
end

local function save_buffer(bufnr, excluded_filetypes, pattern_matcher)
  if vim.fn.getcmdwintype() ~= "" then
    return false
  end

  if saving_bufs[bufnr] then
    return false
  end

  if not can_save_buffer(bufnr, excluded_filetypes, pattern_matcher) then
    return false
  end

  saving_bufs[bufnr] = true
  local ok = pcall(vim.api.nvim_buf_call, bufnr, function()
    vim.cmd "silent! update"
  end)
  saving_bufs[bufnr] = nil
  return ok
end

function M.is_save_on_focus_change_enabled()
  local exists, autocmds = pcall(vim.api.nvim_get_autocmds, {
    group = SAVE_ON_FOCUS_CHANGE_GROUP,
  })
  return exists and #autocmds > 0
end

function M.enable_save_on_focus_change()
  local opts = get_save_on_focus_change_opts()
  local excluded_filetypes = make_filetype_lookup(opts.exclude_filetypes)
  local pattern_matcher = compile_pattern_matcher(opts.pattern)

  quitting_bufs = {}
  exiting = false

  vim.api.nvim_create_augroup(SAVE_ON_FOCUS_CHANGE_GROUP, { clear = true })

  vim.api.nvim_create_autocmd("QuitPre", {
    group = SAVE_ON_FOCUS_CHANGE_GROUP,
    pattern = "*",
    desc = "Skip save-on-focus-change while quitting a buffer",
    callback = function(args)
      local buf = args.buf
      quitting_bufs[buf] = true
      vim.schedule(function()
        quitting_bufs[buf] = nil
      end)
    end,
  })

  vim.api.nvim_create_autocmd("ExitPre", {
    group = SAVE_ON_FOCUS_CHANGE_GROUP,
    pattern = "*",
    desc = "Skip save-on-focus-change while exiting Neovim",
    callback = function()
      exiting = true
      vim.schedule(function()
        exiting = false
      end)
    end,
  })

  vim.api.nvim_create_autocmd({ "BufLeave", "WinLeave", "TabLeave" }, {
    group = SAVE_ON_FOCUS_CHANGE_GROUP,
    pattern = "*",
    nested = true,
    desc = "Auto-save modified buffer when switching focus inside Neovim",
    callback = function(args)
      if exiting or quitting_bufs[args.buf] then
        return
      end
      save_buffer(args.buf, excluded_filetypes, pattern_matcher)
    end,
  })

  vim.api.nvim_create_autocmd("FocusLost", {
    group = SAVE_ON_FOCUS_CHANGE_GROUP,
    pattern = "*",
    nested = true,
    desc = "Auto-save modified buffers when Neovim loses focus",
    callback = function()
      if exiting then
        return
      end
      for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        save_buffer(buf, excluded_filetypes, pattern_matcher)
      end
    end,
  })

  Log:debug "enabled save-on-focus-change"
end

function M.disable_save_on_focus_change()
  pcall(vim.api.nvim_clear_autocmds, { group = SAVE_ON_FOCUS_CHANGE_GROUP })
  quitting_bufs = {}
  exiting = false
  Log:debug "disabled save-on-focus-change"
end

function M.configure_save_on_focus_change()
  if type(lvim.save_on_focus_change) == "table" and lvim.save_on_focus_change.enabled then
    M.enable_save_on_focus_change()
  elseif lvim.save_on_focus_change == true then
    M.enable_save_on_focus_change()
  else
    M.disable_save_on_focus_change()
  end
end

function M.toggle_save_on_focus_change()
  if not M.is_save_on_focus_change_enabled() then
    M.enable_save_on_focus_change()
    vim.notify("Save on focus change enabled", vim.log.levels.INFO)
    return true
  end

  M.disable_save_on_focus_change()
  vim.notify("Save on focus change disabled", vim.log.levels.INFO)
  return false
end

function M.enable_reload_config_on_save()
  -- autocmds require forward slashes (even on windows)
  local pattern = get_config_dir():gsub("\\", "/") .. "/*.lua"

  vim.api.nvim_create_augroup("lvim_reload_config_on_save", { clear = true })
  vim.api.nvim_create_autocmd("BufWritePost", {
    group = "lvim_reload_config_on_save",
    pattern = pattern,
    desc = "Trigger LvimReload on saving config.lua",
    callback = function()
      require("lvim.config"):reload()
    end,
  })
end

function M.disable_reload_config_on_save()
  pcall(vim.api.nvim_clear_autocmds, { group = "lvim_reload_config_on_save" })
end

function M.enable_transparent_mode()
  vim.api.nvim_create_augroup("lvim_transparent_mode", { clear = true })
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = "lvim_transparent_mode",
    pattern = "*",
    callback = function()
      local hl_groups = {
        "Normal",
        "SignColumn",
        "NormalNC",
        "TelescopeBorder",
        "NvimTreeNormal",
        "NvimTreeNormalNC",
        "EndOfBuffer",
        "MsgArea",
      }
      for _, name in ipairs(hl_groups) do
        local hl = vim.api.nvim_get_hl(0, { name = name, link = false })
        hl.bg = nil
        hl.ctermbg = nil
        vim.api.nvim_set_hl(0, name, hl)
      end
    end,
  })
  vim.opt.fillchars:append { eob = " " }
end

function M.disable_transparent_mode()
  pcall(vim.api.nvim_clear_autocmds, { group = "lvim_transparent_mode" })
end

--- Clean autocommand in a group if it exists
--- This is safer than trying to delete the augroup itself
---@param name string the augroup name
function M.clear_augroup(name)
  -- defer the function in case the autocommand is still in-use
  Log:debug("request to clear autocmds  " .. name)
  vim.schedule(function()
    pcall(function()
      vim.api.nvim_clear_autocmds { group = name }
    end)
  end)
end

--- Create autocommand groups based on the passed definitions
--- Also creates the augroup automatically if it doesn't exist
---@param definitions table contains a tuple of event, opts, see `:h nvim_create_autocmd`
function M.define_autocmds(definitions)
  for _, entry in ipairs(definitions) do
    local event = entry[1]
    local opts = entry[2]
    if type(opts.group) == "string" and opts.group ~= "" then
      local exists, _ = pcall(vim.api.nvim_get_autocmds, { group = opts.group })
      if not exists then
        vim.api.nvim_create_augroup(opts.group, {})
      end
    end
    vim.api.nvim_create_autocmd(event, opts)
  end
end

return M
