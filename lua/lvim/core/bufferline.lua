local M = {}

local function is_ft(b, ft)
  return vim.bo[b].filetype == ft
end

local DIAGNOSTIC_LEVELS = {
  { key = "error", icon = "Error" },
  { key = "warning", icon = "Warning" },
  { key = "info", icon = "Information" },
}

local function diagnostics_indicator(num, _, diagnostics, _)
  if not lvim.use_icons then
    return "(" .. num .. ")"
  end
  local result = {}
  local icons = lvim.icons.diagnostics
  for _, level in ipairs(DIAGNOSTIC_LEVELS) do
    local count = diagnostics[level.key]
    if count and count > 0 then
      result[#result + 1] = icons[level.icon] .. " " .. count
    end
  end
  return table.concat(result, " ")
end

local function custom_filter(buf, buf_nums)
  local last_tab = vim.fn.tabpagenr "$"
  if last_tab == 1 then
    return true
  end
  local has_log = false
  for _, b in ipairs(buf_nums or {}) do
    if is_ft(b, "log") then
      has_log = true
      break
    end
  end
  if not has_log then
    return true
  end
  local tab_num = vim.fn.tabpagenr()
  local is_log = is_ft(buf, "log")
  -- only show log buffers in secondary tabs
  return (tab_num == last_tab and is_log) or (tab_num ~= last_tab and not is_log)
end

M.config = function()
  lvim.builtin.bufferline = {
    active = true,
    on_config_done = nil,
    keymap = {
      normal_mode = {},
    },
    highlights = {
      background = {
        italic = false,
      },
      buffer_selected = {
        bold = true,
        italic = false,
      },
    },
    options = {
      themable = true, -- whether or not bufferline highlights can be overridden externally
      get_element_icon = nil,
      show_duplicate_prefix = true,
      duplicates_across_groups = true,
      auto_toggle_bufferline = true,
      move_wraps_at_ends = false,
      groups = { items = {}, options = { toggle_hidden_on_enter = true } },
      mode = "buffers", -- set to "tabs" to only show tabpages instead
      numbers = "none", -- can be "none" | "ordinal" | "buffer_id" | "both" | function
      close_command = function(bufnr) -- can be a string | function, see "Mouse actions"
        M.buf_kill("bd", bufnr, false)
      end,
      right_mouse_command = "vert sbuffer %d", -- can be a string | function, see "Mouse actions"
      left_mouse_command = "buffer %d", -- can be a string | function, see "Mouse actions"
      middle_mouse_command = nil, -- can be a string | function, see "Mouse actions"
      indicator = {
        icon = "▌", -- thick half-block bar to mark the active buffer tab
        style = "icon", -- can also be 'underline'|'none',
      },
      buffer_close_icon = lvim.icons.ui.Close,
      modified_icon = lvim.icons.ui.Circle,
      close_icon = lvim.icons.ui.BoldClose,
      left_trunc_marker = lvim.icons.ui.ArrowCircleLeft,
      right_trunc_marker = lvim.icons.ui.ArrowCircleRight,
      --- name_formatter can be used to change the buffer's label in the bufferline.
      --- Please note some names can/will break the
      --- bufferline so use this at your discretion knowing that it has
      --- some limitations that will *NOT* be fixed.
      name_formatter = function(buf) -- buf contains a "name", "path" and "bufnr"
        if buf.bufnr and vim.api.nvim_buf_is_valid(buf.bufnr) then
          if vim.bo[buf.bufnr].buftype == "terminal" or (buf.path and buf.path:match "^term://") then
            return require("lvim.core.terminal").get_terminal_label(buf.bufnr)
          end
        end
        -- remove extension from markdown files for example
        if buf.name:match "%.md$" then
          return vim.fn.fnamemodify(buf.name, ":t:r")
        end
      end,
      max_name_length = 24,
      max_prefix_length = 15, -- prefix used when a buffer is de-duplicated
      truncate_names = true, -- whether or not tab names should be truncated
      tab_size = 20,
      diagnostics = "nvim_lsp",
      diagnostics_update_in_insert = false,
      diagnostics_indicator = diagnostics_indicator,
      -- NOTE: this will be called a lot so don't do any heavy processing here
      custom_filter = custom_filter,
      offsets = {
        {
          filetype = "undotree",
          text = "Undotree",
          highlight = "PanelHeading",
          separator = true,
        },
        {
          filetype = "NvimTree",
          text = "Explorer",
          highlight = "PanelHeading",
          separator = true,
        },
        {
          filetype = "DiffviewFiles",
          text = "Diff View",
          highlight = "PanelHeading",
          separator = true,
        },
        {
          filetype = "flutterToolsOutline",
          text = "Flutter Outline",
          highlight = "PanelHeading",
          separator = true,
        },
        {
          filetype = "lazy",
          text = "Lazy",
          highlight = "PanelHeading",
          separator = true,
        },
      },
      color_icons = true, -- whether or not to add the filetype icon highlights
      show_buffer_icons = lvim.use_icons, -- disable filetype icons for buffers
      show_buffer_close_icons = lvim.use_icons,
      show_close_icon = false,
      show_tab_indicators = true,
      persist_buffer_sort = true, -- whether or not custom sorted buffers should persist
      -- can also be a table containing 2 custom separators
      -- [focused and unfocused]. eg: { '|', '|' }
      separator_style = "thin",
      enforce_regular_tabs = false,
      always_show_bufferline = true,
      hover = {
        enabled = false, -- requires nvim 0.8+
        delay = 200,
        reveal = { "close" },
      },
      sort_by = "id",
      debug = { logging = false },
    },
  }
end

---Keep bufferline's internal buffer_selected spec aligned with the active theme's
---BufferLineBufferSelected group so dynamically generated devicon highlights match
---the active tab's background and underline across theme loads and dark/light toggles.
function M.sync_selected_icon_highlights()
  pcall(function()
    local bl_cfg = require "bufferline.config"
    local bl_hl = require "bufferline.highlights"
    local sel = vim.api.nvim_get_hl(0, { name = "BufferLineBufferSelected", link = false })
    if not sel or vim.tbl_isempty(sel) then
      return
    end
    local target = bl_cfg.highlights and bl_cfg.highlights.buffer_selected
    if not target then
      return
    end
    if type(sel.bg) == "number" then
      target.bg = string.format("#%06x", sel.bg)
    end
    if sel.underline ~= nil then
      target.underline = sel.underline
    end
    if type(sel.sp) == "number" then
      target.sp = string.format("#%06x", sel.sp)
    end
    bl_hl.reset_icon_hl_cache()
  end)
end

M.setup = function()
  require("lvim.keymappings").load(lvim.builtin.bufferline.keymap)

  local status_ok, bufferline = pcall(require, "bufferline")
  if not status_ok then
    return
  end

  -- can't be set in settings.lua because default tabline would flash before bufferline is loaded
  vim.opt.showtabline = 2

  bufferline.setup {
    options = lvim.builtin.bufferline.options,
    highlights = lvim.builtin.bufferline.highlights,
  }

  M.sync_selected_icon_highlights()
  local sync_group = vim.api.nvim_create_augroup("LvimBufferLineSelectedSync", { clear = true })
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = sync_group,
    callback = M.sync_selected_icon_highlights,
  })

  if lvim.builtin.bufferline.on_config_done then
    lvim.builtin.bufferline.on_config_done()
  end
end

-- Common kill function for bdelete and bwipeout
-- credits: based on bbye and nvim-bufdel
---@param kill_command? string defaults to "bd"
---@param bufnr? number defaults to the current buffer
---@param force? boolean defaults to false
function M.buf_kill(kill_command, bufnr, force)
  kill_command = kill_command or "bd"

  local bo = vim.bo
  local api = vim.api
  local fmt = string.format
  local fn = vim.fn

  if bufnr == 0 or bufnr == nil then
    bufnr = api.nvim_get_current_buf()
  end

  if not api.nvim_buf_is_valid(bufnr) then
    return
  end

  local bufname = api.nvim_buf_get_name(bufnr)
  local display_name = bufname ~= "" and bufname or "[No Name]"

  if not force then
    if bo[bufnr].buftype == "terminal" then
      force = true
    elseif bo[bufnr].modified then
      local choice = fn.confirm(fmt([[Save changes to "%s"?]], display_name), "&Yes\n&No\n&Cancel")
      if choice == 1 then
        if bufname == "" then
          vim.notify("Buffer has no file name; save aborted", vim.log.levels.WARN)
          return
        end
        local ok, err = pcall(api.nvim_buf_call, bufnr, function()
          vim.cmd "w"
        end)
        if not ok then
          vim.notify("Failed to save buffer: " .. tostring(err), vim.log.levels.ERROR)
          return
        end
      elseif choice == 2 then
        force = true
      else
        return
      end
    end
  end

  -- Get list of windows IDs with the buffer to close
  local windows = vim.tbl_filter(function(win)
    return api.nvim_win_get_buf(win) == bufnr
  end, api.nvim_list_wins())

  local prev_disable_autosave
  if force then
    kill_command = kill_command .. "!"
    prev_disable_autosave = vim.b[bufnr].lvim_disable_save_on_focus_change
    vim.b[bufnr].lvim_disable_save_on_focus_change = true
  end

  -- Get list of active buffers
  local buffers = vim.tbl_filter(function(buf)
    return api.nvim_buf_is_valid(buf) and bo[buf].buflisted
  end, api.nvim_list_bufs())

  -- If there is only one buffer (which has to be the current one), vim will
  -- create a new buffer on :bd.
  -- For more than one buffer, pick the previous buffer (wrapping around if necessary)
  if #buffers > 1 and #windows > 0 then
    for i, v in ipairs(buffers) do
      if v == bufnr then
        local prev_buf_idx = i == 1 and #buffers or (i - 1)
        local prev_buffer = buffers[prev_buf_idx]
        for _, win in ipairs(windows) do
          api.nvim_win_set_buf(win, prev_buffer)
        end
        break
      end
    end
  end

  -- Check if buffer still exists, to ensure the target buffer wasn't killed
  -- due to options like bufhidden=wipe.
  if api.nvim_buf_is_valid(bufnr) and bo[bufnr].buflisted then
    local ok, err = pcall(vim.cmd, fmt("%s %d", kill_command, bufnr))
    if not ok then
      if force and api.nvim_buf_is_valid(bufnr) then
        vim.b[bufnr].lvim_disable_save_on_focus_change = prev_disable_autosave
      end
      vim.notify("Failed to close buffer: " .. tostring(err), vim.log.levels.WARN)
    end
  end
end

return M
