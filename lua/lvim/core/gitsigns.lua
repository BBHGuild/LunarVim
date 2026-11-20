local M = {}

M.config = function()
  lvim.builtin.gitsigns = {
    active = true,
    on_config_done = nil,
    opts = {
      signs = {
        add = {
          hl = "GitSignsAdd",
          text = lvim.icons.ui.BoldLineLeft,
          numhl = "GitSignsAddNr",
          linehl = "GitSignsAddLn",
        },
        change = {
          hl = "GitSignsChange",
          text = lvim.icons.ui.BoldLineLeft,
          numhl = "GitSignsChangeNr",
          linehl = "GitSignsChangeLn",
        },
        delete = {
          hl = "GitSignsDelete",
          text = lvim.icons.ui.Triangle,
          numhl = "GitSignsDeleteNr",
          linehl = "GitSignsDeleteLn",
        },
        topdelete = {
          hl = "GitSignsDelete",
          text = lvim.icons.ui.Triangle,
          numhl = "GitSignsDeleteNr",
          linehl = "GitSignsDeleteLn",
        },
        changedelete = {
          hl = "GitSignsChange",
          text = lvim.icons.ui.BoldLineLeft,
          numhl = "GitSignsChangeNr",
          linehl = "GitSignsChangeLn",
        },
      },
      signcolumn = true,
      numhl = false,
      linehl = false,
      word_diff = false,
      watch_gitdir = {
        follow_files = true,
      },
      attach_to_untracked = true,
      current_line_blame = false, -- Toggle with `:Gitsigns toggle_current_line_blame`
      current_line_blame_opts = {
        virt_text = true,
        virt_text_pos = "eol", -- 'eol' | 'overlay' | 'right_align'
        delay = 1000,
        ignore_whitespace = false,
      },
      current_line_blame_formatter = "<author>, <author_time:%Y-%m-%d> - <summary>",
      sign_priority = 6,
      status_formatter = nil, -- Use default
      update_debounce = 200,
      max_file_length = 40000,
      preview_config = {
        -- Options passed to nvim_open_win
        border = "rounded",
        style = "minimal",
        relative = "cursor",
        row = 0,
        col = 1,
      },
    },
  }
end

M.setup = function()
  local ok, gitsigns = pcall(require, "gitsigns")
  if not ok then
    return
  end

  gitsigns.setup(lvim.builtin.gitsigns.opts)
  if lvim.builtin.gitsigns.on_config_done then
    lvim.builtin.gitsigns.on_config_done(gitsigns)
  end
end

local function resolve_gitsigns_file(bname)
  local _, _, root_path, _, rel_path = bname:find [[^gitsigns://(.*)/%.git/(.*):(.*)]]
  if root_path and rel_path and rel_path ~= "" then
    local full = root_path .. "/" .. rel_path
    if vim.fn.filereadable(full) == 1 then
      return full
    end
  end
  if rel_path and rel_path ~= "" and vim.fn.filereadable(rel_path) == 1 then
    return rel_path
  end
  return nil
end

M.close_diff = function()
  local aux_ft = require("lvim.core.navigation").AUX_FILETYPES
  local wins = vim.api.nvim_tabpage_list_wins(0)
  local gitsigns_wins = {}
  local other_diff_wins = {}
  local other_normal_wins = {}

  for _, w in ipairs(wins) do
    if vim.api.nvim_win_is_valid(w) and vim.api.nvim_win_get_config(w).relative == "" then
      local b = vim.api.nvim_win_get_buf(w)
      local bname = vim.api.nvim_buf_get_name(b)
      local ft = vim.bo[b].filetype
      local bt = vim.bo[b].buftype
      if vim.startswith(bname, "gitsigns://") then
        table.insert(gitsigns_wins, w)
      else
        if vim.wo[w].diff then
          table.insert(other_diff_wins, w)
        end
        if not aux_ft[ft] and bt == "" then
          table.insert(other_normal_wins, w)
        end
      end
    end
  end

  if #gitsigns_wins == 0 then
    return false
  end

  local cur_win = vim.api.nvim_get_current_win()
  if vim.tbl_contains(gitsigns_wins, cur_win) then
    if #other_diff_wins > 0 and vim.api.nvim_win_is_valid(other_diff_wins[1]) then
      vim.api.nvim_set_current_win(other_diff_wins[1])
    elseif #other_normal_wins > 0 and vim.api.nvim_win_is_valid(other_normal_wins[1]) then
      vim.api.nvim_set_current_win(other_normal_wins[1])
    else
      local bname = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(cur_win))
      local target = resolve_gitsigns_file(bname)
      vim.cmd "diffoff"
      if target then
        vim.cmd.edit(target)
      end
      return true
    end
  end

  for _, w in ipairs(gitsigns_wins) do
    if vim.api.nvim_win_is_valid(w) and #vim.api.nvim_tabpage_list_wins(0) > 1 then
      pcall(vim.api.nvim_win_close, w, true)
    end
  end

  for _, w in ipairs(other_diff_wins) do
    if vim.api.nvim_win_is_valid(w) then
      pcall(vim.api.nvim_win_call, w, function()
        vim.cmd "diffoff"
      end)
    end
  end

  return true
end

M.toggle_diff = function(base)
  if M.close_diff() then
    return
  end
  local bname = vim.api.nvim_buf_get_name(0)
  if vim.startswith(bname, "gitsigns://") then
    return
  end
  local ok, gitsigns = pcall(require, "gitsigns")
  if ok then
    gitsigns.diffthis(base or "HEAD")
  end
end

return M
