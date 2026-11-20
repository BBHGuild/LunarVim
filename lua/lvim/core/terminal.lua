local M = {}
local Log = require "lvim.core.log"

M.config = function()
  lvim.builtin["terminal"] = {
    active = true,
    on_config_done = nil,
    -- size can be a number or function which is passed the current terminal
    size = 20,
    open_mapping = [[<c-\>]],
    hide_numbers = true, -- hide the number column in toggleterm buffers
    shade_filetypes = {},
    shade_terminals = true,
    shading_factor = 2, -- the degree by which to darken to terminal colour, default: 1 for dark backgrounds, 3 for light
    start_in_insert = true,
    insert_mappings = true, -- whether or not the open mapping applies in insert mode
    persist_size = false,
    -- direction = 'vertical' | 'horizontal' | 'window' | 'float',
    direction = "float",
    close_on_exit = true, -- close the terminal window when the process exits
    auto_scroll = true, -- automatically scroll to the bottom on terminal output
    shell = nil, -- change the default shell
    -- This field is only relevant if direction is set to 'float'
    float_opts = {
      -- The border key is *almost* the same as 'nvim_win_open'
      -- see :h nvim_win_open for details on borders however
      -- the 'curved' border is a custom border type
      -- not natively supported but implemented in this plugin.
      -- border = 'single' | 'double' | 'shadow' | 'curved' | ... other options supported by win open
      border = "curved",
      -- width = <value>,
      -- height = <value>,
      winblend = 0,
      highlights = {
        border = "Normal",
        background = "Normal",
      },
    },
    winbar = {
      enabled = false,
    },
    -- Add executables on the config.lua
    -- { cmd, keymap, description, direction, size }
    -- lvim.builtin.terminal.execs = {...} to overwrite
    -- lvim.builtin.terminal.execs[#lvim.builtin.terminal.execs+1] = {"gdb", "tg", "GNU Debugger"}
    -- TODO: pls add mappings in which key and refactor this
    execs = {
      { nil, "<M-1>", "Horizontal Terminal", "horizontal", 0.3 },
      { nil, "<M-2>", "Vertical Terminal", "vertical", 0.4 },
      { nil, "<M-3>", "Float Terminal", "float", nil },
    },
  }
end

--- Get current buffer size
---@return {width: number, height: number}
local function get_buf_size()
  local cbuf = vim.api.nvim_get_current_buf()
  local bufinfo = vim.tbl_filter(function(buf)
    return buf.bufnr == cbuf
  end, vim.fn.getwininfo(vim.api.nvim_get_current_win()))[1]
  if bufinfo == nil then
    return { width = -1, height = -1 }
  end
  return { width = bufinfo.width, height = bufinfo.height }
end

--- Get the dynamic terminal size in cells
---@param direction number
---@param size number
---@return integer
local function get_dynamic_terminal_size(direction, size)
  size = size or lvim.builtin.terminal.size
  if direction ~= "float" and tostring(size):find(".", 1, true) then
    size = math.min(size, 1.0)
    local buf_sizes = get_buf_size()
    local buf_size = direction == "horizontal" and buf_sizes.height or buf_sizes.width
    return buf_size * size
  else
    return size
  end
end

M.init = function()
  for i, exec in pairs(lvim.builtin.terminal.execs) do
    local direction = exec[4] or lvim.builtin.terminal.direction

    local opts = {
      cmd = exec[1] or lvim.builtin.terminal.shell or vim.o.shell,
      keymap = exec[2],
      label = exec[3],
      -- NOTE: unable to consistently bind id/count <= 9, see #2146
      count = i + 100,
      direction = direction,
      size = function()
        return get_dynamic_terminal_size(direction, exec[5])
      end,
    }

    M.add_exec(opts)
  end
end

M.setup = function()
  local terminal = require "toggleterm"
  terminal.setup(lvim.builtin.terminal)
  if lvim.builtin.terminal.on_config_done then
    lvim.builtin.terminal.on_config_done(terminal)
  end
end

M.add_exec = function(opts)
  local binary = opts.cmd:match "(%S+)"
  if vim.fn.executable(binary) ~= 1 then
    Log:debug("Skipping configuring executable " .. binary .. ". Please make sure it is installed properly.")
    return
  end

  vim.keymap.set({ "n", "t" }, opts.keymap, function()
    M._exec_toggle { cmd = opts.cmd, count = opts.count, direction = opts.direction, size = opts.size() }
  end, { desc = opts.label, noremap = true, silent = true })
end

M._exec_toggle = function(opts)
  local Terminal = require("toggleterm.terminal").Terminal
  local term = Terminal:new { cmd = opts.cmd, count = opts.count, direction = opts.direction }
  term:toggle(opts.size, opts.direction)
end

---Toggles a log viewer according to log.viewer.layout_config
---@param logfile string the fullpath to the logfile
M.toggle_log_view = function(logfile)
  local log_viewer = lvim.log.viewer.cmd
  if vim.fn.executable(log_viewer) ~= 1 then
    log_viewer = "less +F"
  end
  Log:debug("attempting to open: " .. logfile)
  log_viewer = log_viewer .. " " .. logfile
  local term_opts = vim.tbl_deep_extend("force", lvim.builtin.terminal, {
    cmd = log_viewer,
    open_mapping = lvim.log.viewer.layout_config.open_mapping,
    direction = lvim.log.viewer.layout_config.direction,
    -- TODO: this might not be working as expected
    size = lvim.log.viewer.layout_config.size,
    float_opts = lvim.log.viewer.layout_config.float_opts,
  })

  local Terminal = require("toggleterm.terminal").Terminal
  local log_view = Terminal:new(term_opts)
  log_view:toggle()
end

M.lazygit_toggle = function()
  local Terminal = require("toggleterm.terminal").Terminal
  local lazygit = Terminal:new {
    cmd = "lazygit",
    hidden = true,
    direction = "float",
    float_opts = {
      border = "none",
      width = 100000,
      height = 100000,
      zindex = 200,
    },
    on_open = function(_)
      vim.cmd "startinsert!"
    end,
    on_close = function(_) end,
    count = 99,
  }
  lazygit:toggle()
end

local function terminal_base_key(info)
  return info.custom_name or (info.dir_name .. ":" .. info.shell_name)
end

---Extract clean directory, shell, and custom name metadata for a terminal buffer
---@param bufnr? integer
---@return { bufnr: integer, dir: string, dir_name: string, shell_name: string, custom_name: string? }?
M.get_terminal_info = function(bufnr)
  if not bufnr or bufnr == 0 then
    bufnr = vim.api.nvim_get_current_buf()
  end
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return nil
  end

  local raw_name = vim.api.nvim_buf_get_name(bufnr)
  if vim.bo[bufnr].buftype ~= "terminal" and not raw_name:match "^term://" then
    return nil
  end

  local uv = vim.uv or vim.loop
  local dir
  local ok_pid, pid = pcall(vim.api.nvim_buf_get_var, bufnr, "terminal_job_pid")
  if ok_pid and type(pid) == "number" and pid > 0 and uv and uv.fs_readlink then
    local proc_cwd = uv.fs_readlink("/proc/" .. tostring(pid) .. "/cwd")
    if proc_cwd and proc_cwd ~= "" then
      dir = proc_cwd
    end
  end

  if not dir or dir == "" then
    local parsed_cwd = raw_name:match "^term://(.-)//%d+:"
    if parsed_cwd and parsed_cwd ~= "" then
      if parsed_cwd:sub(1, 1) == "~" then
        parsed_cwd = vim.fn.expand(parsed_cwd)
      end
      dir = parsed_cwd
    end
  end

  if not dir or dir == "" then
    dir = vim.fn.getcwd()
  end

  local clean_dir = dir:gsub("/+$", "")
  local home = (uv and uv.os_homedir and uv.os_homedir()) or vim.fn.expand "~"
  if home then
    home = home:gsub("/+$", "")
  end

  local dir_name
  if clean_dir == "" then
    dir_name = "/"
  elseif home and clean_dir == home then
    dir_name = "~"
  else
    dir_name = vim.fn.fnamemodify(clean_dir, ":t")
  end

  local cmd = raw_name:match "^term://.-//%d+:(.*)$" or lvim.builtin.terminal.shell or vim.o.shell or "sh"
  cmd = cmd:gsub(";#toggleterm#.*$", "")
  cmd = vim.trim(cmd)
  local bin = cmd:match "^%S+" or cmd
  local shell_name = vim.fn.fnamemodify(bin, ":t")
  if shell_name == "" then
    shell_name = "term"
  end

  local ok_custom, custom_name = pcall(vim.api.nvim_buf_get_var, bufnr, "term_custom_name")
  if not ok_custom or type(custom_name) ~= "string" or vim.trim(custom_name) == "" then
    custom_name = nil
  else
    custom_name = vim.trim(custom_name)
  end

  return {
    bufnr = bufnr,
    dir = dir,
    dir_name = dir_name,
    shell_name = shell_name,
    custom_name = custom_name,
  }
end

---Format a clean, deduplicated label for a terminal buffer
---@param bufnr? integer
---@param opts? { picker?: boolean, short?: boolean }
---@return string
M.get_terminal_label = function(bufnr, opts)
  opts = opts or {}
  local info = M.get_terminal_info(bufnr)
  if not info then
    return "[Terminal]"
  end

  local target_key = terminal_base_key(info)
  local dup_index = 1
  local dup_total = 0

  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(b) and vim.bo[b].buflisted then
      local b_info = M.get_terminal_info(b)
      if b_info and terminal_base_key(b_info) == target_key then
        dup_total = dup_total + 1
        if b == info.bufnr then
          dup_index = dup_total
        end
      end
    end
  end

  if info.custom_name then
    local cname = (dup_total > 1 and dup_index > 1) and string.format("%s #%d", info.custom_name, dup_index)
      or info.custom_name
    if opts.picker then
      return string.format("%s  [%s · %s]", cname, info.dir_name, info.shell_name)
    end
    return cname
  end

  if dup_total > 1 and dup_index > 1 then
    return string.format("%s (%s #%d)", info.dir_name, info.shell_name, dup_index)
  end
  return string.format("%s (%s)", info.dir_name, info.shell_name)
end

---Prompt to set or reset a custom name for a terminal buffer
---@param bufnr? integer
---@param new_name? string
---@param on_done? fun(bufnr: integer, custom_name: string?)
M.rename_terminal = function(bufnr, new_name, on_done)
  if not bufnr or bufnr == 0 then
    bufnr = vim.api.nvim_get_current_buf()
  end
  if not M.get_terminal_info(bufnr) then
    local found = nil
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local b = vim.api.nvim_win_get_buf(win)
      if M.get_terminal_info(b) then
        found = b
        break
      end
    end
    if not found then
      vim.notify("Current buffer is not a terminal", vim.log.levels.WARN)
      return
    end
    bufnr = found
  end

  local function apply_name(val)
    if val == nil then
      return
    end
    local trimmed = vim.trim(val)
    vim.b[bufnr].term_custom_name = trimmed ~= "" and trimmed or nil
    pcall(vim.cmd.redrawtabline)
    if on_done then
      pcall(on_done, bufnr, vim.b[bufnr].term_custom_name)
    end
  end

  if new_name ~= nil then
    apply_name(new_name)
    return
  end

  local info = M.get_terminal_info(bufnr)
  local default_val = (info and info.custom_name) or ""
  local prompt = string.format(
    "Terminal name (empty for default '%s (%s)'): ",
    info and info.dir_name or "dir",
    info and info.shell_name or "shell"
  )
  vim.ui.input({ prompt = prompt, default = default_val }, apply_name)
end

local function exit_active_mode()
  local mode = vim.api.nvim_get_mode().mode
  local prefix = mode:sub(1, 1)
  if prefix == "t" or prefix == "i" then
    vim.cmd "stopinsert"
  elseif prefix == "v" or prefix == "V" or prefix == "\22" then
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Esc>", true, false, true), "nx", false)
  end
end

---Exit insert/terminal/visual mode and move focus out of auxiliary/floating windows
M.focus_main_window = function()
  exit_active_mode()
  local cur_win = vim.api.nvim_get_current_win()
  local cur_cfg = vim.api.nvim_win_get_config(cur_win)
  local cur_ft = vim.bo[vim.api.nvim_win_get_buf(cur_win)].filetype
  local aux_ft = { NvimTree = true, trouble = true, lir = true, qf = true, Outline = true }
  if cur_cfg.relative ~= "" or aux_ft[cur_ft] then
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local cfg = vim.api.nvim_win_get_config(win)
      local buf = vim.api.nvim_win_get_buf(win)
      local ft = vim.bo[buf].filetype
      if cfg.relative == "" and not aux_ft[ft] then
        vim.api.nvim_set_current_win(win)
        break
      end
    end
  end
end

---Open the Telescope buffer/tab picker from an active editing window
M.open_buffer_picker = function()
  M.focus_main_window()
  require("telescope.builtin").buffers()
end

---Toggle NvimTree file explorer from any mode
M.toggle_explorer = function()
  exit_active_mode()
  vim.cmd "NvimTreeToggle"
end

---Open Telescope project file finder from an active editing window
M.find_files = function()
  M.focus_main_window()
  require("lvim.core.telescope.custom-finders").find_project_files()
end

---Open Telescope live grep from an active editing window
M.live_grep = function()
  M.focus_main_window()
  require("telescope.builtin").live_grep()
end

---Toggle Lazygit floating terminal from any mode
M.toggle_lazygit = function()
  exit_active_mode()
  M.lazygit_toggle()
end

---Open Telescope recent files picker from an active editing window
M.recent_files = function()
  M.focus_main_window()
  require("telescope.builtin").oldfiles()
end

---Toggle between Terminal typing mode and Terminal-Normal (buffer) mode
M.toggle_terminal_normal_mode = function()
  if vim.bo.buftype ~= "terminal" then
    return
  end
  local mode = vim.api.nvim_get_mode().mode
  if mode:sub(1, 1) == "t" then
    vim.cmd "stopinsert"
  else
    vim.cmd "startinsert"
  end
end

---Open the Space Which-Key leader menu from any mode (e.g. inside terminal)
M.open_leader_menu = function()
  exit_active_mode()
  pcall(function()
    require("which-key").show(" ", { mode = "n", auto = true })
  end)
end

return M
