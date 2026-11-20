local M = {
  banner = {
    "",
    [[    __                          _    ___         ]],
    [[   / /   __  ______  ____ _____| |  / (_)___ ___ ]],
    [[  / /   / / / / __ \/ __ `/ ___/ | / / / __ `__ \]],
    [[ / /___/ /_/ / / / / /_/ / /   | |/ / / / / / / /]],
    [[/_____/\__,_/_/ /_/\__,_/_/    |___/_/_/ /_/ /_/ ]],
  },
}

local fmt = string.format
local text = require "lvim.interface.text"
local lsp_utils = require "lvim.lsp.utils"

local function str_list(list)
  return #list == 1 and list[1] or fmt("[%s]", table.concat(list, ", "))
end

local function make_formatters_info(ft)
  local ok, null_formatters = pcall(require, "lvim.lsp.null-ls.formatters")
  local registered_formatters = ok and null_formatters.list_registered(ft) or {}
  local supported_formatters = ok and null_formatters.list_supported(ft) or {}
  local section = {
    "Formatters info",
    fmt(
      "* Active: %s%s",
      table.concat(registered_formatters, " " .. lvim.icons.ui.BoxChecked .. " , "),
      #registered_formatters > 0 and " " .. lvim.icons.ui.BoxChecked .. " " or ""
    ),
    fmt("* Supported: %s", str_list(supported_formatters)),
  }

  return section, registered_formatters
end

local function make_code_actions_info(ft)
  local ok, null_actions = pcall(require, "lvim.lsp.null-ls.code_actions")
  local registered_actions = ok and null_actions.list_registered(ft) or {}
  local section = {
    "Code actions info",
    fmt(
      "* Active: %s%s",
      table.concat(registered_actions, " " .. lvim.icons.ui.BoxChecked .. " , "),
      #registered_actions > 0 and " " .. lvim.icons.ui.BoxChecked .. " " or ""
    ),
  }

  return section, registered_actions
end

local function make_linters_info(ft)
  local ok, null_linters = pcall(require, "lvim.lsp.null-ls.linters")
  local supported_linters = ok and null_linters.list_supported(ft) or {}
  local registered_linters = ok and null_linters.list_registered(ft) or {}
  local section = {
    "Linters info",
    fmt(
      "* Active: %s%s",
      table.concat(registered_linters, " " .. lvim.icons.ui.BoxChecked .. " , "),
      #registered_linters > 0 and " " .. lvim.icons.ui.BoxChecked .. " " or ""
    ),
    fmt("* Supported: %s", str_list(supported_linters)),
  }

  return section, registered_linters
end

local function tbl_set_highlight(terms, highlight_group)
  for _, v in ipairs(terms) do
    local escaped = vim.fn.escape(v, [[\.^$*~[]])
    vim.fn.matchadd(highlight_group, escaped .. "[ ,│']")
    vim.fn.matchadd(highlight_group, ", " .. escaped)
  end
end

local function make_client_info(client)
  if client.name == "null-ls" then
    return
  end
  local client_enabled_caps = lsp_utils.get_client_capabilities(client.id)
  local name = client.name
  local id = client.id
  local filetypes = lsp_utils.get_supported_filetypes(name)
  local attached_buffers_list = str_list(vim.lsp.get_buffers_by_client_id(client.id))
  local root_dir = (client.config and client.config.root_dir) or "N/A"
  local client_info = {
    fmt("* name:                      %s", name),
    fmt("* id:                        %s", tostring(id)),
    fmt("* supported filetype(s):     %s", str_list(filetypes)),
    fmt("* attached buffers:          %s", tostring(attached_buffers_list)),
    fmt("* root_dir:                  %s", tostring(root_dir)),
  }
  if client_enabled_caps and not vim.tbl_isempty(client_enabled_caps) then
    local caps_text = "* capabilities:              "
    local caps_text_len = caps_text:len()
    local enabled_caps = text.format_table(client_enabled_caps, 3, " | ")
    enabled_caps = text.shift_right(enabled_caps, caps_text_len)
    enabled_caps[1] = fmt("%s%s", caps_text, enabled_caps[1]:sub(caps_text_len + 1))
    vim.list_extend(client_info, enabled_caps)
  end

  return client_info
end

local function make_auto_lsp_info(ft)
  local skipped_filetypes = lvim.lsp.automatic_configuration.skipped_filetypes
  local skipped_servers = lvim.lsp.automatic_configuration.skipped_servers
  local info_lines = { "Automatic LSP info" }

  if vim.tbl_contains(skipped_filetypes, ft) then
    vim.list_extend(info_lines, { "* Status: disabled for " .. ft })
    return info_lines
  end

  local supported = lsp_utils.get_supported_servers { filetype = ft }
  local skipped = vim.tbl_filter(function(name)
    return vim.tbl_contains(supported, name)
  end, skipped_servers)

  if #skipped == 0 then
    return { "" }
  end

  vim.list_extend(info_lines, { fmt("* Skipped servers: %s", str_list(skipped)) })

  return info_lines
end

function M.toggle_popup(ft)
  local clients = vim.lsp.get_clients()
  local bufnr = vim.api.nvim_get_current_buf()
  local is_treesitter_active = vim.treesitter.highlighter.active[bufnr] ~= nil and "active" or "inactive"
  local header = {
    "Buffer info",
    fmt("* filetype:                %s", ft),
    fmt("* bufnr:                   %s", bufnr),
    fmt("* treesitter status:       %s", is_treesitter_active),
  }

  local lsp_info = {
    "Active client(s)",
  }

  for _, client in ipairs(clients) do
    local client_info = make_client_info(client)
    if client_info then
      vim.list_extend(lsp_info, client_info)
    end
  end

  local auto_lsp_info = make_auto_lsp_info(ft)
  local formatters_info, registered_formatters = make_formatters_info(ft)
  local linters_info, registered_linters = make_linters_info(ft)
  local code_actions_info, registered_actions = make_code_actions_info(ft)

  local content_provider = function(popup)
    local content = {}

    for _, section in ipairs {
      M.banner,
      { "" },
      { "" },
      header,
      { "" },
      lsp_info,
      { "" },
      auto_lsp_info,
      { "" },
      formatters_info,
      { "" },
      linters_info,
      { "" },
      code_actions_info,
    } do
      vim.list_extend(content, section)
    end

    return text.align_left(popup, content, 0.5)
  end

  local function set_syntax_hl()
    vim.api.nvim_set_hl(0, "LvimInfoIdentifier", { bold = true })
    vim.api.nvim_set_hl(0, "LvimInfoHeader", { link = "Type" })
    vim.fn.matchadd("LvimInfoHeader", "Buffer info")
    vim.fn.matchadd("LvimInfoHeader", "Active client(s)")
    vim.fn.matchadd("LvimInfoHeader", "Formatters info")
    vim.fn.matchadd("LvimInfoHeader", "Linters info")
    vim.fn.matchadd("LvimInfoHeader", "Code actions info")
    vim.fn.matchadd("LvimInfoHeader", "Automatic LSP info")
    if ft and ft ~= "" then
      vim.fn.matchadd("LvimInfoIdentifier", " " .. vim.fn.escape(ft, [[\.^$*~[]]) .. "$")
    end
    vim.fn.matchadd("String", "true")
    vim.fn.matchadd("String", "active")
    vim.fn.matchadd("String", lvim.icons.ui.BoxChecked)
    vim.fn.matchadd("Boolean", "inactive")
    vim.fn.matchadd("Error", "false")
    tbl_set_highlight(registered_formatters, "LvimInfoIdentifier")
    tbl_set_highlight(registered_linters, "LvimInfoIdentifier")
    tbl_set_highlight(registered_actions, "LvimInfoIdentifier")
  end

  local Popup = require("lvim.interface.popup"):new {
    win_opts = { number = false },
    buf_opts = { modifiable = false, filetype = "lspinfo" },
  }
  Popup:display(content_provider)
  set_syntax_hl()

  return Popup
end

return M
