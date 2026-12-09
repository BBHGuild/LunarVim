local M = {}

local applied = false
local float_guard_applied = false

local TYPE_ALIASES = {
  b = "boolean",
  c = "callable",
  f = "function",
  n = "number",
  s = "string",
  t = "table",
}

local CLIENT_METHODS = {
  "request",
  "request_sync",
  "notify",
  "cancel_request",
  "stop",
  "is_stopped",
  "supports_method",
}

local function resolve_bufnr(bufnr)
  if not bufnr or bufnr == 0 then
    return vim.api.nvim_get_current_buf()
  end
  return bufnr
end

local function default_position_encoding(bufnr)
  local clients = vim.lsp.get_clients { bufnr = bufnr }
  return (clients[1] and clients[1].offset_encoding) or "utf-16"
end

---Prevent Neovim's `win_new_float()` from temporarily inheriting and expanding an active
---terminal buffer's `libvterm` dimensions when opening a floating window larger than the
---current terminal window. Without this guard, opening a full-screen float (e.g. LazyGit)
---or a wide/tall float from a split terminal resizes the underlying terminal's `libvterm`
---up and back down, reflowing full-width lines and desyncing non-alt-screen TUIs (like agy).
local function install_terminal_float_guard()
  if float_guard_applied then
    return
  end
  float_guard_applied = true

  local orig_open_win = vim.api.nvim_open_win
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.api.nvim_open_win = function(buf, enter, config)
    if type(config) ~= "table" or not config.relative or config.relative == "" or config.external == true then
      return orig_open_win(buf, enter, config)
    end

    local cur_win = vim.api.nvim_get_current_win()
    local cur_buf = vim.api.nvim_win_is_valid(cur_win) and vim.api.nvim_win_get_buf(cur_win) or 0
    if
      buf == 0
      or buf == cur_buf
      or cur_buf == 0
      or not vim.api.nvim_buf_is_valid(cur_buf)
      or vim.bo[cur_buf].buftype ~= "terminal"
    then
      return orig_open_win(buf, enter, config)
    end

    local info = vim.fn.getwininfo(cur_win)[1]
    local cur_h = math.max(1, vim.api.nvim_win_get_height(cur_win) - (info and info.winbar or 0))
    local cur_w = math.max(1, vim.api.nvim_win_get_width(cur_win) - (info and info.textoff or 0))
    local req_h = type(config.height) == "number" and config.height or cur_h
    local req_w = type(config.width) == "number" and config.width or cur_w
    if req_h <= cur_h and req_w <= cur_w then
      return orig_open_win(buf, enter, config)
    end

    local init_cfg = vim.tbl_extend("force", {}, config)
    init_cfg.height = math.max(1, math.min(req_h, cur_h))
    init_cfg.width = math.max(1, math.min(req_w, cur_w))
    local win = orig_open_win(buf, enter, init_cfg)
    if win and win ~= 0 and vim.api.nvim_win_is_valid(win) then
      local resize_cfg = vim.tbl_extend("force", {}, config)
      resize_cfg.noautocmd = nil
      local ok = pcall(vim.api.nvim_win_set_config, win, resize_cfg)
      if not ok then
        pcall(vim.api.nvim_win_set_config, win, { width = req_w, height = req_h })
      end
    end
    return win
  end
end

---Install Neovim 0.11+ compatibility shims for pinned third-party plugins.
---Idempotent and no-op for 0.11-only shims on Neovim 0.10.
function M.setup()
  install_terminal_float_guard()
  if applied or vim.fn.has "nvim-0.11" ~= 1 then
    return
  end
  applied = true

  -- Legacy single-table vim.validate({ name = { val, validator, opt_or_msg, msg } })
  -- Used by pinned plugins (toggleterm, lualine, nlsp-settings, mason, gitsigns,
  -- telescope, nvim-lspconfig, LuaSnip, alpha-nvim, nvim-tree, plenary, cmp-*, etc.)
  local orig_validate = vim.validate
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.validate = function(name, value, validator, optional, message)
    if validator ~= nil then
      return orig_validate(name, value, validator, optional, message)
    elseif type(name) == "table" then
      for k, spec in pairs(name) do
        if type(spec) == "table" then
          local v_type = spec[2]
          if type(v_type) == "string" then
            v_type = TYPE_ALIASES[v_type] or v_type
          elseif type(v_type) == "table" then
            local mapped = {}
            for i, t in ipairs(v_type) do
              mapped[i] = TYPE_ALIASES[t] or t
            end
            v_type = mapped
          end
          orig_validate(k, spec[1], v_type, spec[3], spec[4])
        end
      end
      return
    end
    return orig_validate(name, value, validator, optional, message)
  end

  if vim.islist then
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.tbl_islist = vim.islist
  end

  if vim.iter then
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.tbl_flatten = function(t)
      return vim.iter(t):flatten(math.huge):totable()
    end
  end

  if vim.lsp and vim.lsp.get_clients then
    if vim.lsp.start then
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.lsp.start_client = function(config)
        return vim.lsp.start(config, {
          attach = false,
          reuse_client = function()
            return false
          end,
        })
      end
    end

    ---@diagnostic disable-next-line: duplicate-set-field
    vim.lsp.get_active_clients = vim.lsp.get_clients

    ---@diagnostic disable-next-line: duplicate-set-field
    vim.lsp.buf_get_clients = function(bufnr)
      local result = {}
      for _, client in ipairs(vim.lsp.get_clients { bufnr = bufnr or vim.api.nvim_get_current_buf() }) do
        result[client.id] = client
      end
      return result
    end

    ---@diagnostic disable-next-line: duplicate-set-field
    vim.lsp.for_each_buffer_client = function(bufnr, fn)
      for _, client in ipairs(vim.lsp.get_clients { bufnr = bufnr }) do
        fn(client, client.id, bufnr)
      end
    end
  end

  if vim.diagnostic and vim.diagnostic.is_enabled then
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.diagnostic.is_disabled = function(opts, namespace)
      if type(opts) == "table" then
        return not vim.diagnostic.is_enabled(opts)
      end
      return not vim.diagnostic.is_enabled { bufnr = opts or 0, ns_id = namespace }
    end

    ---@diagnostic disable-next-line: duplicate-set-field
    vim.diagnostic.disable = function(bufnr, namespace)
      vim.diagnostic.enable(false, { bufnr = bufnr, ns_id = namespace })
    end
  end

  -- Guard position_encoding for external/legacy callers of vim.lsp.util helpers
  if vim.lsp and vim.lsp.util then
    local util = vim.lsp.util
    if util.symbols_to_items then
      local orig_symbols_to_items = util.symbols_to_items
      ---@diagnostic disable-next-line: duplicate-set-field
      util.symbols_to_items = function(symbols, bufnr, position_encoding)
        if position_encoding == nil then
          bufnr = resolve_bufnr(bufnr)
          position_encoding = default_position_encoding(bufnr)
        end
        return orig_symbols_to_items(symbols, bufnr, position_encoding)
      end
    end

    if util.make_position_params then
      local orig_make_position_params = util.make_position_params
      ---@diagnostic disable-next-line: duplicate-set-field
      util.make_position_params = function(window, position_encoding)
        if position_encoding == nil then
          local win = window or 0
          local ok, buf = pcall(vim.api.nvim_win_get_buf, win)
          position_encoding = ok and default_position_encoding(buf) or "utf-16"
        end
        return orig_make_position_params(window, position_encoding)
      end
    end
  end
end

---Allow legacy dot-call client methods (e.g. client.request(...)) from pinned plugins
---without triggering Neovim 0.11 deprecation warnings.
---@param client vim.lsp.Client?
function M.wrap_lsp_client(client)
  if vim.fn.has "nvim-0.11" ~= 1 or not client or client._lvim_wrapped then
    return
  end
  client._lvim_wrapped = true
  for _, method in ipairs(CLIENT_METHODS) do
    local orig = client[method]
    if type(orig) == "function" then
      client[method] = function(...)
        if select(1, ...) == client then
          return orig(...)
        end
        return orig(client, ...)
      end
    end
  end
end

return M
