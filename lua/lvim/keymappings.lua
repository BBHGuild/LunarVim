local M = {}
local Log = require "lvim.core.log"

local default_opts = { noremap = true, silent = true }

local mode_adapters = {
  insert_mode = "i",
  normal_mode = "n",
  term_mode = "t",
  visual_mode = "v",
  visual_block_mode = "x",
  command_mode = "c",
  operator_pending_mode = "o",
}

local reverse_mode_adapters = {}
for long_name, short_name in pairs(mode_adapters) do
  reverse_mode_adapters[short_name] = long_name
end

local function nav(fn_name)
  return function()
    require("lvim.core.navigation")[fn_name]()
  end
end

---@class Keys
---@field insert_mode table
---@field normal_mode table
---@field term_mode table
---@field visual_mode table
---@field visual_block_mode table
---@field command_mode table
---@field operator_pending_mode table

local defaults = {
  insert_mode = {
    ["jj"] = "<Esc>",
    -- Move current line / block with Alt-j/k ala vscode.
    ["<A-j>"] = "<Esc>:m .+1<CR>==gi",
    ["<A-k>"] = "<Esc>:m .-2<CR>==gi",
    ["<M-Space>"] = nav "open_leader_menu",
  },

  normal_mode = {
    -- Window navigation (conflict-free with Antigravity 2.0 host IDE shortcuts)
    -- Native <C-w>h/j/k/l is preserved. Bracket mappings cycle windows:
    ["]w"] = "<C-w>w",
    ["[w"] = "<C-w>W",

    -- Buffer navigation
    ["<S-l>"] = function()
      require("lvim.core.navigation").cycle_buffer "next"
    end,
    ["<S-h>"] = function()
      require("lvim.core.navigation").cycle_buffer "prev"
    end,
    ["]b"] = ":bnext<CR>",
    ["[b"] = ":bprevious<CR>",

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
    ["<C-q>"] = function()
      require("lvim.core.commands").toggle_quickfix()
    end,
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
    ["<C-q>"] = function()
      require("lvim.core.navigation").exit_active_mode()
      require("lvim.core.commands").toggle_quickfix()
    end,
    ["<M-Space>"] = nav "open_leader_menu",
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
  },

  visual_block_mode = {
    -- Move current line / block with Alt-j/k ala vscode.
    ["<A-j>"] = ":m '>+1<CR>gv-gv",
    ["<A-k>"] = ":m '<-2<CR>gv-gv",
  },

  command_mode = {},

  operator_pending_mode = {},
}

local cross_mode_shortcuts = {
  ["<C-Tab>"] = function()
    require("lvim.core.navigation").open_buffer_picker { auto_select = true, direction = "next" }
  end,
  ["<C-S-Tab>"] = function()
    require("lvim.core.navigation").open_buffer_picker { auto_select = true, direction = "prev" }
  end,
  ["<M-H>"] = function()
    require("lvim.core.navigation").move_buffer "prev"
  end,
  ["<M-L>"] = function()
    require("lvim.core.navigation").move_buffer "next"
  end,
  ["<C-e>"] = nav "toggle_explorer",
  ["<C-p>"] = nav "find_files",
  ["<M-f>"] = nav "recent_files",
  ["<C-s>"] = nav "live_grep",
  ["<C-g>"] = nav "toggle_lazygit",
  ["<C-t>"] = nav "open_terminal_buffer",
}

local default_descriptions = {
  ["<A-j>"] = "Move line down",
  ["<A-k>"] = "Move line up",
  ["<M-Space>"] = "Open leader menu",
  ["<M-Esc>"] = "Exit terminal mode",
  ["<C-Esc>"] = "Exit terminal mode",
  ["<S-Esc>"] = "Exit terminal mode",
  ["<C-Up>"] = "Shrink window height",
  ["<C-Down>"] = "Grow window height",
  ["<C-Left>"] = "Shrink window width",
  ["<C-Right>"] = "Grow window width",
  ["<C-q>"] = "Toggle quickfix",
  ["<C-Tab>"] = "Buffer picker",
  ["<C-S-Tab>"] = "Buffer picker",
  ["<M-H>"] = "Move buffer prev",
  ["<M-L>"] = "Move buffer next",
  ["<C-e>"] = "Toggle explorer",
  ["<C-p>"] = "Find files",
  ["<M-f>"] = "Recent files",
  ["<C-s>"] = "Live grep",
  ["<C-g>"] = "Toggle Lazygit",
  ["<C-t>"] = "New terminal buffer",
  ["<C-w>h"] = "Window left",
  ["<C-w>j"] = "Window down",
  ["<C-w>k"] = "Window up",
  ["<C-w>l"] = "Window right",
  ["<C-w>w"] = "Next window",
  ["<C-w>c"] = "Close window",
  ["<C-w>p"] = "Previous window",
}

-- Register cross-mode IDE shortcuts on visual_block_mode ("x", visual-only) rather than
-- visual_mode ("v") so LuaSnip Select mode stays clean.
for _, mode in ipairs { "insert_mode", "normal_mode", "term_mode", "visual_block_mode" } do
  for key, rhs in pairs(cross_mode_shortcuts) do
    defaults[mode][key] = rhs
  end
end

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
    local translated_mode = mode_adapters[mode] or mode
    local mode_defaults = default[mode] or default[reverse_mode_adapters[mode] or ""]
    if mode_defaults then
      for key, _ in pairs(mappings) do
        -- some plugins may override default bindings that the user hasn't manually overriden
        if mode_defaults[key] ~= nil then
          pcall(vim.api.nvim_del_keymap, translated_mode, key)
        end
      end
    end
  end
end

-- Set key mappings individually
-- @param mode The keymap mode, can be one of the keys of mode_adapters
-- @param key The key of keymap
-- @param val Can be form as a mapping or tuple of mapping and user defined opt
function M.set_keymaps(mode, key, val)
  local opt = default_opts
  if type(val) == "table" then
    opt = vim.tbl_extend("force", default_opts, val[2] or {})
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
  for mode, mapping in pairs(M.get_defaults()) do
    local translated_mode = mode_adapters[mode] or mode
    for k, v in pairs(mapping) do
      local desc = default_descriptions[k]
      if desc and type(v) ~= "table" then
        M.set_keymaps(translated_mode, k, { v, { desc = desc } })
      else
        M.set_keymaps(translated_mode, k, v)
      end
    end
  end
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
