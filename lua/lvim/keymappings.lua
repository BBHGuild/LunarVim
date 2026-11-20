local M = {}
local Log = require "lvim.core.log"

local generic_opts_any = { noremap = true, silent = true }

local generic_opts = {
  insert_mode = generic_opts_any,
  normal_mode = generic_opts_any,
  visual_mode = generic_opts_any,
  visual_block_mode = generic_opts_any,
  command_mode = generic_opts_any,
  operator_pending_mode = generic_opts_any,
  term_mode = { silent = true },
}

local mode_adapters = {
  insert_mode = "i",
  normal_mode = "n",
  term_mode = "t",
  visual_mode = "v",
  visual_block_mode = "x",
  command_mode = "c",
  operator_pending_mode = "o",
}

---@class Keys
---@field insert_mode table
---@field normal_mode table
---@field terminal_mode table
---@field visual_mode table
---@field visual_block_mode table
---@field command_mode table
---@field operator_pending_mode table

local defaults = {
  insert_mode = {
    ["jj"] = "<Esc>",
    -- Move current line / block with Alt-j/k ala vscode.
    ["<A-j>"] = "<Esc>:m .+1<CR>==gi",
    -- Move current line / block with Alt-j/k ala vscode.
    ["<A-k>"] = "<Esc>:m .-2<CR>==gi",
    ["<C-Tab>"] = "<cmd>lua require('lvim.core.terminal').open_buffer_picker()<CR>",
    ["<C-S-Tab>"] = "<cmd>lua require('lvim.core.terminal').open_buffer_picker()<CR>",
    ["<M-H>"] = "<cmd>BufferLineMovePrev<CR>",
    ["<M-S-h>"] = "<cmd>BufferLineMovePrev<CR>",
    ["<M-L>"] = "<cmd>BufferLineMoveNext<CR>",
    ["<M-S-l>"] = "<cmd>BufferLineMoveNext<CR>",
    ["<C-e>"] = "<cmd>lua require('lvim.core.terminal').toggle_explorer()<CR>",
    ["<C-p>"] = "<cmd>lua require('lvim.core.terminal').find_files()<CR>",
    ["<C-f>"] = "<cmd>lua require('lvim.core.terminal').find_files()<CR>",
    ["<M-f>"] = "<cmd>lua require('lvim.core.terminal').recent_files()<CR>",
    ["<C-s>"] = "<cmd>lua require('lvim.core.terminal').live_grep()<CR>",
    ["<C-g>"] = "<cmd>lua require('lvim.core.terminal').toggle_lazygit()<CR>",
    ["<M-Space>"] = "<cmd>lua require('lvim.core.terminal').open_leader_menu()<CR>",
  },

  normal_mode = {
    -- Window navigation (conflict-free with Antigravity 2.0 host IDE shortcuts)
    -- Native <C-w>h/j/k/l is preserved. Bracket mappings cycle windows:
    ["]w"] = "<C-w>w",
    ["[w"] = "<C-w>W",

    -- Buffer navigation (Shift-h/l, Ctrl-Tab buffer picker, and bracket navigation)
    ["<S-l>"] = "<cmd>lua if pcall(vim.cmd, 'BufferLineCycleNext') then else vim.cmd('bnext') end<CR>",
    ["<S-h>"] = "<cmd>lua if pcall(vim.cmd, 'BufferLineCyclePrev') then else vim.cmd('bprevious') end<CR>",
    ["<M-H>"] = "<cmd>BufferLineMovePrev<CR>",
    ["<M-S-h>"] = "<cmd>BufferLineMovePrev<CR>",
    ["<M-L>"] = "<cmd>BufferLineMoveNext<CR>",
    ["<M-S-l>"] = "<cmd>BufferLineMoveNext<CR>",
    ["<C-Tab>"] = "<cmd>lua require('lvim.core.terminal').open_buffer_picker()<CR>",
    ["<C-S-Tab>"] = "<cmd>lua require('lvim.core.terminal').open_buffer_picker()<CR>",
    ["]b"] = ":bnext<CR>",
    ["[b"] = ":bprevious<CR>",

    -- Quick toggles / IDE shortcuts
    ["<C-e>"] = "<cmd>lua require('lvim.core.terminal').toggle_explorer()<CR>",
    ["<C-p>"] = "<cmd>lua require('lvim.core.terminal').find_files()<CR>",
    ["<C-f>"] = "<cmd>lua require('lvim.core.terminal').find_files()<CR>",
    ["<M-f>"] = "<cmd>lua require('lvim.core.terminal').recent_files()<CR>",
    ["<C-s>"] = "<cmd>lua require('lvim.core.terminal').live_grep()<CR>",
    ["<C-g>"] = "<cmd>lua require('lvim.core.terminal').toggle_lazygit()<CR>",

    -- Resize with arrows
    ["<C-Up>"] = ":resize -2<CR>",
    ["<C-Down>"] = ":resize +2<CR>",
    ["<C-Left>"] = ":vertical resize -2<CR>",
    ["<C-Right>"] = ":vertical resize +2<CR>",

    -- Move current line / block with Alt-j/k a la vscode.
    ["<A-j>"] = ":m .+1<CR>==",
    ["<A-k>"] = ":m .-2<CR>==",

    -- QuickFix
    ["]q"] = ":cnext<CR>",
    ["[q"] = ":cprev<CR>",
    ["<C-q>"] = ":call QuickFixToggle()<CR>",
  },

  term_mode = {
    -- Terminal window navigation (safe with Antigravity 2.0)
    ["<C-w>h"] = "<C-\\><C-N><C-w>h",
    ["<C-w>j"] = "<C-\\><C-N><C-w>j",
    ["<C-w>k"] = "<C-\\><C-N><C-w>k",
    ["<C-w>l"] = "<C-\\><C-N><C-w>l",
    ["<C-w>w"] = "<C-\\><C-N><C-w>w",
    ["<C-w>c"] = "<C-\\><C-N><C-w>c",
    ["<C-w>p"] = "<C-\\><C-N><C-w>p",
    ["<C-Tab>"] = "<cmd>lua require('lvim.core.terminal').open_buffer_picker()<CR>",
    ["<C-S-Tab>"] = "<cmd>lua require('lvim.core.terminal').open_buffer_picker()<CR>",
    ["<M-H>"] = "<cmd>BufferLineMovePrev<CR>",
    ["<M-S-h>"] = "<cmd>BufferLineMovePrev<CR>",
    ["<M-L>"] = "<cmd>BufferLineMoveNext<CR>",
    ["<M-S-l>"] = "<cmd>BufferLineMoveNext<CR>",
    ["<C-e>"] = "<cmd>lua require('lvim.core.terminal').toggle_explorer()<CR>",
    ["<C-p>"] = "<cmd>lua require('lvim.core.terminal').find_files()<CR>",
    ["<C-f>"] = "<cmd>lua require('lvim.core.terminal').find_files()<CR>",
    ["<M-f>"] = "<cmd>lua require('lvim.core.terminal').recent_files()<CR>",
    ["<C-s>"] = "<cmd>lua require('lvim.core.terminal').live_grep()<CR>",
    ["<C-g>"] = "<cmd>lua require('lvim.core.terminal').toggle_lazygit()<CR>",
    ["<C-q>"] = "<C-\\><C-N>:call QuickFixToggle()<CR>",
    ["<M-Space>"] = "<cmd>lua require('lvim.core.terminal').open_leader_menu()<CR>",
    ["<C-n>"] = "<C-\\><C-N>",
    ["<C-\\>"] = "<C-\\><C-N>",
    ["<S-Esc>"] = "<C-\\><C-N>",
    ["<C-Esc>"] = "<C-\\><C-N>",
    ["<M-Esc>"] = "<C-\\><C-N>",
    ["<C-Up>"] = "<C-\\><C-N>:resize -2<CR>i",
    ["<C-Down>"] = "<C-\\><C-N>:resize +2<CR>i",
    ["<C-Left>"] = "<C-\\><C-N>:vertical resize -2<CR>i",
    ["<C-Right>"] = "<C-\\><C-N>:vertical resize +2<CR>i",
  },

  visual_mode = {
    -- Better indenting
    ["<"] = "<gv",
    [">"] = ">gv",
    ["<C-Tab>"] = "<cmd>lua require('lvim.core.terminal').open_buffer_picker()<CR>",
    ["<C-S-Tab>"] = "<cmd>lua require('lvim.core.terminal').open_buffer_picker()<CR>",
    ["<M-H>"] = "<cmd>BufferLineMovePrev<CR>",
    ["<M-S-h>"] = "<cmd>BufferLineMovePrev<CR>",
    ["<M-L>"] = "<cmd>BufferLineMoveNext<CR>",
    ["<M-S-l>"] = "<cmd>BufferLineMoveNext<CR>",
    ["<C-e>"] = "<cmd>lua require('lvim.core.terminal').toggle_explorer()<CR>",
    ["<C-p>"] = "<cmd>lua require('lvim.core.terminal').find_files()<CR>",
    ["<C-f>"] = "<cmd>lua require('lvim.core.terminal').find_files()<CR>",
    ["<M-f>"] = "<cmd>lua require('lvim.core.terminal').recent_files()<CR>",
    ["<C-s>"] = "<cmd>lua require('lvim.core.terminal').live_grep()<CR>",
    ["<C-g>"] = "<cmd>lua require('lvim.core.terminal').toggle_lazygit()<CR>",

    -- ["p"] = '"0p',
    -- ["P"] = '"0P',
  },

  visual_block_mode = {
    -- Move current line / block with Alt-j/k ala vscode.
    ["<A-j>"] = ":m '>+1<CR>gv-gv",
    ["<A-k>"] = ":m '<-2<CR>gv-gv",
  },

  command_mode = {},
}

if vim.fn.has "mac" == 1 then
  defaults.normal_mode["<A-Left>"] = defaults.normal_mode["<C-Left>"]
  defaults.normal_mode["<A-Right>"] = defaults.normal_mode["<C-Right>"]
  Log:debug "Activated mac keymappings"
end

-- Unsets all keybindings defined in keymaps
-- @param keymaps The table of key mappings containing a list per mode (normal_mode, insert_mode, ..)
function M.clear(keymaps)
  local default = M.get_defaults()
  for mode, mappings in pairs(keymaps) do
    local translated_mode = mode_adapters[mode] and mode_adapters[mode] or mode
    for key, _ in pairs(mappings) do
      -- some plugins may override default bindings that the user hasn't manually overriden
      if default[mode][key] ~= nil or (default[translated_mode] ~= nil and default[translated_mode][key] ~= nil) then
        pcall(vim.api.nvim_del_keymap, translated_mode, key)
      end
    end
  end
end

-- Set key mappings individually
-- @param mode The keymap mode, can be one of the keys of mode_adapters
-- @param key The key of keymap
-- @param val Can be form as a mapping or tuple of mapping and user defined opt
function M.set_keymaps(mode, key, val)
  local opt = generic_opts[mode] or generic_opts_any
  if type(val) == "table" then
    opt = val[2]
    val = val[1]
  end
  if val then
    vim.keymap.set(mode, key, val, opt)
  else
    pcall(vim.api.nvim_del_keymap, mode, key)
  end
end

-- Load key mappings for a given mode
-- @param mode The keymap mode, can be one of the keys of mode_adapters
-- @param keymaps The list of key mappings
function M.load_mode(mode, keymaps)
  mode = mode_adapters[mode] or mode
  for k, v in pairs(keymaps) do
    M.set_keymaps(mode, k, v)
  end
end

-- Load key mappings for all provided modes
-- @param keymaps A list of key mappings for each mode
function M.load(keymaps)
  keymaps = keymaps or {}
  for mode, mapping in pairs(keymaps) do
    M.load_mode(mode, mapping)
  end
end

-- Load the default keymappings
function M.load_defaults()
  M.load(M.get_defaults())
  lvim.keys = lvim.keys or {}
  for idx, _ in pairs(defaults) do
    if not lvim.keys[idx] then
      lvim.keys[idx] = {}
    end
  end
end

-- Get the default keymappings
function M.get_defaults()
  return defaults
end

return M
