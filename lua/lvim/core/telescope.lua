local M = {}

---@alias telescope_themes
---| "cursor"   # see `telescope.themes.get_cursor()`
---| "dropdown" # see `telescope.themes.get_dropdown()`
---| "ivy"      # see `telescope.themes.get_ivy()`
---| "center"   # retain the default telescope theme

local function paste_prompt()
  local text = vim.fn.getreg "+"
  if not text or text == "" then
    text = vim.fn.getreg '"'
  end
  text = vim.trim((text or ""):gsub("[\r\n]+", " "))
  if text ~= "" then
    vim.api.nvim_put({ text }, "c", false, true)
  end
end

local function format_terminal_ordinal(bufnr, label)
  return string.format("%d : %s term terminal", bufnr, label)
end

local function rename_selected_terminal(prompt_bufnr)
  local action_state = require "telescope.actions.state"
  local selection = action_state.get_selected_entry()
  if not selection or not selection.bufnr or not vim.api.nvim_buf_is_valid(selection.bufnr) then
    vim.notify("Selected buffer is not a terminal", vim.log.levels.WARN)
    return
  end

  local term_core = require "lvim.core.terminal"
  local info = term_core.get_terminal_info(selection.bufnr)
  if not info then
    vim.notify("Selected buffer is not a terminal", vim.log.levels.WARN)
    return
  end

  local sentinel = "__LVIM_TERM_RENAME_CANCEL__"
  local prompt = string.format("Rename terminal (empty for '%s (%s)'): ", info.dir_name, info.shell_name)
  vim.fn.inputsave()
  local ok, new_name = pcall(vim.fn.input, {
    prompt = prompt,
    default = info.custom_name or "",
    cancelreturn = sentinel,
  })
  vim.fn.inputrestore()
  if not ok or new_name == nil or new_name == sentinel then
    return
  end

  term_core.rename_terminal(selection.bufnr, new_name, function()
    local picker = action_state.get_current_picker(prompt_bufnr)
    if picker and picker.finder and picker.finder.results then
      for _, item in ipairs(picker.finder.results) do
        if item.bufnr and term_core.get_terminal_info(item.bufnr) then
          local lbl = term_core.get_terminal_label(item.bufnr, { picker = true })
          item.value = lbl
          item.filename = lbl
          item.ordinal = format_terminal_ordinal(item.bufnr, lbl)
        end
      end
      picker:refresh(nil, { reset_prompt = false })
    end
  end)
end

local bufferline_pos_cache = nil

local function get_bufferline_positions()
  if bufferline_pos_cache ~= nil then
    return bufferline_pos_cache
  end
  local pos = {}
  local ok, bl = pcall(require, "bufferline")
  if ok and bl.get_elements then
    local ok_el, res = pcall(bl.get_elements)
    if ok_el and res and res.elements then
      for idx, elem in ipairs(res.elements) do
        if elem.id then
          pos[elem.id] = idx
        end
      end
    end
  end
  bufferline_pos_cache = pos
  vim.schedule(function()
    bufferline_pos_cache = nil
  end)
  return pos
end

local function sort_buffers_by_bufferline(a, b)
  local pos = get_bufferline_positions()
  local pa, pb = pos[a], pos[b]
  if pa and pb then
    return pa < pb
  elseif pa then
    return true
  elseif pb then
    return false
  end
  return a < b
end

local function make_bottom_layout(width_ratio, no_preview_height_ratio)
  return {
    anchor = "S",
    width = function(_, max_columns, _)
      return width_ratio >= 1 and max_columns or math.floor(max_columns * width_ratio)
    end,
    height = function(self, _, max_lines)
      if self.previewer then
        return math.floor(max_lines * 0.45)
      end
      return no_preview_height_ratio >= 1 and max_lines or math.floor(max_lines * no_preview_height_ratio)
    end,
  }
end

function M.config()
  local actions = require("lvim.utils.modules").require_on_exported_call "telescope.actions"
  local action_layout = require("lvim.utils.modules").require_on_exported_call "telescope.actions.layout"
  local file_picker_layout = make_bottom_layout(0.92, 0.85)
  local buffer_picker_layout = make_bottom_layout(1.0, 1.0)
  local function send_to_qflist(...)
    actions.smart_send_to_qflist(...)
    actions.open_qflist(...)
  end
  lvim.builtin.telescope = {
    ---@usage disable telescope completely [not recommended]
    active = true,
    on_config_done = nil,
    theme = "dropdown", ---@type telescope_themes
    defaults = {
      prompt_prefix = lvim.icons.ui.Telescope .. " ",
      selection_caret = lvim.icons.ui.Forward .. " ",
      entry_prefix = "  ",
      initial_mode = "insert",
      selection_strategy = "reset",
      sorting_strategy = nil,
      layout_strategy = nil,
      layout_config = {},
      vimgrep_arguments = {
        "rg",
        "--color=never",
        "--no-heading",
        "--with-filename",
        "--line-number",
        "--column",
        "--smart-case",
        "--hidden",
        "--glob=!.git/",
      },
      ---@usage Mappings are fully customizable. Many familiar mapping patterns are setup as defaults.
      mappings = {
        i = {
          ["<C-n>"] = actions.move_selection_next,
          ["<C-p>"] = actions.move_selection_previous,
          ["<Tab>"] = actions.move_selection_next,
          ["<S-Tab>"] = actions.move_selection_previous,
          ["<C-Tab>"] = actions.move_selection_next,
          ["<C-S-Tab>"] = actions.move_selection_previous,
          ["<C-c>"] = actions.close,
          ["<C-j>"] = actions.cycle_history_next,
          ["<C-k>"] = actions.cycle_history_prev,
          ["<C-q>"] = send_to_qflist,
          ["<C-v>"] = paste_prompt,
          ["<C-S-v>"] = paste_prompt,
          ["<M-p>"] = action_layout.toggle_preview,
          ["<CR>"] = actions.select_default,
        },
        n = {
          ["<C-n>"] = actions.move_selection_next,
          ["<C-p>"] = actions.move_selection_previous,
          ["<Tab>"] = actions.move_selection_next,
          ["<S-Tab>"] = actions.move_selection_previous,
          ["<C-Tab>"] = actions.move_selection_next,
          ["<C-S-Tab>"] = actions.move_selection_previous,
          ["<M-p>"] = action_layout.toggle_preview,
          ["<C-q>"] = send_to_qflist,
        },
      },
      file_ignore_patterns = {},
      path_display = { "smart" },
      winblend = 0,
      border = {},
      borderchars = nil,
      color_devicons = true,
      set_env = { ["COLORTERM"] = "truecolor" }, -- default = nil,
    },
    pickers = {
      find_files = {
        hidden = true,
        layout_config = file_picker_layout,
      },
      live_grep = {
        --@usage don't include the filename in the search results
        only_sort_text = true,
      },
      grep_string = {
        only_sort_text = true,
      },
      buffers = {
        initial_mode = "normal",
        sort_buffers = sort_buffers_by_bufferline,
        layout_config = buffer_picker_layout,
        mappings = {
          i = {
            ["<C-d>"] = actions.delete_buffer,
            ["<C-r>"] = rename_selected_terminal,
          },
          n = {
            ["dd"] = actions.delete_buffer,
            ["<BS>"] = actions.delete_buffer,
            ["r"] = rename_selected_terminal,
            ["<C-r>"] = rename_selected_terminal,
          },
        },
      },
      git_files = {
        show_untracked = true,
        layout_config = file_picker_layout,
      },
      oldfiles = {
        layout_config = file_picker_layout,
      },
      colorscheme = {
        enable_preview = true,
      },
    },
    extensions = {
      fzf = {
        fuzzy = true, -- false will only do exact matching
        override_generic_sorter = true, -- override the generic sorter
        override_file_sorter = true, -- override the file sorter
        case_mode = "smart_case", -- or "ignore_case" or "respect_case"
      },
    },
  }
end

function M.setup()
  local telescope = require "telescope"

  local setup_opts = vim.tbl_extend("force", {}, lvim.builtin.telescope)
  local theme = require("telescope.themes")["get_" .. (setup_opts.theme or "")]
  if theme then
    setup_opts.defaults = theme(setup_opts.defaults)
  end

  telescope.setup(setup_opts)

  -- Format terminal and file buffers cleanly in Telescope buffers picker (reload-safe)
  local make_entry = require "telescope.make_entry"
  make_entry._lvim_orig_gen_from_buffer = make_entry._lvim_orig_gen_from_buffer or make_entry.gen_from_buffer
  local orig_gen_from_buffer = make_entry._lvim_orig_gen_from_buffer
  local entry_display = require "telescope.pickers.entry_display"
  local utils = require "telescope.utils"
  local strings = require "plenary.strings"

  make_entry.gen_from_buffer = function(opts)
    opts = opts or {}
    local orig_maker = orig_gen_from_buffer(opts)
    local disable_devicons = opts.disable_devicons
    local icon_width = 0
    if not disable_devicons then
      local icon, _ = utils.get_devicons("fname", disable_devicons)
      icon_width = strings.strdisplaywidth(icon)
    end
    local displayer = entry_display.create {
      separator = " ",
      items = {
        { width = opts.bufnr_width or 2 },
        { width = 4 },
        { width = icon_width },
        { remaining = true },
      },
    }
    local term_icon, term_hl = utils.get_devicons("terminal.zsh", disable_devicons)
    local term_core = require "lvim.core.terminal"

    return function(entry)
      local res = orig_maker(entry)
      if not res then
        return nil
      end
      if term_core.get_terminal_info(res.bufnr) then
        local label = term_core.get_terminal_label(res.bufnr, { picker = true })
        res.value = label
        res.filename = label
        res.ordinal = format_terminal_ordinal(res.bufnr, label)
        res.display = function(e)
          return displayer {
            { e.bufnr, "TelescopeResultsNumber" },
            { e.indicator, "TelescopeResultsComment" },
            { term_icon, term_hl or "TelescopeResultsConstant" },
            { e.value, "TelescopeResultsFunction" },
          }
        end
      elseif type(res.path) == "string" and res.path ~= "" and not res.path:match "^%a+://" then
        local normalized = res.path:gsub("[/\\]+$", "")
        local parent = vim.fn.fnamemodify(normalized, ":h:t")
        local tail = vim.fn.fnamemodify(normalized, ":t")
        if parent ~= "" and parent ~= "." and parent ~= "/" and tail ~= "" then
          local short_path = parent .. "/" .. tail
          local icon, hl_group = utils.get_devicons(tail, disable_devicons)
          local parent_hl = { { { 0, #parent + 1 }, "TelescopeResultsComment" } }
          local function parent_hl_fn()
            return parent_hl
          end
          res.display = function(e)
            return displayer {
              { e.bufnr, "TelescopeResultsNumber" },
              { e.indicator, "TelescopeResultsComment" },
              { icon, hl_group },
              { short_path .. ":" .. e.lnum, parent_hl_fn },
            }
          end
        end
      end
      return res
    end
  end

  -- Collapse newlines when pasting into TelescopePrompt (respects streaming phases, reload-safe)
  if vim.paste then
    vim._lvim_orig_paste = vim._lvim_orig_paste or vim.paste
    local orig_paste = vim._lvim_orig_paste
    vim.paste = function(lines, phase)
      if vim.bo.filetype == "TelescopePrompt" and type(lines) == "table" then
        if phase == -1 then
          local joined = vim.trim(table.concat(lines, " "))
          if joined == "" then
            return true
          end
          lines = { joined }
        else
          lines = { table.concat(lines, " ") }
        end
      end
      return orig_paste(lines, phase)
    end
  end

  if lvim.builtin.project.active then
    pcall(function()
      require("telescope").load_extension "projects"
    end)
  end

  if lvim.builtin.telescope.on_config_done then
    lvim.builtin.telescope.on_config_done(telescope)
  end

  if lvim.builtin.telescope.extensions and lvim.builtin.telescope.extensions.fzf then
    pcall(function()
      require("telescope").load_extension "fzf"
    end)
  end
end

return M
