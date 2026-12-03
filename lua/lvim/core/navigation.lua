local M = {}
local uv = vim.uv or vim.loop

M.AUX_FILETYPES = {
  NvimTree = true,
  trouble = true,
  lir = true,
  qf = true,
  Outline = true,
  toggleterm = true,
}

local TERM_ESC = vim.api.nvim_replace_termcodes("<C-\\><C-n>", true, false, true)
local NORMAL_ESC = vim.api.nvim_replace_termcodes("<Esc>", true, false, true)
local ESC_MODES = {
  i = true,
  v = true,
  V = true,
  ["\22"] = true,
  s = true,
  S = true,
  ["\19"] = true,
}

local MRU_AUGROUP = "lvim_buffer_mru"
local SWITCHER_AUGROUP = "lvim_buffer_switcher_auto_select"
local SWITCHER_ON_KEY_NS = vim.api.nvim_create_namespace "lvim_buffer_switcher_on_key"
local DEFAULT_AUTO_SELECT_DELAY_MS = 500

local CYCLE_KEYS = {
  [vim.api.nvim_replace_termcodes("<C-Tab>", true, false, true)] = true,
  [vim.api.nvim_replace_termcodes("<C-S-Tab>", true, false, true)] = true,
  [vim.api.nvim_replace_termcodes("<Tab>", true, false, true)] = true,
  [vim.api.nvim_replace_termcodes("<S-Tab>", true, false, true)] = true,
}

local IGNORED_ON_KEY = {
  [vim.api.nvim_replace_termcodes("<MouseMove>", true, false, true)] = true,
  [vim.api.nvim_replace_termcodes("<Ignore>", true, false, true)] = true,
}

local mru_seq = 0
local mru_visited = {}
local mru_sort_cache = nil
local active_switcher_cancel = nil

local function is_trackable_buffer(bufnr)
  if type(bufnr) ~= "number" or bufnr <= 0 or not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end
  if not vim.bo[bufnr].buflisted then
    return false
  end
  local ft = vim.bo[bufnr].filetype
  if M.AUX_FILETYPES[ft] or ft == "TelescopePrompt" or ft == "TelescopeResults" or ft == "TelescopePreview" then
    return false
  end
  return true
end

---Record a buffer visit in the monotonic MRU table
---@param bufnr? integer
---@return boolean
M.record_buffer_visit = function(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  if not is_trackable_buffer(bufnr) then
    return false
  end
  mru_seq = mru_seq + 1
  mru_visited[bufnr] = mru_seq
  mru_sort_cache = nil
  return true
end

---Set up autocmds that track most-recently-used listed buffers with sub-second precision
M.setup_mru = function()
  local group = vim.api.nvim_create_augroup(MRU_AUGROUP, { clear = true })

  vim.api.nvim_create_autocmd("BufEnter", {
    group = group,
    callback = function(args)
      local win = vim.api.nvim_get_current_win()
      if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_config(win).relative ~= "" then
        return
      end
      M.record_buffer_visit(args.buf)
    end,
  })

  vim.api.nvim_create_autocmd({ "BufWinEnter", "TermOpen" }, {
    group = group,
    callback = function(args)
      if args.buf ~= vim.api.nvim_get_current_buf() then
        return
      end
      local win = vim.api.nvim_get_current_win()
      if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_config(win).relative ~= "" then
        return
      end
      M.record_buffer_visit(args.buf)
    end,
  })

  vim.api.nvim_create_autocmd({ "BufDelete", "BufWipeout" }, {
    group = group,
    callback = function(args)
      mru_visited[args.buf] = nil
      mru_sort_cache = nil
    end,
  })

  local cur_win = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_is_valid(cur_win) and vim.api.nvim_win_get_config(cur_win).relative == "" then
    M.record_buffer_visit(vim.api.nvim_get_current_buf())
  end
end

---Snapshot MRU state for hot-reload preservation
---@return { seq: integer, visited: table<integer, integer> }
M._get_mru_state = function()
  local visited_copy = {}
  for bufnr, seq in pairs(mru_visited) do
    if vim.api.nvim_buf_is_valid(bufnr) then
      visited_copy[bufnr] = seq
    end
  end
  return {
    seq = mru_seq,
    visited = visited_copy,
  }
end

---Restore MRU state after hot-reload
---@param state? { seq?: integer, visited?: table<integer, integer> }
M._restore_mru_state = function(state)
  if type(state) ~= "table" then
    return
  end
  mru_seq = tonumber(state.seq) or 0
  mru_visited = {}
  mru_sort_cache = nil
  if type(state.visited) == "table" then
    for bufnr, seq in pairs(state.visited) do
      if type(bufnr) == "number" and vim.api.nvim_buf_is_valid(bufnr) and type(seq) == "number" then
        mru_visited[bufnr] = seq
      end
    end
  end
end

---Reset tracked MRU history (intended for tests)
M._reset_mru = function()
  mru_seq = 0
  mru_visited = {}
  mru_sort_cache = nil
end

---Cancel any pending Ctrl+Tab auto-select timer and listeners
M._cancel_buffer_switcher = function()
  if active_switcher_cancel then
    local fn = active_switcher_cancel
    active_switcher_cancel = nil
    pcall(fn)
  end
end

local function get_mru_sort_cache()
  local cur_buf = vim.api.nvim_get_current_buf()
  local alt_buf = vim.fn.bufnr "#"
  if
    mru_sort_cache ~= nil
    and mru_sort_cache.cur_buf == cur_buf
    and mru_sort_cache.alt_buf == alt_buf
    and mru_sort_cache.seq == mru_seq
  then
    return mru_sort_cache
  end

  local bl_pos = {}
  local ok, bl = pcall(require, "bufferline")
  if ok and bl.get_elements then
    local ok_el, res = pcall(bl.get_elements)
    if ok_el and res and res.elements then
      for idx, elem in ipairs(res.elements) do
        if elem.id then
          bl_pos[elem.id] = idx
        end
      end
    end
  end

  local cache = {
    cur_buf = cur_buf,
    alt_buf = alt_buf,
    seq = mru_seq,
    lastused = {},
    bl_pos = bl_pos,
  }
  mru_sort_cache = cache
  vim.schedule(function()
    if mru_sort_cache == cache then
      mru_sort_cache = nil
    end
  end)
  return cache
end

local function get_buf_lastused(cache, bufnr)
  local val = cache.lastused[bufnr]
  if val ~= nil then
    return val
  end
  local info = vim.fn.getbufinfo(bufnr)[1]
  val = (info and info.lastused) or 0
  cache.lastused[bufnr] = val
  return val
end

---Sort comparator ordering buffers by most recent usage (current first, then MRU, with deterministic fallbacks)
---@param a integer
---@param b integer
---@return boolean
M.sort_buffers_mru = function(a, b)
  if a == b then
    return false
  end
  local cache = get_mru_sort_cache()
  local cur_buf = cache.cur_buf
  if a == cur_buf then
    return true
  elseif b == cur_buf then
    return false
  end

  local sa = mru_visited[a] or 0
  local sb = mru_visited[b] or 0
  if sa ~= sb then
    return sa > sb
  end

  local alt_buf = cache.alt_buf
  if a == alt_buf then
    return true
  elseif b == alt_buf then
    return false
  end

  local la = get_buf_lastused(cache, a)
  local lb = get_buf_lastused(cache, b)
  if la ~= lb then
    return la > lb
  end

  local pa = cache.bl_pos[a]
  local pb = cache.bl_pos[b]
  if pa and pb and pa ~= pb then
    return pa < pb
  elseif pa and not pb then
    return true
  elseif pb and not pa then
    return false
  end

  return a < b
end

---Exit insert, terminal, visual, or select mode synchronously
M.exit_active_mode = function()
  local mode = vim.api.nvim_get_mode().mode
  local prefix = mode:sub(1, 1)
  if prefix == "t" then
    vim.api.nvim_feedkeys(TERM_ESC, "nx", false)
  elseif ESC_MODES[prefix] then
    vim.api.nvim_feedkeys(NORMAL_ESC, "nx", false)
  end
end

---Exit active mode and move focus out of floating or auxiliary windows
M.focus_main_window = function()
  M.exit_active_mode()
  local cur_win = vim.api.nvim_get_current_win()
  local cur_cfg = vim.api.nvim_win_get_config(cur_win)
  local cur_ft = vim.bo[vim.api.nvim_win_get_buf(cur_win)].filetype
  if cur_cfg.relative == "" and not M.AUX_FILETYPES[cur_ft] then
    return
  end

  local fallback_win = nil
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local cfg = vim.api.nvim_win_get_config(win)
    local buf = vim.api.nvim_win_get_buf(win)
    local ft = vim.bo[buf].filetype
    if cfg.relative == "" and not M.AUX_FILETYPES[ft] then
      if vim.bo[buf].buftype == "" then
        vim.api.nvim_set_current_win(win)
        return
      end
      fallback_win = fallback_win or win
    end
  end

  if fallback_win then
    vim.api.nvim_set_current_win(fallback_win)
  end
end

local function with_telescope(fn)
  local ok, builtin = pcall(require, "telescope.builtin")
  if not ok then
    vim.notify("Telescope is not available", vim.log.levels.WARN)
    return
  end
  M.focus_main_window()
  fn(builtin)
end

local function get_buffer_switcher_config()
  local cfg = type(lvim) == "table" and lvim.buffer_switcher or nil
  local auto_select = true
  local delay = DEFAULT_AUTO_SELECT_DELAY_MS
  if type(cfg) == "table" then
    if cfg.auto_select ~= nil then
      auto_select = cfg.auto_select == true
    end
    if type(cfg.auto_select_delay) == "number" then
      delay = cfg.auto_select_delay
    elseif cfg.auto_select_delay == false then
      auto_select = false
    end
  elseif cfg == false then
    auto_select = false
  end
  return {
    auto_select = auto_select and delay > 0,
    auto_select_delay = delay,
  }
end

local function attach_auto_select_controller(prompt_bufnr, map, delay_ms, direction)
  M._cancel_buffer_switcher()

  local actions = require "telescope.actions"
  local action_state = require "telescope.actions.state"
  local picker = action_state.get_current_picker(prompt_bufnr)

  local timer = uv and uv.new_timer and uv.new_timer() or nil
  local active = true
  local completed_once = false

  local function stop_timer()
    if timer then
      pcall(timer.stop, timer)
    end
  end

  local function cancel()
    if not active then
      return
    end
    active = false
    if active_switcher_cancel == cancel then
      active_switcher_cancel = nil
    end
    if timer then
      pcall(timer.stop, timer)
      if not timer:is_closing() then
        pcall(timer.close, timer)
      end
      timer = nil
    end
    pcall(vim.on_key, nil, SWITCHER_ON_KEY_NS)
    pcall(vim.api.nvim_del_augroup_by_name, SWITCHER_AUGROUP)
  end

  active_switcher_cancel = cancel

  local function confirm()
    if not active then
      return
    end
    if
      not vim.api.nvim_buf_is_valid(prompt_bufnr)
      or vim.api.nvim_get_current_buf() ~= prompt_bufnr
      or vim.bo[prompt_bufnr].filetype ~= "TelescopePrompt"
    then
      cancel()
      return
    end

    local mode = vim.api.nvim_get_mode().mode
    local prefix = mode:sub(1, 1)
    if prefix ~= "n" and prefix ~= "i" then
      cancel()
      return
    end

    local cur_picker = action_state.get_current_picker(prompt_bufnr)
    local entry = cur_picker and cur_picker.get_selection and cur_picker:get_selection() or nil
    if not cur_picker or not entry then
      cancel()
      return
    end

    cancel()
    if prefix == "i" then
      pcall(vim.cmd, "stopinsert")
    end
    pcall(actions.select_default, prompt_bufnr)
  end

  local function arm_timer()
    if not active or not timer or delay_ms <= 0 then
      return
    end
    stop_timer()
    timer:start(delay_ms, 0, vim.schedule_wrap(confirm))
  end

  local function make_step_action(delta)
    local move_action = delta > 0 and actions.move_selection_worse or actions.move_selection_better
    return function(bufnr)
      local cur_picker = action_state.get_current_picker(bufnr)
      if cur_picker and cur_picker._selection_row == nil then
        local results = cur_picker.finder and cur_picker.finder.results
        local count = type(results) == "table" and #results or 0
        if count > 0 then
          local cur_idx = cur_picker.default_selection_index or 1
          cur_picker.default_selection_index = ((cur_idx - 1 + delta) % count) + 1
        end
      else
        move_action(bufnr)
      end
      if active then
        arm_timer()
      end
    end
  end

  local step_next = make_step_action(1)
  local step_prev = make_step_action(-1)

  map({ "n", "i" }, "<C-Tab>", step_next)
  map({ "n", "i" }, "<Tab>", step_next)
  map({ "n", "i" }, "<C-S-Tab>", step_prev)
  map({ "n", "i" }, "<S-Tab>", step_prev)

  local group = vim.api.nvim_create_augroup(SWITCHER_AUGROUP, { clear = true })
  vim.api.nvim_create_autocmd({ "BufLeave", "BufWinLeave", "BufWipeout", "TextChanged", "TextChangedI" }, {
    group = group,
    buffer = prompt_bufnr,
    callback = cancel,
  })
  vim.api.nvim_create_autocmd("FocusLost", {
    group = group,
    callback = cancel,
  })

  vim.on_key(function(_, typed)
    if not active then
      return
    end
    if not typed or typed == "" then
      return
    end
    if CYCLE_KEYS[typed] or IGNORED_ON_KEY[typed] then
      return
    end
    cancel()
  end, SWITCHER_ON_KEY_NS)

  if picker and picker.register_completion_callback then
    picker:register_completion_callback(function(self)
      if completed_once then
        return
      end
      completed_once = true
      if
        direction == "prev"
        and self._selection_row ~= nil
        and self.results_win
        and vim.api.nvim_win_is_valid(self.results_win)
      then
        pcall(vim.api.nvim_win_set_cursor, self.results_win, { self._selection_row + 1, 0 })
      end
      if active then
        arm_timer()
      end
    end)
  else
    arm_timer()
  end
end

local function count_eligible_buffers(picker_cfg, cur_buf)
  local show_all = picker_cfg.show_all_buffers
  local ignore_current = picker_cfg.ignore_current_buffer == true
  local count = 0
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted then
      if show_all == false and not vim.api.nvim_buf_is_loaded(buf) then
        -- skip unloaded buffers when show_all_buffers == false
      elseif ignore_current and buf == cur_buf then
        -- skip current buffer when ignore_current_buffer == true
      else
        count = count + 1
      end
    end
  end
  return count
end

---Open the Telescope buffer picker from an active editing window
---@param opts? { auto_select?: boolean, auto_select_delay?: number, direction?: "next"|"prev" }
M.open_buffer_picker = function(opts)
  opts = opts or {}
  local cur_ft = vim.bo.filetype
  if cur_ft == "TelescopePrompt" then
    return
  end
  if cur_ft == "TelescopeResults" or cur_ft == "TelescopePreview" then
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "TelescopePrompt" then
        vim.api.nvim_set_current_win(win)
        return
      end
    end
  end

  local has_listed = false
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted then
      has_listed = true
      break
    end
  end
  if not has_listed then
    vim.notify("No open buffers yet", vim.log.levels.INFO, { title = "Buffers" })
    return
  end

  with_telescope(function(builtin)
    local picker_cfg = (
      type(lvim) == "table"
      and lvim.builtin
      and lvim.builtin.telescope
      and lvim.builtin.telescope.pickers
      and lvim.builtin.telescope.pickers.buffers
    ) or {}

    local cur_buf = vim.api.nvim_get_current_buf()
    local eligible_count = count_eligible_buffers(picker_cfg, cur_buf)
    local direction = opts.direction == "prev" and "prev" or "next"
    local ignore_current = picker_cfg.ignore_current_buffer == true

    local default_selection_index = 1
    if eligible_count > 1 then
      if direction == "prev" then
        default_selection_index = eligible_count
      elseif not ignore_current then
        default_selection_index = 2
      end
    end

    local switcher_cfg = get_buffer_switcher_config()
    local delay_ms = type(opts.auto_select_delay) == "number" and opts.auto_select_delay
      or switcher_cfg.auto_select_delay
    local use_auto_select = opts.auto_select == true and switcher_cfg.auto_select and delay_ms > 0

    local picker_opts = {
      default_selection_index = default_selection_index,
      sort_buffers = picker_cfg.sort_buffers or M.sort_buffers_mru,
      selection_strategy = picker_cfg.selection_strategy or "closest",
    }

    if use_auto_select then
      picker_opts.attach_mappings = function(prompt_bufnr, map)
        attach_auto_select_controller(prompt_bufnr, map, delay_ms, direction)
        return true
      end
    elseif direction == "prev" then
      picker_opts.attach_mappings = function(prompt_bufnr)
        local ok_state, action_state = pcall(require, "telescope.actions.state")
        local picker = ok_state and action_state.get_current_picker(prompt_bufnr) or nil
        if picker and picker.register_completion_callback then
          local scrolled = false
          picker:register_completion_callback(function(self)
            if scrolled then
              return
            end
            scrolled = true
            if
              self._selection_row ~= nil
              and self.results_win
              and vim.api.nvim_win_is_valid(self.results_win)
            then
              pcall(vim.api.nvim_win_set_cursor, self.results_win, { self._selection_row + 1, 0 })
            end
          end)
        end
        return true
      end
    end

    builtin.buffers(picker_opts)
  end)
end

---Toggle NvimTree file explorer from any mode, rooted at the current submodule/project
M.toggle_explorer = function()
  local is_visible = false
  local view_mod = package.loaded["nvim-tree.view"]
  if view_mod and view_mod.is_visible then
    is_visible = view_mod.is_visible()
  end

  local target_dir = nil
  if not is_visible then
    target_dir = require("lvim.core.terminal").resolve_project_root()
  end

  M.exit_active_mode()

  local ok_api, api = pcall(require, "nvim-tree.api")
  if not ok_api then
    if vim.fn.exists ":NvimTreeToggle" == 2 then
      vim.cmd "NvimTreeToggle"
    else
      vim.notify("NvimTree is not available", vim.log.levels.WARN)
    end
    return
  end

  local ok_view, view = pcall(require, "nvim-tree.view")
  if ok_view and view.is_visible() then
    api.tree.close()
    return
  end

  local toggle_opts = {}
  local has_target = target_dir and vim.fn.isdirectory(target_dir) == 1
  if has_target then
    local ok_core, core = pcall(require, "nvim-tree.core")
    local current_root = ok_core and core.get_cwd and core.get_cwd() or nil
    if not current_root or current_root ~= target_dir then
      toggle_opts.path = target_dir
    end
  end

  local ok_lib, lib = pcall(require, "nvim-tree.lib")
  local prev_respect = ok_lib and lib.respect_buf_cwd or nil
  if has_target and ok_lib and prev_respect then
    lib.respect_buf_cwd = false
  end
  local ok_toggle, toggle_err = pcall(api.tree.toggle, toggle_opts)
  if has_target and ok_lib and prev_respect ~= nil then
    lib.respect_buf_cwd = prev_respect
  end
  if not ok_toggle then
    vim.notify("Failed to toggle NvimTree: " .. tostring(toggle_err), vim.log.levels.WARN)
    return
  end

  if has_target then
    local ok_core, core = pcall(require, "nvim-tree.core")
    if ok_core and core.get_cwd and core.get_cwd() ~= target_dir then
      pcall(api.tree.change_root, target_dir)
    end
  end
end

---Open Telescope project file finder from an active editing window
M.find_files = function()
  with_telescope(function()
    require("lvim.core.telescope.custom-finders").find_project_files()
  end)
end

---Open Telescope live grep from an active editing window
M.live_grep = function()
  with_telescope(function(builtin)
    builtin.live_grep()
  end)
end

---Open Telescope recent files picker from an active editing window
M.recent_files = function()
  with_telescope(function(builtin)
    builtin.oldfiles()
  end)
end

---Toggle Lazygit floating terminal from any mode
---@param opts? { use_root?: boolean }
M.toggle_lazygit = function(opts)
  require("lvim.core.terminal").lazygit_toggle(opts)
end

---Open a new listed terminal buffer rooted at the current project/submodule
---@param opts? { dir?: string, use_root?: boolean }
M.open_terminal_buffer = function(opts)
  return require("lvim.core.terminal").open_terminal_buffer(opts)
end

---Cycle to next/previous buffer via bufferline with native fallback
---@param direction "next"|"prev"
M.cycle_buffer = function(direction)
  if direction == "prev" then
    if not pcall(vim.cmd, "BufferLineCyclePrev") then
      vim.cmd "bprevious"
    end
  else
    if not pcall(vim.cmd, "BufferLineCycleNext") then
      vim.cmd "bnext"
    end
  end
end

---Reorder current buffer in bufferline if available
---@param direction "next"|"prev"
M.move_buffer = function(direction)
  local cmd = direction == "prev" and "BufferLineMovePrev" or "BufferLineMoveNext"
  if vim.fn.exists(":" .. cmd) == 2 then
    pcall(vim.cmd, cmd)
  end
end

---Toggle between Terminal typing mode and Terminal-Normal (buffer) mode
M.toggle_terminal_normal_mode = function()
  if vim.bo.buftype ~= "terminal" then
    return
  end
  local mode = vim.api.nvim_get_mode().mode
  if mode:sub(1, 1) == "t" then
    M.exit_active_mode()
  else
    vim.cmd "startinsert"
  end
end

---Open the leader Which-Key menu from any mode (e.g. inside terminal/insert)
M.open_leader_menu = function()
  M.exit_active_mode()
  local leader = vim.g.mapleader
  if not leader or leader == "" then
    leader = " "
  end
  vim.schedule(function()
    local ok, wk = pcall(require, "which-key")
    if ok then
      wk.show(leader, { mode = "n", auto = true })
    end
  end)
end

return M
