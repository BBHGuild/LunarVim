local M = {}

M.AUX_FILETYPES = {
  NvimTree = true,
  trouble = true,
  lir = true,
  qf = true,
  Outline = true,
  toggleterm = true,
}

local NORMAL_ESC = vim.api.nvim_replace_termcodes("<Esc>", true, false, true)
local STOPINSERT_MODES = {
  t = true,
  i = true,
  R = true,
}
local VISUAL_SELECT_MODES = {
  v = true,
  V = true,
  ["\22"] = true,
  s = true,
  S = true,
  ["\19"] = true,
}

local MRU_AUGROUP = "lvim_buffer_mru"

local mru_seq = 0
local mru_visited = {}
local mru_sort_cache = nil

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

---Exit terminal, insert, replace, visual, or select mode safely.
---Terminal/Insert/Replace modes run inside nested C `state_enter()` loops (`terminal_enter` /
---`insert_enter`), where `nvim_feedkeys(..., "nx", false)` mutates `State` to `MODE_NORMAL`
---without unwinding the outer loop — leaving Terminal mode trapped in a corrupted `nt` state
---that expands Normal-mode mappings (e.g. `Y` -> `y$`, `<Space>` -> leader) into the PTY.
---Using `:stopinsert` cleanly unwinds those loops on return to the event loop.
M.exit_active_mode = function()
  local mode = vim.api.nvim_get_mode().mode
  local prefix = mode:sub(1, 1)
  if STOPINSERT_MODES[prefix] then
    vim.cmd "stopinsert"
  elseif VISUAL_SELECT_MODES[prefix] then
    vim.api.nvim_feedkeys(NORMAL_ESC, "nx", false)
  end
end

---Exit any active input/selection mode and invoke `fn` once Neovim has unwound to Normal mode.
---When called from Terminal/Insert/Replace mode, schedules `fn` after `:stopinsert` so
---`terminal_enter()` / `insert_enter()` finishes unwinding before `fn` runs (preventing
---subsequent `:startinsert` calls in pickers/floats from being cancelled).
---@param fn fun()
M.run_after_mode_exit = function(fn)
  local prefix = vim.api.nvim_get_mode().mode:sub(1, 1)
  if STOPINSERT_MODES[prefix] then
    vim.cmd "stopinsert"
    vim.schedule(fn)
    return
  end
  if VISUAL_SELECT_MODES[prefix] then
    vim.api.nvim_feedkeys(NORMAL_ESC, "nx", false)
  end
  fn()
end

---Move focus out of floating or auxiliary windows into a main editing window.
---Exits insert/replace/visual/select modes, while preserving Terminal mode (`t`) by default
---so terminal-to-terminal buffer switches (e.g. `<M-1..9>`, `<C-Tab>`, `<C-S-Tab>`) stay
---cleanly inside `terminal_enter()` and terminal-to-file switches unwind automatically via
---Neovim's `terminal_check()`.
---@param opts? { exit_terminal?: boolean }
M.focus_main_window = function(opts)
  local exit_terminal = opts and opts.exit_terminal == true
  local prefix = vim.api.nvim_get_mode().mode:sub(1, 1)
  if prefix ~= "t" or exit_terminal then
    M.exit_active_mode()
  end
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
  M.run_after_mode_exit(function()
    M.focus_main_window { exit_terminal = true }
    fn(builtin)
  end)
end

local function focus_existing_telescope_prompt()
  local cur_ft = vim.bo.filetype
  if cur_ft == "TelescopePrompt" then
    return true
  end
  if cur_ft == "TelescopeResults" or cur_ft == "TelescopePreview" then
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "TelescopePrompt" then
        vim.api.nvim_set_current_win(win)
        return true
      end
    end
  end
  return false
end

---Immediately switch to the most recently used other listed buffer
---@return boolean switched
M.switch_recent_buffer = function()
  if focus_existing_telescope_prompt() then
    return false
  end

  M.focus_main_window()

  local cur_buf = vim.api.nvim_get_current_buf()
  local listed_count = 0
  local candidates = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if is_trackable_buffer(buf) then
      listed_count = listed_count + 1
      if buf ~= cur_buf then
        candidates[#candidates + 1] = buf
      end
    end
  end

  if listed_count == 0 then
    vim.notify("No open buffers yet", vim.log.levels.INFO, { title = "Buffers" })
    return false
  end
  if #candidates == 0 then
    return false
  end

  table.sort(candidates, M.sort_buffers_mru)
  local target = candidates[1]
  if target and vim.api.nvim_buf_is_valid(target) then
    return pcall(vim.api.nvim_set_current_buf, target)
  end
  return false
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

---Open the Telescope buffer picker ordered by most recent usage
M.open_buffer_picker = function()
  if focus_existing_telescope_prompt() then
    return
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
    local ignore_current = picker_cfg.ignore_current_buffer == true
    local default_selection_index = (eligible_count > 1 and not ignore_current) and 2 or 1

    builtin.buffers {
      default_selection_index = default_selection_index,
      sort_buffers = picker_cfg.sort_buffers or M.sort_buffers_mru,
      selection_strategy = picker_cfg.selection_strategy or "closest",
    }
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

  local function do_toggle()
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

  -- Closing the sidebar while typing in a terminal keeps focus on the terminal:
  -- avoid leaving Terminal mode unnecessarily.
  if is_visible and vim.api.nvim_get_mode().mode:sub(1, 1) == "t" then
    do_toggle()
    return
  end

  M.run_after_mode_exit(do_toggle)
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
---@return boolean switched
M.cycle_buffer = function(direction)
  if focus_existing_telescope_prompt() then
    return false
  end

  M.focus_main_window()

  if direction == "prev" then
    if vim.fn.exists ":BufferLineCyclePrev" == 2 and pcall(vim.cmd, "BufferLineCyclePrev") then
      return true
    end
    return pcall(vim.cmd, "bprevious")
  else
    if vim.fn.exists ":BufferLineCycleNext" == 2 and pcall(vim.cmd, "BufferLineCycleNext") then
      return true
    end
    return pcall(vim.cmd, "bnext")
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
