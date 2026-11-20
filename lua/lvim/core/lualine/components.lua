local conditions = require "lvim.core.lualine.conditions"

local scrollbar_chars = { "__", "▁▁", "▂▂", "▃▃", "▄▄", "▅▅", "▆▆", "▇▇", "██" }

local diff_fallbacks = {
  dark = { added = "#98be65", modified = "#ECBE7B", removed = "#ec5f67" },
  light = { added = "#1a7f37", modified = "#9a6700", removed = "#cf222e" },
}

local diff_hl_candidates = {
  added = { "GitSignsAdd", "Added", "DiagnosticOk" },
  modified = { "GitSignsChange", "Changed", "DiagnosticWarn" },
  removed = { "GitSignsDelete", "Removed", "DiagnosticError" },
}

-- Pre-allocated fg tables updated in-place on ColorScheme to avoid per-redraw allocations
local diff_fg = {
  added = { fg = diff_fallbacks.dark.added },
  modified = { fg = diff_fallbacks.dark.modified },
  removed = { fg = diff_fallbacks.dark.removed },
}

local function resolve_diff_fg(kind)
  for _, group in ipairs(diff_hl_candidates[kind]) do
    local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = group, link = false })
    if ok and hl and hl.fg then
      return string.format("#%06x", hl.fg)
    end
  end
  local bg_key = vim.o.background == "light" and "light" or "dark"
  return diff_fallbacks[bg_key][kind]
end

local function refresh_highlights()
  local added = resolve_diff_fg "added"
  local modified = resolve_diff_fg "modified"
  local removed = resolve_diff_fg "removed"
  local ok_sl, statusline_hl = pcall(vim.api.nvim_get_hl, 0, { name = "StatusLine", link = false })
  local sl_bg = ok_sl and statusline_hl and statusline_hl.bg or nil

  diff_fg.added.fg = added
  diff_fg.modified.fg = modified
  diff_fg.removed.fg = removed

  vim.api.nvim_set_hl(0, "SLDiffAdd", { fg = added, bg = sl_bg })
  vim.api.nvim_set_hl(0, "SLDiffChange", { fg = modified, bg = sl_bg })
  vim.api.nvim_set_hl(0, "SLDiffDelete", { fg = removed, bg = sl_bg })
end

refresh_highlights()

local function diff_source()
  local gitsigns = vim.b.gitsigns_status_dict
  if gitsigns then
    return {
      added = gitsigns.added,
      modified = gitsigns.changed,
      removed = gitsigns.removed,
    }
  end
end

return {
  refresh_highlights = refresh_highlights,
  mode = {
    function()
      return " " .. lvim.icons.ui.Target .. " "
    end,
    padding = { left = 0, right = 0 },
    color = {},
    cond = nil,
  },
  branch = {
    "b:gitsigns_head",
    icon = lvim.icons.git.Branch,
    color = { gui = "bold" },
  },
  filename = {
    "filename",
    color = {},
    cond = nil,
  },
  diff = {
    "diff",
    source = diff_source,
    symbols = {
      added = lvim.icons.git.LineAdded .. " ",
      modified = lvim.icons.git.LineModified .. " ",
      removed = lvim.icons.git.LineRemoved .. " ",
    },
    padding = { left = 2, right = 1 },
    diff_color = {
      added = "SLDiffAdd",
      modified = "SLDiffChange",
      removed = "SLDiffDelete",
    },
    cond = nil,
  },
  python_env = {
    function()
      if vim.bo.filetype ~= "python" then
        return ""
      end
      local venv = os.getenv "CONDA_DEFAULT_ENV" or os.getenv "VIRTUAL_ENV"
      if not venv or venv == "" then
        return ""
      end
      local env_name = vim.fs.basename(venv:gsub("/+$", ""))
      if lvim.use_icons then
        local ok, devicons = pcall(require, "nvim-web-devicons")
        if ok then
          local py_icon = devicons.get_icon ".py"
          if py_icon then
            return string.format(" %s (%s)", py_icon, env_name)
          end
        end
      end
      return string.format(" (%s)", env_name)
    end,
    color = function()
      return diff_fg.added
    end,
    cond = conditions.hide_in_width,
  },
  diagnostics = {
    "diagnostics",
    sources = { "nvim_diagnostic" },
    symbols = {
      error = lvim.icons.diagnostics.BoldError .. " ",
      warn = lvim.icons.diagnostics.BoldWarning .. " ",
      info = lvim.icons.diagnostics.BoldInformation .. " ",
      hint = lvim.icons.diagnostics.BoldHint .. " ",
    },
  },
  treesitter = {
    function()
      return lvim.icons.ui.Tree
    end,
    color = function()
      local buf = vim.api.nvim_get_current_buf()
      local ts = vim.treesitter.highlighter.active[buf]
      return ts and diff_fg.added or diff_fg.removed
    end,
    cond = conditions.hide_in_width,
  },
  lsp = {
    function()
      local buf_clients = vim.lsp.get_clients { bufnr = 0 }
      if #buf_clients == 0 then
        return "LSP Inactive"
      end

      local buf_client_names = {}
      local seen = {}
      local copilot_active = false
      local null_ls_active = false

      local function add_name(name)
        if name and name ~= "" and not seen[name] then
          seen[name] = true
          buf_client_names[#buf_client_names + 1] = name
        end
      end

      for _, client in ipairs(buf_clients) do
        if client.name == "copilot" then
          copilot_active = true
        elseif client.name == "null-ls" then
          null_ls_active = true
        else
          add_name(client.name)
        end
      end

      if null_ls_active and package.loaded["null-ls"] then
        local ok_null, null_ls = pcall(require, "null-ls")
        local ok_svc, services = pcall(require, "lvim.lsp.null-ls.services")
        if ok_null and ok_svc then
          local registered = services.list_registered_providers_names(vim.bo.filetype)
          for _, method in ipairs {
            null_ls.methods.FORMATTING,
            null_ls.methods.DIAGNOSTICS,
            null_ls.methods.DIAGNOSTICS_ON_OPEN,
            null_ls.methods.DIAGNOSTICS_ON_SAVE,
          } do
            for _, name in ipairs(registered[method] or {}) do
              add_name(name)
            end
          end
        end
      end

      local language_servers = #buf_client_names > 0 and ("[" .. table.concat(buf_client_names, ", ") .. "]") or ""
      if copilot_active then
        local prefix = language_servers ~= "" and (language_servers .. " ") or ""
        language_servers = prefix .. "%#SLCopilot#" .. lvim.icons.git.Octoface .. "%*"
      end

      return language_servers ~= "" and language_servers or "LSP Inactive"
    end,
    color = { gui = "bold" },
    cond = conditions.hide_in_width,
  },
  location = { "location" },
  progress = {
    "progress",
    fmt = function()
      return "%P/%L"
    end,
    color = {},
  },
  spaces = {
    function()
      local shiftwidth = vim.api.nvim_get_option_value("shiftwidth", { buf = 0 })
      return lvim.icons.ui.Tab .. " " .. shiftwidth
    end,
    padding = 1,
  },
  encoding = {
    "o:encoding",
    fmt = string.upper,
    color = {},
    cond = conditions.hide_in_width,
  },
  filetype = { "filetype", cond = nil, padding = { left = 1, right = 1 } },
  scrollbar = {
    function()
      local current_line = vim.fn.line "."
      local total_lines = vim.fn.line "$"
      if total_lines <= 0 then
        return scrollbar_chars[1]
      end
      local index = math.ceil((current_line / total_lines) * #scrollbar_chars)
      index = math.max(1, math.min(#scrollbar_chars, index))
      return scrollbar_chars[index]
    end,
    padding = { left = 0, right = 0 },
    color = {},
    cond = nil,
  },
}
