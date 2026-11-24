local M = {}

local AUX_FILETYPES = {
  NvimTree = true,
  trouble = true,
  Trouble = true,
  lir = true,
  qf = true,
  Outline = true,
  toggleterm = true,
  alpha = true,
  dashboard = true,
  lazy = true,
  mason = true,
  help = true,
  man = true,
  lspinfo = true,
  TelescopePrompt = true,
  TelescopeResults = true,
  TelescopePreview = true,
  ["dap-repl"] = true,
  dapui_scopes = true,
  dapui_breakpoints = true,
  dapui_stacks = true,
  dapui_watches = true,
  dapui_console = true,
  dapui_hover = true,
}

local AUX_BUFTYPES = {
  quickfix = true,
  help = true,
  prompt = true,
}

local WINBAR_EXPR = "%!v:lua.require('lvim.core.split-winbar').render()"
local icon_hl_cache = {}

local function escape_statusline(text)
  return (tostring(text or ""):gsub("%%", "%%%%"))
end

local function is_main_window(win, closing_win)
  if win == closing_win or not vim.api.nvim_win_is_valid(win) then
    return false
  end
  if vim.api.nvim_win_get_config(win).relative ~= "" then
    return false
  end
  local buf = vim.api.nvim_win_get_buf(win)
  if not vim.api.nvim_buf_is_valid(buf) then
    return false
  end
  local ft = vim.bo[buf].filetype
  if AUX_FILETYPES[ft] then
    return false
  end
  local bt = vim.bo[buf].buftype
  if AUX_BUFTYPES[bt] then
    return false
  end
  return true
end

local function list_main_windows(tabpage, closing_win)
  local wins = {}
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tabpage or 0)) do
    if is_main_window(win, closing_win) then
      wins[#wins + 1] = win
    end
  end
  return wins
end

local function resolve_icon_hl(src_hl, bar_hl)
  if not src_hl or src_hl == "" then
    return bar_hl
  end
  local key = src_hl .. "|" .. bar_hl
  if icon_hl_cache[key] then
    return icon_hl_cache[key]
  end

  local src = vim.api.nvim_get_hl(0, { name = src_hl, link = false })
  local bar = vim.api.nvim_get_hl(0, { name = bar_hl, link = false })
  local composite = "LvimSplitWinBarIcon_" .. src_hl:gsub("[^%w_]", "_") .. "_" .. bar_hl
  vim.api.nvim_set_hl(0, composite, {
    fg = src.fg or bar.fg,
    bg = bar.bg,
    ctermfg = src.ctermfg or bar.ctermfg,
    ctermbg = bar.ctermbg,
  })
  icon_hl_cache[key] = composite
  return composite
end

function M.clear_highlight_cache()
  icon_hl_cache = {}
end

local function get_buffer_display(winid, bufnr)
  local raw_name = vim.api.nvim_buf_get_name(bufnr)
  local is_term = vim.bo[bufnr].buftype == "terminal" or raw_name:match "^term://" ~= nil
  local use_icons = lvim and lvim.use_icons ~= false
  local ok_dev, devicons = pcall(require, "nvim-web-devicons")

  if is_term then
    local label = require("lvim.core.terminal").get_terminal_label(bufnr)
    local icon, icon_hl = "", nil
    if use_icons and ok_dev then
      icon, icon_hl = devicons.get_icon("terminal.zsh", "zsh", { default = true })
    end
    return label, icon or "", icon_hl
  end

  if raw_name == "" then
    return "[No Name]", "", nil
  end

  -- Handle gitsigns virtual diff buffers cleanly (e.g. gitsigns://repo/.git//HEAD:path/file.lua)
  local git_ref, git_path = raw_name:match "^gitsigns://.-//([^:]+):(.+)$"
  if git_path then
    local tail = vim.fn.fnamemodify(git_path, ":t")
    local ext = vim.fn.fnamemodify(git_path, ":e")
    local icon, icon_hl = "", nil
    if use_icons and ok_dev then
      icon, icon_hl = devicons.get_icon(tail, ext, { default = true })
    end
    return string.format("%s (%s)", tail, git_ref), icon or "", icon_hl
  end

  local tail = vim.fn.fnamemodify(raw_name, ":t")
  local ext = vim.fn.fnamemodify(raw_name, ":e")
  local label = tail

  -- Disambiguate if another visible main split displays a different file with the same basename
  local tab = vim.api.nvim_win_get_tabpage(winid)
  for _, other_win in ipairs(list_main_windows(tab)) do
    if other_win ~= winid then
      local other_buf = vim.api.nvim_win_get_buf(other_win)
      if other_buf ~= bufnr and vim.bo[other_buf].buftype == "" then
        local other_name = vim.api.nvim_buf_get_name(other_buf)
        if other_name ~= "" and vim.fn.fnamemodify(other_name, ":t") == tail then
          local parent = vim.fn.fnamemodify(raw_name, ":h:t")
          if parent ~= "" and parent ~= "." and parent ~= "/" then
            label = parent .. "/" .. tail
          end
          break
        end
      end
    end
  end

  local icon, icon_hl = "", nil
  if use_icons and ok_dev then
    icon, icon_hl = devicons.get_icon(tail, ext, { default = true })
  end
  return label, icon or "", icon_hl
end

---Render the winbar for the window currently being drawn (`vim.g.statusline_winid`)
---@return string
function M.render()
  local winid = vim.g.statusline_winid
  if not winid or winid == 0 or not vim.api.nvim_win_is_valid(winid) then
    winid = vim.api.nvim_get_current_win()
  end
  local bufnr = vim.api.nvim_win_get_buf(winid)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return ""
  end

  local is_active = winid == vim.api.nvim_get_current_win()
  local bar_hl = is_active and "WinBarActive" or "WinBarInactive"
  local ind_hl = is_active and "WinBarActiveIndicator" or "WinBarInactiveIndicator"
  local mod_hl = is_active and "WinBarActiveModified" or "WinBarInactiveModified"

  if vim.fn.hlexists(bar_hl) == 0 then
    bar_hl = is_active and "WinBar" or "WinBarNC"
  end
  if vim.fn.hlexists(ind_hl) == 0 then
    ind_hl = bar_hl
  end
  if vim.fn.hlexists(mod_hl) == 0 then
    mod_hl = bar_hl
  end

  local indicator = (lvim and lvim.icons and lvim.icons.ui and lvim.icons.ui.BoldLineLeft) or "▎"
  local label, icon, src_icon_hl = get_buffer_display(winid, bufnr)

  local parts = {
    "%#",
    ind_hl,
    "#",
    indicator,
    "%#",
    bar_hl,
    "# ",
  }

  if icon ~= "" then
    local icon_hl = resolve_icon_hl(src_icon_hl, bar_hl)
    parts[#parts + 1] = "%#" .. icon_hl .. "#" .. escape_statusline(icon) .. "%#" .. bar_hl .. "# "
  end

  parts[#parts + 1] = escape_statusline(label)

  if vim.bo[bufnr].buftype == "" and vim.bo[bufnr].modified then
    local dot = (lvim and lvim.icons and lvim.icons.ui and lvim.icons.ui.Circle) or "●"
    parts[#parts + 1] = " %#" .. mod_hl .. "#" .. dot .. "%#" .. bar_hl .. "#"
  elseif vim.bo[bufnr].buftype == "" and vim.bo[bufnr].readonly then
    local lock = (lvim and lvim.icons and lvim.icons.ui and lvim.icons.ui.Lock) or "[RO]"
    parts[#parts + 1] = " " .. escape_statusline(lock)
  end

  parts[#parts + 1] = " %="
  return table.concat(parts)
end

---Refresh split winbars in the current tabpage:
---Shown with constant 1-line height on all main splits (files & terminals) when 2+ splits exist,
---and hidden when only 1 main window is open.
---@param closing_win? integer
function M.refresh(closing_win)
  if lvim and lvim.builtin and lvim.builtin.breadcrumbs and lvim.builtin.breadcrumbs.active then
    return
  end

  local main_wins = list_main_windows(0, closing_win)
  local show = #main_wins >= 2
  local is_main = {}
  for _, win in ipairs(main_wins) do
    is_main[win] = true
  end

  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if win ~= closing_win and vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_config(win).relative == "" then
      local target = (show and is_main[win]) and WINBAR_EXPR or ""
      if vim.wo[win].winbar ~= target then
        pcall(vim.api.nvim_set_option_value, "winbar", target, { win = win, scope = "local" })
      end
    end
  end
end

function M.setup()
  local group = vim.api.nvim_create_augroup("LvimSplitWinBar", { clear = true })

  vim.api.nvim_create_autocmd({ "VimEnter", "WinNew", "WinEnter", "BufWinEnter", "TabEnter", "TermOpen", "FileType" }, {
    group = group,
    callback = function()
      M.refresh()
    end,
  })

  vim.api.nvim_create_autocmd("WinClosed", {
    group = group,
    callback = function(args)
      local closing_win = tonumber(args.match)
      M.refresh(closing_win)
      vim.schedule(function()
        M.refresh()
      end)
    end,
  })

  vim.api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = function()
      M.clear_highlight_cache()
    end,
  })

  vim.api.nvim_create_autocmd("OptionSet", {
    group = group,
    pattern = "background",
    callback = function()
      M.clear_highlight_cache()
    end,
  })

  M.refresh()
end

M.WINBAR_EXPR = WINBAR_EXPR

return M
