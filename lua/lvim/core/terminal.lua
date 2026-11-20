local M = {}
local Log = require "lvim.core.log"

local uv = vim.uv or vim.loop
local LABEL_CACHE_TTL_NS = 500 * 1e6

local function strip_trailing_sep(path)
  return (path:gsub("[/\\]+$", ""))
end

local function path_tail(path)
  local clean = strip_trailing_sep(path)
  if clean == "" then
    return ""
  end
  return clean:match "[^/\\]+$" or clean
end

local HOME_DIR = (function()
  local home = (uv and uv.os_homedir and uv.os_homedir()) or vim.fn.expand "~"
  return home and strip_trailing_sep(home) or nil
end)()

local label_snapshot = nil
local log_counts = {}
local next_log_count = 200

M.invalidate_terminal_cache = function()
  label_snapshot = nil
end

local cache_augroup = vim.api.nvim_create_augroup("LvimTerminalLabelCache", { clear = true })
vim.api.nvim_create_autocmd({ "TermOpen", "TermClose", "BufDelete", "BufWipeout", "BufFilePost" }, {
  group = cache_augroup,
  callback = M.invalidate_terminal_cache,
})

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

--- Get the dynamic terminal size in cells
---@param direction string
---@param size number?
---@return integer
local function get_dynamic_terminal_size(direction, size)
  size = size or lvim.builtin.terminal.size
  if direction ~= "float" and type(size) == "number" and size > 0 and size <= 1 then
    local win_size = direction == "horizontal" and vim.api.nvim_win_get_height(0) or vim.api.nvim_win_get_width(0)
    return math.max(1, math.floor(win_size * size))
  end
  return size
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
---@param logfile string? the fullpath to the logfile
M.toggle_log_view = function(logfile)
  if not logfile or logfile == "" then
    local env_log = vim.env.NVIM_LOG_FILE
    logfile = (env_log and env_log ~= "") and env_log or vim.fs.joinpath(vim.fn.stdpath "log", "log")
  end
  if not logfile or logfile == "" then
    vim.notify("Log file path is not set", vim.log.levels.WARN)
    return
  end

  local log_viewer = lvim.log.viewer.cmd
  local viewer_bin = type(log_viewer) == "string" and log_viewer:match "%S+" or ""
  if viewer_bin == "" or vim.fn.executable(viewer_bin) ~= 1 then
    log_viewer = "less +F"
  end
  Log:debug("attempting to open: " .. logfile)

  local count = log_counts[logfile]
  if not count then
    count = next_log_count
    next_log_count = next_log_count + 1
    log_counts[logfile] = count
  end

  local layout = lvim.log.viewer.layout_config or {}
  local term_opts = {
    cmd = log_viewer .. " " .. vim.fn.shellescape(logfile),
    direction = layout.direction or lvim.builtin.terminal.direction,
    size = layout.size,
    float_opts = layout.float_opts,
    close_on_exit = true,
    hidden = true,
    count = count,
  }

  local Terminal = require("toggleterm.terminal").Terminal
  local log_view = Terminal:new(term_opts)
  log_view:toggle(layout.size, term_opts.direction)
end

M.lazygit_toggle = function()
  if vim.fn.executable "lazygit" ~= 1 then
    vim.notify("lazygit is not installed", vim.log.levels.WARN)
    return
  end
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
    count = 99,
  }
  lazygit:toggle()
end

local function terminal_base_key(info)
  return info.custom_name or (info.dir_name .. ":" .. info.shell_name)
end

local function is_terminal_buf(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return false, ""
  end
  local raw_name = vim.api.nvim_buf_get_name(bufnr)
  if vim.bo[bufnr].buftype ~= "terminal" and not raw_name:match "^term://" then
    return false, raw_name
  end
  return true, raw_name
end

local function compute_terminal_info(bufnr)
  local is_term, raw_name = is_terminal_buf(bufnr)
  if not is_term then
    return nil
  end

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

  local clean_dir = strip_trailing_sep(dir)
  local dir_name
  if clean_dir == "" then
    dir_name = "/"
  elseif HOME_DIR and clean_dir == HOME_DIR then
    dir_name = "~"
  else
    dir_name = path_tail(clean_dir)
  end

  local default_shell = (lvim and lvim.builtin and lvim.builtin.terminal and lvim.builtin.terminal.shell)
    or vim.o.shell
    or "sh"
  local cmd = raw_name:match "^term://.-//%d+:(.*)$" or default_shell
  cmd = vim.trim((cmd:gsub(";#toggleterm#.*$", "")))
  local bin = cmd:match "^%S+" or cmd
  local shell_name = path_tail(bin)
  if shell_name == "" then
    shell_name = "term"
  end

  local ok_custom, custom_name = pcall(vim.api.nvim_buf_get_var, bufnr, "term_custom_name")
  if not ok_custom or type(custom_name) ~= "string" then
    custom_name = nil
  else
    custom_name = vim.trim(custom_name)
    if custom_name == "" then
      custom_name = nil
    end
  end

  return {
    bufnr = bufnr,
    dir = dir,
    dir_name = dir_name,
    shell_name = shell_name,
    custom_name = custom_name,
  }
end

local function get_terminal_snapshot()
  local now = uv and uv.hrtime and uv.hrtime() or 0
  if label_snapshot and now > 0 and (now - label_snapshot.timestamp) < LABEL_CACHE_TTL_NS then
    return label_snapshot
  end

  local infos = {}
  local counts = {}
  local order = {}
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    local info = compute_terminal_info(b)
    if info then
      infos[b] = info
      local bucket = (vim.bo[b].buflisted and "L:" or "U:") .. terminal_base_key(info)
      local idx = (counts[bucket] or 0) + 1
      counts[bucket] = idx
      order[#order + 1] = { bufnr = b, info = info, bucket = bucket, index = idx }
    end
  end

  local labels = {}
  for _, item in ipairs(order) do
    local info = item.info
    local total = counts[item.bucket]
    local idx = item.index
    local suffix = (total > 1 and idx > 1) and (" #" .. idx) or ""
    if info.custom_name then
      local cname = info.custom_name .. suffix
      labels[item.bufnr] = {
        default = cname,
        picker = string.format("%s  [%s · %s]", cname, info.dir_name, info.shell_name),
      }
    else
      local lbl = string.format("%s (%s%s)", info.dir_name, info.shell_name, suffix)
      labels[item.bufnr] = {
        default = lbl,
        picker = lbl,
      }
    end
  end

  label_snapshot = {
    timestamp = now,
    infos = infos,
    labels = labels,
  }
  return label_snapshot
end

---Extract clean directory, shell, and custom name metadata for a terminal buffer
---@param bufnr? integer
---@return { bufnr: integer, dir: string, dir_name: string, shell_name: string, custom_name: string? }?
M.get_terminal_info = function(bufnr)
  if not bufnr or bufnr == 0 then
    bufnr = vim.api.nvim_get_current_buf()
  end
  if not is_terminal_buf(bufnr) then
    return nil
  end
  local snap = get_terminal_snapshot()
  if not snap.infos[bufnr] then
    M.invalidate_terminal_cache()
    snap = get_terminal_snapshot()
  end
  return snap.infos[bufnr]
end

---Format a clean, deduplicated label for a terminal buffer
---@param bufnr? integer
---@param opts? { picker?: boolean }
---@return string
M.get_terminal_label = function(bufnr, opts)
  if not bufnr or bufnr == 0 then
    bufnr = vim.api.nvim_get_current_buf()
  end
  if not is_terminal_buf(bufnr) then
    return "[Terminal]"
  end

  local snap = get_terminal_snapshot()
  local entry = snap.labels[bufnr]
  if not entry then
    M.invalidate_terminal_cache()
    entry = get_terminal_snapshot().labels[bufnr]
  end
  if not entry then
    return "[Terminal]"
  end
  return (opts and opts.picker) and entry.picker or entry.default
end

---Prompt to set or reset a custom name for a terminal buffer
---@param bufnr? integer
---@param new_name? string
---@param on_done? fun(bufnr: integer, custom_name: string?)
M.rename_terminal = function(bufnr, new_name, on_done)
  local explicit = bufnr ~= nil and bufnr ~= 0
  if not explicit then
    bufnr = vim.api.nvim_get_current_buf()
  end

  local info = M.get_terminal_info(bufnr)
  if not info then
    if not explicit then
      for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        local b = vim.api.nvim_win_get_buf(win)
        local win_info = M.get_terminal_info(b)
        if win_info then
          bufnr = b
          info = win_info
          break
        end
      end
    end
    if not info then
      local msg = explicit and "Buffer is not a terminal" or "Current buffer is not a terminal"
      vim.notify(msg, vim.log.levels.WARN)
      return
    end
  end

  local function apply_name(val)
    if val == nil or not vim.api.nvim_buf_is_valid(bufnr) then
      return
    end
    local trimmed = vim.trim(val)
    vim.b[bufnr].term_custom_name = trimmed ~= "" and trimmed or nil
    M.invalidate_terminal_cache()
    pcall(vim.cmd.redrawtabline)
    if on_done then
      pcall(on_done, bufnr, vim.b[bufnr].term_custom_name)
    end
  end

  if new_name ~= nil then
    apply_name(new_name)
    return
  end

  local default_val = info.custom_name or ""
  local prompt = string.format(
    "Terminal name (empty for default '%s (%s)'): ",
    info.dir_name or "dir",
    info.shell_name or "shell"
  )
  vim.ui.input({ prompt = prompt, default = default_val }, apply_name)
end

local navigation = require "lvim.core.navigation"

-- Backward-compatible aliases for user configs calling navigation helpers on lvim.core.terminal
M.focus_main_window = navigation.focus_main_window
M.open_buffer_picker = navigation.open_buffer_picker
M.toggle_explorer = navigation.toggle_explorer
M.find_files = navigation.find_files
M.live_grep = navigation.live_grep
M.toggle_lazygit = navigation.toggle_lazygit
M.recent_files = navigation.recent_files
M.toggle_terminal_normal_mode = navigation.toggle_terminal_normal_mode
M.open_leader_menu = navigation.open_leader_menu

return M
