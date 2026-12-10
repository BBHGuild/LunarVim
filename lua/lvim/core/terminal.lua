local M = {}
local Log = require "lvim.core.log"

local uv = vim.uv or vim.loop
local LABEL_CACHE_TTL_NS = 500 * 1e6

local function strip_trailing_sep(path)
  if path == "/" or path:match "^%a:[/\\]$" then
    return path
  end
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
local lazygit_state = {
  term = nil,
  dir = nil,
  origin_win = nil,
  origin_buf = nil,
  origin_was_term_insert = false,
}

M.invalidate_terminal_cache = function()
  label_snapshot = nil
end

local cache_augroup = vim.api.nvim_create_augroup("LvimTerminalLabelCache", { clear = true })
vim.api.nvim_create_autocmd({ "TermOpen", "TermClose", "BufDelete", "BufWipeout", "BufFilePost" }, {
  group = cache_augroup,
  callback = M.invalidate_terminal_cache,
})

local DEFAULT_TERMINAL_NUMBERWIDTH = 6

local function is_regular_terminal(win, bufnr, force_terminal)
  if not vim.api.nvim_win_is_valid(win) or not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end
  if not force_terminal and vim.bo[bufnr].buftype ~= "terminal" then
    return false
  end
  if vim.bo[bufnr].filetype == "toggleterm" then
    return false
  end
  if vim.api.nvim_win_get_config(win).relative ~= "" then
    return false
  end
  return true
end

---Apply clean buffer-scoped window-local options to a terminal window.
---Regular listed terminals get fixed-width absolute line numbers (default width 6,
---covering Neovim's scrollback without column-width SIGWINCH) while toggleterm/floating
---terminals (e.g. LazyGit) remain numberless. Uses `vim.wo[win][0]` (local scope) so
---switching the same window back to a file buffer preserves its file options.
---@param win? integer
---@param bufnr? integer
---@param opts? { force_terminal?: boolean }
M.apply_terminal_win_opts = function(win, bufnr, opts)
  win = (win and win ~= 0) and win or vim.api.nvim_get_current_win()
  if not vim.api.nvim_win_is_valid(win) then
    return
  end
  bufnr = (bufnr and bufnr ~= 0) and bufnr or vim.api.nvim_win_get_buf(win)
  local force_terminal = opts and opts.force_terminal == true
  if not vim.api.nvim_buf_is_valid(bufnr) or (not force_terminal and vim.bo[bufnr].buftype ~= "terminal") then
    return
  end
  if vim.api.nvim_win_get_buf(win) ~= bufnr then
    return
  end

  local cfg = (lvim and lvim.builtin and lvim.builtin.terminal) or {}
  local regular = is_regular_terminal(win, bufnr, force_terminal)
  local show_numbers
  if regular then
    show_numbers = cfg.line_numbers ~= false
  else
    if cfg.hide_numbers == false then
      return
    end
    show_numbers = false
  end
  local num_width = (type(cfg.numberwidth) == "number" and cfg.numberwidth >= 1)
      and math.floor(cfg.numberwidth)
    or DEFAULT_TERMINAL_NUMBERWIDTH

  local ok = pcall(function()
    local wo = vim.wo[win][0]
    wo.number = show_numbers
    wo.relativenumber = false
    if show_numbers then
      wo.numberwidth = num_width
    end
    wo.signcolumn = "no"
    wo.foldcolumn = "0"
    wo.list = false
    wo.wrap = false
    wo.scrolloff = 0
    wo.sidescrolloff = 0
  end)
  if not ok then
    pcall(vim.api.nvim_win_call, win, function()
      vim.opt_local.number = show_numbers
      vim.opt_local.relativenumber = false
      if show_numbers then
        vim.opt_local.numberwidth = num_width
      end
      vim.opt_local.signcolumn = "no"
      vim.opt_local.foldcolumn = "0"
      vim.opt_local.list = false
      vim.opt_local.wrap = false
      vim.opt_local.scrolloff = 0
      vim.opt_local.sidescrolloff = 0
    end)
  end
end

local win_opts_augroup = vim.api.nvim_create_augroup("LvimTerminalWinOpts", { clear = true })
vim.api.nvim_create_autocmd({ "TermOpen", "BufWinEnter" }, {
  group = win_opts_augroup,
  callback = function(args)
    local buf = args.buf
    if not buf or not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "terminal" then
      return
    end
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
      M.apply_terminal_win_opts(win, buf)
    end
  end,
})

local terminal_view_state = {}
local just_left_term_mode = {}
local restoring_term_view = {}

local function clear_view_state(bufnr)
  if bufnr == nil then
    return
  end
  terminal_view_state[bufnr] = nil
  just_left_term_mode[bufnr] = nil
  restoring_term_view[bufnr] = nil
end

---Return true when a terminal buffer was explicitly left in Terminal-Normal (view) mode.
---@param bufnr? integer
---@return boolean
M.is_terminal_view_mode = function(bufnr)
  bufnr = (bufnr and bufnr ~= 0) and bufnr or vim.api.nvim_get_current_buf()
  local st = terminal_view_state[bufnr]
  return st ~= nil and st.view_mode == true
end

---Return the saved window view table for a terminal buffer in view mode, if any.
---@param bufnr? integer
---@return table?
M.get_terminal_saved_view = function(bufnr)
  bufnr = (bufnr and bufnr ~= 0) and bufnr or vim.api.nvim_get_current_buf()
  local st = terminal_view_state[bufnr]
  return st and st.view or nil
end

local function is_preserve_view_enabled()
  local cfg = lvim and lvim.builtin and lvim.builtin.terminal
  return not (cfg and cfg.preserve_view_mode == false)
end

local function is_auto_insert_enabled()
  local cfg = lvim and lvim.builtin and lvim.builtin.terminal
  return not (cfg and cfg.auto_insert == false)
end

local view_mode_augroup = vim.api.nvim_create_augroup("LvimTerminalViewMode", { clear = true })

vim.api.nvim_create_autocmd("TermEnter", {
  group = view_mode_augroup,
  callback = function(args)
    local buf = args.buf
    if restoring_term_view[buf] then
      return
    end
    local win = vim.api.nvim_get_current_win()
    if is_regular_terminal(win, buf) then
      terminal_view_state[buf] = {
        has_been_active = true,
        view_mode = false,
        view = nil,
      }
    end
  end,
})

vim.api.nvim_create_autocmd("TermLeave", {
  group = view_mode_augroup,
  callback = function(args)
    local buf = args.buf
    if restoring_term_view[buf] then
      return
    end
    just_left_term_mode[buf] = true
    vim.schedule(function()
      just_left_term_mode[buf] = nil
      if not is_preserve_view_enabled() then
        return
      end
      local win = vim.api.nvim_get_current_win()
      if
        is_regular_terminal(win, buf)
        and vim.api.nvim_win_get_buf(win) == buf
        and vim.api.nvim_get_mode().mode:sub(1, 1) ~= "t"
      then
        local st = terminal_view_state[buf] or {}
        st.has_been_active = true
        st.view_mode = true
        st.view = vim.fn.winsaveview()
        terminal_view_state[buf] = st
      end
    end)
  end,
})

vim.api.nvim_create_autocmd({ "BufLeave", "WinLeave" }, {
  group = view_mode_augroup,
  callback = function(args)
    if not is_preserve_view_enabled() then
      return
    end
    local buf = args.buf
    local win = vim.api.nvim_get_current_win()
    if not is_regular_terminal(win, buf) or vim.api.nvim_win_get_buf(win) ~= buf then
      return
    end
    local st = terminal_view_state[buf] or {}
    local mode = vim.api.nvim_get_mode().mode
    if mode:sub(1, 1) == "t" or just_left_term_mode[buf] then
      st.view_mode = false
      st.view = nil
      terminal_view_state[buf] = st
    elseif st.view_mode or st.has_been_active or vim.fn.line "w$" < vim.api.nvim_buf_line_count(buf) then
      st.view_mode = true
      st.view = vim.fn.winsaveview()
      terminal_view_state[buf] = st
    end
  end,
})

vim.api.nvim_create_autocmd("BufEnter", {
  group = view_mode_augroup,
  callback = function(args)
    local buf = args.buf
    local win = vim.api.nvim_get_current_win()
    if not is_regular_terminal(win, buf) then
      return
    end

    local st = terminal_view_state[buf]
    if is_preserve_view_enabled() and st and st.view_mode then
      local saved = st.view
      if vim.api.nvim_get_mode().mode:sub(1, 1) == "t" then
        restoring_term_view[buf] = true
        vim.cmd "stopinsert"
      end
      vim.schedule(function()
        restoring_term_view[buf] = nil
        if vim.api.nvim_win_is_valid(win) and vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_win_get_buf(win) == buf then
          if vim.api.nvim_get_mode().mode:sub(1, 1) == "t" then
            vim.cmd "stopinsert"
          end
          if saved then
            vim.api.nvim_win_call(win, function()
              pcall(vim.fn.winrestview, saved)
            end)
          end
        end
      end)
      return
    end

    if is_auto_insert_enabled() then
      vim.schedule(function()
        local cur_st = terminal_view_state[buf]
        if
          vim.api.nvim_win_is_valid(win)
          and vim.api.nvim_buf_is_valid(buf)
          and vim.api.nvim_get_current_win() == win
          and vim.api.nvim_win_get_buf(win) == buf
          and is_regular_terminal(win, buf)
          and not (is_preserve_view_enabled() and cur_st and cur_st.view_mode)
          and vim.api.nvim_get_mode().mode:sub(1, 1) ~= "t"
        then
          vim.cmd "startinsert"
        end
      end)
    end
  end,
})

vim.api.nvim_create_autocmd({ "BufDelete", "BufWipeout", "TermClose" }, {
  group = view_mode_augroup,
  callback = function(args)
    clear_view_state(args.buf)
  end,
})

local nvim_focused = true
local osc99_pending = {}
local last_notify_ns = {}
local MAX_OSC99_PENDING_IDS = 16
local VALID_URGENCIES = { low = true, normal = true, critical = true }
local OSC99_URGENCIES = { ["0"] = "low", ["1"] = "normal", ["2"] = "critical" }
local OSC99_IGNORED_TYPES = { ["?"] = true, alive = true, close = true, icon = true, buttons = true }

local function clear_notify_state(bufnr)
  if bufnr == nil then
    return
  end
  osc99_pending[bufnr] = nil
  last_notify_ns[bufnr] = nil
end

local function table_key_count(tbl)
  local n = 0
  for _ in pairs(tbl) do
    n = n + 1
  end
  return n
end

local function trim_or_nil(str)
  if type(str) ~= "string" or vim.trim(str) == "" then
    return nil
  end
  return str
end

local function parse_osc99(rest, bufnr)
  local meta, payload = rest:match "^([^;]*);(.*)$"
  if meta == nil then
    return nil
  end

  local kv = {}
  for part in meta:gmatch "[^:]+" do
    local k, v = part:match "^([^=]+)=(.*)$"
    if k then
      kv[k] = v
    end
  end

  local ptype = kv.p or "title"
  if OSC99_IGNORED_TYPES[ptype] or kv.a == "close" then
    return nil
  end

  local id = kv.i or ""
  local done = kv.d ~= "0"
  if kv.e == "1" and payload ~= "" and vim.base64 and vim.base64.decode then
    local ok_dec, decoded = pcall(vim.base64.decode, payload)
    if ok_dec and type(decoded) == "string" then
      payload = decoded
    end
  end

  local buf_key = bufnr or 0
  local pending = osc99_pending[buf_key]
  if not pending then
    pending = {}
    osc99_pending[buf_key] = pending
  end

  local entry = pending[id]
  if not entry then
    if table_key_count(pending) >= MAX_OSC99_PENDING_IDS then
      pending = {}
      osc99_pending[buf_key] = pending
    end
    entry = {}
  end

  if ptype == "title" then
    entry.title = (entry.title or "") .. payload
  elseif ptype == "body" then
    entry.body = (entry.body or "") .. payload
  end
  if OSC99_URGENCIES[kv.u] then
    entry.urgency = OSC99_URGENCIES[kv.u]
  end

  if not done then
    pending[id] = entry
    return nil
  end

  pending[id] = nil
  if next(pending) == nil then
    osc99_pending[buf_key] = nil
  end

  local title = trim_or_nil(entry.title)
  local body = trim_or_nil(entry.body)
  if not title and not body then
    return nil
  end
  return {
    title = title,
    body = body,
    urgency = entry.urgency,
    protocol = "osc99",
  }
end

---Parse an OSC 9, OSC 777, or OSC 99 desktop notification sequence emitted by a terminal child.
---@param seq string
---@param bufnr? integer
---@return { title?: string, body?: string, urgency?: string, protocol: string }?
M.parse_terminal_notification = function(seq, bufnr)
  if type(seq) ~= "string" or seq == "" then
    return nil
  end

  local clean = seq:gsub("\007$", ""):gsub("\027\\$", "")
  if clean:sub(1, 2) ~= "\027]" then
    return nil
  end
  local body_seq = clean:sub(3)

  local osc9_rest = body_seq:match "^9;(.*)$"
  if osc9_rest ~= nil then
    if
      osc9_rest == "4"
      or osc9_rest:match "^4[;:]"
      or osc9_rest:match "^9;"
      or osc9_rest == "5"
      or osc9_rest:match "^[135];"
      or osc9_rest:match "^1[012];"
    then
      return nil
    end
    if vim.trim(osc9_rest) == "" then
      return nil
    end
    return { title = nil, body = osc9_rest, protocol = "osc9" }
  end

  local osc777_rest = body_seq:match "^777;(.*)$"
  if osc777_rest ~= nil then
    local title, body = osc777_rest:match "^notify;([^;]*);(.*)$"
    if title == nil then
      title = osc777_rest:match "^notify;(.+)$"
      body = ""
    end
    if title == nil then
      return nil
    end
    local clean_title = trim_or_nil(title)
    local clean_body = trim_or_nil(body)
    if not clean_title and not clean_body then
      return nil
    end
    return { title = clean_title, body = clean_body, protocol = "osc777" }
  end

  local osc99_rest = body_seq:match "^99;(.*)$"
  if osc99_rest ~= nil then
    return parse_osc99(osc99_rest, bufnr)
  end

  return nil
end

local DEFAULT_NOTIFICATION_SOUND = "/usr/share/sounds/freedesktop/stereo/complete.oga"

local function spawn_detached(argv)
  if vim.system then
    pcall(vim.system, argv, { detach = true })
  else
    pcall(vim.fn.jobstart, argv, { detach = true })
  end
end

local function resolve_sound_player_cmd(path)
  if type(path) ~= "string" or path == "" then
    return nil
  end
  local expanded = vim.fn.expand(path)
  if expanded == "" or vim.fn.filereadable(expanded) ~= 1 then
    return nil
  end
  for _, player in ipairs { "pw-play", "paplay", "afplay" } do
    if vim.fn.executable(player) == 1 then
      return { player, expanded }
    end
  end
  return nil
end

---Resolve a desktop notification `sound` option into an executable argv list.
---Accepts `true` (default system sound), `false`/`nil` (disabled), a file path,
---or a custom argv table (e.g. `{ "pw-play", "/path/to/sound.oga" }`).
---@param sound_opt boolean|string|string[]|nil
---@return string[]|nil
M.resolve_notification_sound_cmd = function(sound_opt)
  if sound_opt == false or sound_opt == nil then
    return nil
  end
  if sound_opt == true then
    local cmd = resolve_sound_player_cmd(DEFAULT_NOTIFICATION_SOUND)
    if cmd then
      return cmd
    end
    if vim.fn.executable "canberra-gtk-play" == 1 then
      return { "canberra-gtk-play", "-i", "complete" }
    end
    return nil
  end
  if type(sound_opt) == "string" then
    return resolve_sound_player_cmd(sound_opt)
  end
  if type(sound_opt) == "table" and #sound_opt > 0 and type(sound_opt[1]) == "string" and sound_opt[1] ~= "" then
    if vim.fn.executable(sound_opt[1]) ~= 1 then
      return nil
    end
    local copy = {}
    for i = 1, #sound_opt do
      copy[i] = tostring(sound_opt[i])
    end
    return copy
  end
  return nil
end

---Handle a terminal TermRequest sequence and dispatch a desktop notification when appropriate.
---@param bufnr integer
---@param seq string
---@param overrides? { focused?: boolean, now_ns?: integer, dispatcher?: function }
---@return boolean dispatched
---@return string|string[] reason_or_cmd
M.handle_terminal_request = function(bufnr, seq, overrides)
  local cfg = lvim and lvim.builtin and lvim.builtin.terminal
  local opts = (cfg and cfg.desktop_notifications) or {}
  if opts.enabled == false then
    return false, "disabled"
  end

  if opts.debug and type(seq) == "string" and seq ~= "" then
    Log:info(string.format("TermRequest buf=%s seq=%q", tostring(bufnr), seq))
  end

  if type(bufnr) ~= "number" or not vim.api.nvim_buf_is_valid(bufnr) or vim.bo[bufnr].buftype ~= "terminal" then
    return false, "not_terminal"
  end

  local parsed = M.parse_terminal_notification(seq, bufnr)
  if not parsed then
    return false, "ignored"
  end

  local focused = (overrides and overrides.focused ~= nil) and overrides.focused or nvim_focused
  if not opts.when_focused and focused and vim.api.nvim_get_current_buf() == bufnr then
    return false, "focused"
  end

  local cooldown_ms = type(opts.cooldown_ms) == "number" and opts.cooldown_ms or 5000
  local hrtime = (uv and uv.hrtime) or (vim.loop and vim.loop.hrtime)
  local now_ns = (overrides and overrides.now_ns) or (hrtime and hrtime()) or 0
  if cooldown_ms > 0 and last_notify_ns[bufnr] and (now_ns - last_notify_ns[bufnr]) < cooldown_ms * 1e6 then
    return false, "cooldown"
  end

  local ok_lbl, label = pcall(M.get_terminal_label, bufnr)
  if not ok_lbl or type(label) ~= "string" or label == "" then
    label = nil
  end
  local app_name = (type(opts.app_name) == "string" and opts.app_name ~= "") and opts.app_name or "LunarVim"

  local summary, body
  if parsed.title and parsed.body then
    summary = label and (label .. " · " .. parsed.title) or parsed.title
    body = parsed.body
  elseif parsed.body then
    summary = label or app_name
    body = parsed.body
  else
    summary = label and (label .. " · " .. parsed.title) or parsed.title
    body = nil
  end

  local urgency = VALID_URGENCIES[parsed.urgency] and parsed.urgency
    or (VALID_URGENCIES[opts.urgency] and opts.urgency)
    or "normal"

  local cmd = {
    "notify-send",
    "-a",
    app_name,
    "-u",
    urgency,
    "-h",
    "string:x-canonical-private-synchronous:lvim-term-" .. tostring(bufnr),
  }
  if type(opts.timeout_ms) == "number" and opts.timeout_ms > 0 then
    cmd[#cmd + 1] = "-t"
    cmd[#cmd + 1] = tostring(math.floor(opts.timeout_ms))
  end
  cmd[#cmd + 1] = "--"
  cmd[#cmd + 1] = summary
  if body and body ~= "" then
    cmd[#cmd + 1] = body
  end

  local sound_cmd = M.resolve_notification_sound_cmd(opts.sound)

  local dispatcher = (overrides and overrides.dispatcher) or opts.dispatcher
  if type(dispatcher) == "function" then
    last_notify_ns[bufnr] = now_ns
    pcall(dispatcher, cmd, {
      bufnr = bufnr,
      summary = summary,
      body = body,
      urgency = urgency,
      protocol = parsed.protocol,
      sound_cmd = sound_cmd,
    })
    return true, cmd
  end

  if vim.fn.executable "notify-send" ~= 1 then
    return false, "no_notifier"
  end
  if not vim.env.DISPLAY and not vim.env.WAYLAND_DISPLAY and not vim.env.DBUS_SESSION_BUS_ADDRESS then
    return false, "no_display"
  end

  last_notify_ns[bufnr] = now_ns
  spawn_detached(cmd)
  if sound_cmd then
    spawn_detached(sound_cmd)
  end
  return true, cmd
end

local notify_augroup = vim.api.nvim_create_augroup("LvimTerminalDesktopNotify", { clear = true })
vim.api.nvim_create_autocmd("FocusGained", {
  group = notify_augroup,
  callback = function()
    nvim_focused = true
  end,
})
vim.api.nvim_create_autocmd("FocusLost", {
  group = notify_augroup,
  callback = function()
    nvim_focused = false
  end,
})
vim.api.nvim_create_autocmd({ "BufDelete", "BufWipeout", "TermClose" }, {
  group = notify_augroup,
  callback = function(args)
    clear_notify_state(args.buf)
  end,
})
if vim.fn.exists "##TermRequest" == 1 then
  vim.api.nvim_create_autocmd("TermRequest", {
    group = notify_augroup,
    callback = function(args)
      local seq = (args.data and args.data.sequence) or vim.v.termrequest
      M.handle_terminal_request(args.buf, seq)
    end,
  })
end

M.config = function()
  lvim.builtin["terminal"] = {
    active = true,
    on_config_done = nil,
    -- size can be a number or function which is passed the current terminal
    size = 20,
    open_mapping = [[<c-\>]],
    hide_numbers = true, -- hide the number column in toggleterm/floating buffers
    line_numbers = true, -- show fixed-width absolute line numbers in regular listed terminal buffers
    numberwidth = DEFAULT_TERMINAL_NUMBERWIDTH, -- fixed gutter width (covers scrollback without SIGWINCH)
    preserve_view_mode = true, -- preserve Terminal-Normal (nt) view mode and scroll position across buffer switches
    auto_insert = true, -- auto-enter Terminal mode (t) when switching to a terminal not left in view mode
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
    desktop_notifications = {
      enabled = true,
      cooldown_ms = 5000,
      when_focused = false,
      app_name = "LunarVim",
      urgency = "normal",
      timeout_ms = nil,
      sound = true,
      debug = false,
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
  local term = Terminal:new {
    cmd = opts.cmd,
    dir = opts.dir or M.resolve_project_root(),
    count = opts.count,
    direction = opts.direction,
  }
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

local LAZYGIT_SCROLL_PASSTHROUGH_KEYS = {
  "<ScrollWheelUp>",
  "<ScrollWheelDown>",
  "<ScrollWheelLeft>",
  "<ScrollWheelRight>",
}

local function configure_lazygit_terminal(term)
  if not term then
    return
  end
  if term.bufnr and vim.api.nvim_buf_is_valid(term.bufnr) then
    local opts = { buffer = term.bufnr, noremap = true, silent = true }
    for _, lhs in ipairs(LAZYGIT_SCROLL_PASSTHROUGH_KEYS) do
      vim.keymap.set("t", lhs, lhs, opts)
    end
  end
  if term.window and vim.api.nvim_win_is_valid(term.window) then
    vim.wo[term.window].scrolloff = 0
    vim.wo[term.window].sidescrolloff = 0
  end
end

local function ensure_terminal_insert(term)
  if not term then
    return
  end
  if term.__state then
    term.__state.mode = "i"
  end
  local function enter_insert()
    if
      term:is_open()
      and term.window
      and vim.api.nvim_win_is_valid(term.window)
      and vim.api.nvim_get_current_win() == term.window
      and vim.api.nvim_get_mode().mode:sub(1, 1) ~= "t"
    then
      vim.cmd "startinsert!"
    end
  end
  enter_insert()
  vim.schedule(enter_insert)
end

local function read_proc_cwd(pid)
  if type(pid) ~= "number" or pid <= 0 or not (uv and uv.fs_readlink) then
    return nil
  end
  -- Prefer foreground process group leader (handles subshells inside a terminal buffer)
  local stat_file = io.open("/proc/" .. tostring(pid) .. "/stat", "r")
  if stat_file then
    local stat = stat_file:read "*a"
    stat_file:close()
    if stat then
      local after_comm = stat:match ".*%)%s+(.*)"
      if after_comm then
        -- Fields after ') ': state(1) ppid(2) pgrp(3) session(4) tty_nr(5) tpgid(6)
        local tpgid = tonumber(after_comm:match "^%S+%s+%S+%s+%S+%s+%S+%s+%S+%s+(%-?%d+)")
        if tpgid and tpgid > 0 and tpgid ~= pid then
          local fg_cwd = uv.fs_readlink("/proc/" .. tostring(tpgid) .. "/cwd")
          if fg_cwd and fg_cwd ~= "" and vim.fn.isdirectory(fg_cwd) == 1 then
            return fg_cwd
          end
        end
      end
    end
  end

  local proc_cwd = uv.fs_readlink("/proc/" .. tostring(pid) .. "/cwd")
  if proc_cwd and proc_cwd ~= "" and vim.fn.isdirectory(proc_cwd) == 1 then
    return proc_cwd
  end
  return nil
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

---Resolve the live working directory of a terminal buffer (uncached)
---@param bufnr? integer
---@return string?
M.get_terminal_cwd = function(bufnr)
  if not bufnr or bufnr == 0 then
    bufnr = vim.api.nvim_get_current_buf()
  end
  local is_term, raw_name = is_terminal_buf(bufnr)
  if not is_term then
    return nil
  end

  local ok_pid, pid = pcall(vim.api.nvim_buf_get_var, bufnr, "terminal_job_pid")
  if ok_pid then
    local cwd = read_proc_cwd(pid)
    if cwd then
      return cwd
    end
  end

  local parsed_cwd = raw_name:match "^term://(.-)//%d+:"
  if parsed_cwd and parsed_cwd ~= "" then
    if parsed_cwd:sub(1, 1) == "~" then
      parsed_cwd = vim.fn.expand(parsed_cwd)
    end
    if vim.fn.isdirectory(parsed_cwd) == 1 then
      return parsed_cwd
    end
  end

  return nil
end

---Resolve the active starting directory from the current buffer (file, terminal, NvimTree, or lir)
---@param bufnr? integer
---@return string
M.resolve_context_dir = function(bufnr)
  if not bufnr or bufnr == 0 then
    bufnr = vim.api.nvim_get_current_buf()
  end
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return vim.fn.getcwd()
  end

  local ft = vim.bo[bufnr].filetype
  if ft == "NvimTree" then
    local ok_api, api = pcall(require, "nvim-tree.api")
    if ok_api then
      local node = api.tree.get_node_under_cursor()
      if node and node.absolute_path then
        local dir = vim.fn.isdirectory(node.absolute_path) == 1 and node.absolute_path
          or vim.fn.fnamemodify(node.absolute_path, ":h")
        if dir and dir ~= "" and vim.fn.isdirectory(dir) == 1 then
          return strip_trailing_sep(dir)
        end
      end
    end
    local ok_core, core = pcall(require, "nvim-tree.core")
    local root = ok_core and core.get_cwd and core.get_cwd() or nil
    if root and root ~= "" and vim.fn.isdirectory(root) == 1 then
      return strip_trailing_sep(root)
    end
  elseif ft == "lir" then
    local ok_lir, lir = pcall(require, "lir")
    local ctx = ok_lir and lir.get_context and lir.get_context(bufnr) or nil
    if ctx and ctx.dir and ctx.dir ~= "" and vim.fn.isdirectory(ctx.dir) == 1 then
      return strip_trailing_sep(ctx.dir)
    end
    local bufname = vim.api.nvim_buf_get_name(bufnr)
    if bufname ~= "" and not bufname:match "^%a+://" and vim.fn.isdirectory(bufname) == 1 then
      return strip_trailing_sep(bufname)
    end
  elseif is_terminal_buf(bufnr) then
    local term_cwd = M.get_terminal_cwd(bufnr)
    if term_cwd then
      return term_cwd
    end
  else
    local bufname = vim.api.nvim_buf_get_name(bufnr)
    if bufname ~= "" and not bufname:match "^%a+://" then
      if vim.fn.isdirectory(bufname) == 1 then
        return strip_trailing_sep(vim.fn.fnamemodify(bufname, ":p"))
      end
      if vim.bo[bufnr].buftype == "" then
        local dir = vim.fn.fnamemodify(bufname, ":p:h")
        if dir and dir ~= "" and vim.fn.isdirectory(dir) == 1 then
          return strip_trailing_sep(dir)
        end
      end
    end
  end

  return vim.fn.getcwd()
end

---Resolve the nearest git repository/submodule root for the current buffer context
---@param use_root? boolean When true, always use the workspace root (`getcwd()`)
---@param bufnr? integer
---@return string
M.resolve_git_root = function(use_root, bufnr)
  if use_root then
    return vim.fn.getcwd()
  end

  local start_dir = M.resolve_context_dir(bufnr)
  local git_marker = vim.fs.find(".git", { path = start_dir, upward = true })[1]
  if git_marker then
    return vim.fs.dirname(git_marker)
  end
  return vim.fn.getcwd()
end

local function is_hex_workspace_dirname(name)
  if type(name) ~= "string" then
    return false
  end
  local len = #name
  if (len ~= 42 and len ~= 66) or name:sub(1, 2) ~= "0x" then
    return false
  end
  return name:sub(3):match "^%x+$" ~= nil
end

local function resolve_hex_workspace_root(start_dir)
  if type(start_dir) ~= "string" or start_dir == "" then
    return nil
  end
  local cur = strip_trailing_sep(start_dir)
  while cur ~= "" and cur ~= "/" and not cur:match "^%a:[/\\]?$" do
    if uv and uv.fs_stat and uv.fs_stat(cur .. "/.git") then
      return nil
    end
    if is_hex_workspace_dirname(path_tail(cur)) then
      return cur
    end
    local parent = vim.fs.dirname(cur)
    if not parent or parent == cur then
      break
    end
    cur = strip_trailing_sep(parent)
  end
  return nil
end

---Resolve the nearest project, 0x target/incident, or submodule root starting from `start_dir`
---@param start_dir string
---@return string
M.resolve_project_root_for_dir = function(start_dir)
  if type(start_dir) ~= "string" or start_dir == "" then
    return vim.fn.getcwd()
  end
  start_dir = strip_trailing_sep(start_dir)
  local hex_root = resolve_hex_workspace_root(start_dir)
  if hex_root then
    return hex_root
  end

  local patterns = (lvim and lvim.builtin and lvim.builtin.project and lvim.builtin.project.patterns) or { ".git" }
  local markers = {}
  for _, pat in ipairs(patterns) do
    if type(pat) == "string" and pat ~= "" and not pat:find "[*?=%[%]!<>^]" then
      markers[#markers + 1] = pat
    end
  end
  if #markers == 0 then
    markers = { ".git" }
  end

  local found = vim.fs.find(markers, { path = start_dir, upward = true })[1]
  if found then
    return vim.fs.dirname(found)
  end
  if vim.fn.isdirectory(start_dir) == 1 then
    return start_dir
  end
  return vim.fn.getcwd()
end

---Resolve the nearest project, 0x target/incident, or submodule root for the current buffer context
---@param bufnr? integer
---@return string
M.resolve_project_root = function(bufnr)
  return M.resolve_project_root_for_dir(M.resolve_context_dir(bufnr))
end

local STOPINSERT_MODES = {
  t = true,
  i = true,
  R = true,
}

local function restore_origin_terminal_insert(origin_win, origin_buf, should_insert)
  if not should_insert or not origin_win or not origin_buf then
    return
  end
  local function is_origin_active()
    return vim.api.nvim_win_is_valid(origin_win)
      and vim.api.nvim_buf_is_valid(origin_buf)
      and vim.api.nvim_get_current_win() == origin_win
      and vim.api.nvim_win_get_buf(origin_win) == origin_buf
      and vim.bo[origin_buf].buftype == "terminal"
  end
  local function try_enter()
    if is_origin_active() and vim.api.nvim_get_mode().mode:sub(1, 1) ~= "t" then
      vim.cmd "startinsert"
      return true
    end
    return false
  end
  vim.schedule(function()
    if not is_origin_active() then
      return
    end
    if try_enter() then
      return
    end
    -- Process exit (e.g. quitting lazygit with `q`) closes the float while still inside
    -- terminal_enter(), so Neovim emits TermLeave on the underlying terminal ~1ms later.
    -- Catch that immediate teardown with a short-lived one-shot autocmd and re-enter `t`.
    local fired = false
    local au_id
    au_id = vim.api.nvim_create_autocmd("TermLeave", {
      buffer = origin_buf,
      once = true,
      callback = function()
        fired = true
        vim.schedule(try_enter)
      end,
    })
    vim.defer_fn(function()
      if not fired and au_id then
        pcall(vim.api.nvim_del_autocmd, au_id)
      end
    end, 200)
  end)
end

local function do_lazygit_toggle(use_root, precomputed_dir, origin)
  if lazygit_state.term and lazygit_state.term:is_open() then
    local owin = lazygit_state.origin_win
    local obuf = lazygit_state.origin_buf
    local should_insert = lazygit_state.origin_was_term_insert
    lazygit_state.origin_win = nil
    lazygit_state.origin_buf = nil
    lazygit_state.origin_was_term_insert = false
    lazygit_state.term:toggle()
    restore_origin_terminal_insert(owin, obuf, should_insert)
    return
  end

  local target_dir = precomputed_dir or M.resolve_git_root(use_root)
  lazygit_state.origin_win = origin and origin.win or nil
  lazygit_state.origin_buf = origin and origin.buf or nil
  lazygit_state.origin_was_term_insert = origin and origin.was_term_insert or false

  if lazygit_state.term then
    local is_alive = lazygit_state.term.bufnr
      and vim.api.nvim_buf_is_valid(lazygit_state.term.bufnr)
      and lazygit_state.term.job_id
      and vim.fn.jobwait({ lazygit_state.term.job_id }, 0)[1] == -1
    if is_alive and lazygit_state.dir == target_dir then
      if lazygit_state.term.__state then
        lazygit_state.term.__state.mode = "i"
      end
      lazygit_state.term:toggle()
      ensure_terminal_insert(lazygit_state.term)
      return
    end
    pcall(function()
      lazygit_state.term:shutdown()
    end)
    lazygit_state.term = nil
    lazygit_state.dir = nil
  end

  local toggleterm_terminal = require "toggleterm.terminal"
  local stale = toggleterm_terminal.get and toggleterm_terminal.get(99, true)
  if stale then
    pcall(function()
      stale:shutdown()
    end)
  end

  local Terminal = toggleterm_terminal.Terminal
  local lazygit = Terminal:new {
    cmd = "lazygit",
    dir = target_dir,
    hidden = true,
    direction = "float",
    float_opts = {
      border = "none",
      width = function()
        return vim.o.columns
      end,
      height = function()
        return vim.o.lines
      end,
      row = 0,
      col = 0,
      zindex = 200,
    },
    on_open = function(term)
      configure_lazygit_terminal(term)
      ensure_terminal_insert(term)
    end,
    on_exit = function(_)
      local owin = lazygit_state.origin_win
      local obuf = lazygit_state.origin_buf
      local should_insert = lazygit_state.origin_was_term_insert
      lazygit_state.term = nil
      lazygit_state.dir = nil
      lazygit_state.origin_win = nil
      lazygit_state.origin_buf = nil
      lazygit_state.origin_was_term_insert = false
      restore_origin_terminal_insert(owin, obuf, should_insert)
    end,
    count = 99,
  }
  lazygit_state.term = lazygit
  lazygit_state.dir = target_dir
  lazygit:toggle()
  ensure_terminal_insert(lazygit)
end

---@param opts? { use_root?: boolean }
M.lazygit_toggle = function(opts)
  if vim.fn.executable "lazygit" ~= 1 then
    vim.notify("lazygit is not installed", vim.log.levels.WARN)
    return
  end

  local use_root = opts and opts.use_root or false
  local is_opening = not (lazygit_state.term and lazygit_state.term:is_open())
  local target_dir = is_opening and M.resolve_git_root(use_root) or nil
  local origin = nil
  if is_opening then
    local cur_win = vim.api.nvim_get_current_win()
    local cur_buf = vim.api.nvim_win_is_valid(cur_win) and vim.api.nvim_win_get_buf(cur_win) or 0
    origin = {
      win = cur_win,
      buf = cur_buf,
      was_term_insert = cur_buf ~= 0
        and vim.api.nvim_buf_is_valid(cur_buf)
        and vim.bo[cur_buf].buftype == "terminal"
        and vim.api.nvim_get_mode().mode:sub(1, 1) == "t",
    }
  end
  -- Let Neovim cleanly unwind terminal_enter()/insert mode before opening/closing the float;
  -- calling startinsert! inside an active terminal-mode callback leaves the new float stuck in nt.
  require("lvim.core.navigation").run_after_mode_exit(function()
    do_lazygit_toggle(use_root, target_dir, origin)
  end)
end

local TERMINAL_DOCK_FILETYPES = {
  NvimTree = true,
  trouble = true,
  qf = true,
  Outline = true,
  toggleterm = true,
}

local function focus_terminal_target_window()
  local cur_win = vim.api.nvim_get_current_win()
  local cur_cfg = vim.api.nvim_win_get_config(cur_win)
  local cur_ft = vim.bo[vim.api.nvim_win_get_buf(cur_win)].filetype
  if cur_cfg.relative == "" and not TERMINAL_DOCK_FILETYPES[cur_ft] then
    return
  end

  local fallback_win = nil
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local cfg = vim.api.nvim_win_get_config(win)
    local buf = vim.api.nvim_win_get_buf(win)
    local ft = vim.bo[buf].filetype
    if cfg.relative == "" and not TERMINAL_DOCK_FILETYPES[ft] then
      if vim.bo[buf].buftype == "" then
        vim.api.nvim_set_current_win(win)
        return
      end
      fallback_win = fallback_win or win
    end
  end

  if fallback_win then
    vim.api.nvim_set_current_win(fallback_win)
    return
  end

  if cur_cfg.relative == "" and TERMINAL_DOCK_FILETYPES[cur_ft] then
    vim.cmd "aboveleft split"
  end
end

local function resolve_shell_cmd()
  local shell = (lvim and lvim.builtin and lvim.builtin.terminal and lvim.builtin.terminal.shell)
    or vim.o.shell
    or "sh"
  if type(shell) == "table" then
    return #shell > 0 and shell or { "sh" }
  end
  if type(shell) == "string" and shell ~= "" then
    if vim.fn.executable(shell) == 1 then
      return { shell }
    end
    local parts = vim.split(shell, "%s+", { trimempty = true })
    if #parts > 0 then
      return parts
    end
  end
  return { "sh" }
end

local function do_open_terminal_buffer(target_dir)
  focus_terminal_target_window()

  local dir = (type(target_dir) == "string" and target_dir ~= "" and vim.fn.isdirectory(target_dir) == 1)
      and target_dir
    or vim.fn.getcwd()

  local win = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_win_set_buf(win, buf)
  -- Pre-apply fixed terminal gutter options before spawning the PTY so the child
  -- starts at its exact steady-state column width with zero initial SIGWINCH.
  M.apply_terminal_win_opts(win, buf, { force_terminal = true })

  local cmd = resolve_shell_cmd()
  local ok, job_id
  if vim.fn.has "nvim-0.11" == 1 then
    ok, job_id = pcall(vim.fn.jobstart, cmd, { term = true, cwd = dir })
  else
    ok, job_id = pcall(vim.fn.termopen, cmd, { cwd = dir })
  end

  if not ok or type(job_id) ~= "number" or job_id <= 0 then
    vim.notify("Failed to open terminal in " .. dir, vim.log.levels.ERROR)
    return nil
  end

  vim.bo[buf].buflisted = true
  M.invalidate_terminal_cache()

  local function enter_insert()
    if
      vim.api.nvim_buf_is_valid(buf)
      and vim.api.nvim_win_is_valid(win)
      and vim.api.nvim_get_current_win() == win
      and vim.api.nvim_win_get_buf(win) == buf
      and vim.bo[buf].buftype == "terminal"
      and vim.api.nvim_get_mode().mode:sub(1, 1) ~= "t"
    then
      vim.cmd "startinsert"
    end
  end
  enter_insert()
  vim.schedule(enter_insert)
  return buf
end

---Open a new listed terminal buffer rooted at the current project/submodule
---@param opts? { dir?: string, use_root?: boolean }
---@return integer? bufnr
M.open_terminal_buffer = function(opts)
  local source_buf = vim.api.nvim_get_current_buf()
  local target_dir
  if opts and type(opts.dir) == "string" and opts.dir ~= "" and vim.fn.isdirectory(opts.dir) == 1 then
    target_dir = strip_trailing_sep(opts.dir)
  elseif opts and opts.use_root then
    target_dir = vim.fn.getcwd()
  else
    target_dir = M.resolve_project_root(source_buf)
  end

  local prefix = vim.api.nvim_get_mode().mode:sub(1, 1)
  if STOPINSERT_MODES[prefix] then
    vim.cmd "stopinsert"
    vim.schedule(function()
      do_open_terminal_buffer(target_dir)
    end)
    return nil
  end

  require("lvim.core.navigation").exit_active_mode()
  return do_open_terminal_buffer(target_dir)
end

local function terminal_base_key(info)
  return info.custom_name or (info.dir_name .. ":" .. info.shell_name)
end

local function compute_terminal_info(bufnr)
  local is_term, raw_name = is_terminal_buf(bufnr)
  if not is_term then
    return nil
  end

  local dir
  local ok_pid, pid = pcall(vim.api.nvim_buf_get_var, bufnr, "terminal_job_pid")
  if ok_pid then
    dir = read_proc_cwd(pid)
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
  if clean_dir == "" or clean_dir == "/" then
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
    pcall(vim.cmd, "redrawstatus")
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
M.switch_recent_buffer = navigation.switch_recent_buffer
M.open_buffer_picker = navigation.open_buffer_picker
M.toggle_explorer = navigation.toggle_explorer
M.find_files = navigation.find_files
M.live_grep = navigation.live_grep
M.toggle_lazygit = navigation.toggle_lazygit
M.recent_files = navigation.recent_files
M.toggle_terminal_normal_mode = navigation.toggle_terminal_normal_mode
M.open_leader_menu = navigation.open_leader_menu

return M
