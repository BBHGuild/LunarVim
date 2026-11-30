local M = {}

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

---Open the Telescope buffer picker from an active editing window
M.open_buffer_picker = function()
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
    builtin.buffers()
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
