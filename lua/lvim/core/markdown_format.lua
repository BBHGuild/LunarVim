local M = {}
local Log = require "lvim.core.log"
local uv = vim.uv or vim.loop

local MARKDOWN_FORMAT_GROUP = "lvim_markdown_format_on_save"

local PRETTIER_CONFIG_FILES = {
  ".prettierrc",
  ".prettierrc.json",
  ".prettierrc.yml",
  ".prettierrc.yaml",
  ".prettierrc.json5",
  ".prettierrc.js",
  ".prettierrc.cjs",
  ".prettierrc.mjs",
  ".prettierrc.ts",
  ".prettierrc.cts",
  ".prettierrc.mts",
  ".prettierrc.toml",
  "prettier.config.js",
  "prettier.config.cjs",
  "prettier.config.mjs",
  "prettier.config.ts",
  "prettier.config.cts",
  "prettier.config.mts",
}

local is_windows = uv and uv.os_uname and uv.os_uname().version:match "Windows" ~= nil or false
local formatting_bufs = {}

---Return normalized configuration options for markdown format-on-save.
---@return table
function M.get_opts()
  local defaults = require("lvim.config.defaults").markdown_format_on_save
  if type(lvim.markdown_format_on_save) == "boolean" then
    return vim.tbl_extend("force", vim.deepcopy(defaults), { enabled = lvim.markdown_format_on_save })
  end
  if type(lvim.markdown_format_on_save) ~= "table" then
    return vim.deepcopy(defaults)
  end
  return {
    enabled = vim.F.if_nil(lvim.markdown_format_on_save.enabled, defaults.enabled),
    filetypes = lvim.markdown_format_on_save.filetypes or defaults.filetypes,
    pattern = lvim.markdown_format_on_save.pattern or defaults.pattern,
    timeout = lvim.markdown_format_on_save.timeout or defaults.timeout,
    print_width = lvim.markdown_format_on_save.print_width or defaults.print_width,
    prose_wrap = lvim.markdown_format_on_save.prose_wrap or defaults.prose_wrap,
    register_prettier = vim.F.if_nil(lvim.markdown_format_on_save.register_prettier, defaults.register_prettier),
  }
end

local function make_set(list)
  local set = {}
  if type(list) ~= "table" then
    return set
  end
  for _, item in ipairs(list) do
    if type(item) == "string" and item ~= "" then
      set[item] = true
    end
  end
  return set
end

local function resolve_start_dir(bufname)
  if type(bufname) == "string" and bufname ~= "" then
    local dir = vim.fn.isdirectory(bufname) == 1 and bufname or vim.fs.dirname(vim.fn.fnamemodify(bufname, ":p"))
    if dir and dir ~= "" and vim.fn.isdirectory(dir) == 1 then
      return dir
    end
  end
  return vim.fn.getcwd()
end

---Check whether a project-local Prettier config exists upward from `bufname`.
---@param bufname? string
---@return boolean
function M.has_prettier_config(bufname)
  local start_dir = resolve_start_dir(bufname)

  local found_cfg = vim.fs.find(PRETTIER_CONFIG_FILES, {
    path = start_dir,
    upward = true,
    type = "file",
  })
  if #found_cfg > 0 then
    return true
  end

  local pkg_files = vim.fs.find("package.json", {
    path = start_dir,
    upward = true,
    type = "file",
    limit = math.huge,
  })
  for _, pkg_path in ipairs(pkg_files) do
    local ok_read, lines = pcall(vim.fn.readfile, pkg_path)
    if ok_read and type(lines) == "table" and #lines > 0 then
      local ok_dec, decoded = pcall(vim.json.decode, table.concat(lines, "\n"))
      if ok_dec and type(decoded) == "table" and decoded.prettier ~= nil then
        return true
      end
    end
  end

  return false
end

---Resolve the Prettier executable path (project node_modules -> PATH -> Mason).
---@param bufname? string
---@return string?
function M.find_prettier(bufname)
  local bin_name = is_windows and "prettier.cmd" or "prettier"
  local start_dir = resolve_start_dir(bufname)

  local node_modules_dirs = vim.fs.find("node_modules", {
    path = start_dir,
    upward = true,
    type = "directory",
    limit = math.huge,
  })
  for _, nm_dir in ipairs(node_modules_dirs) do
    local candidate = join_paths(nm_dir, ".bin", bin_name)
    if vim.fn.executable(candidate) == 1 then
      return candidate
    end
  end

  local from_path = vim.fn.exepath "prettier"
  if type(from_path) == "string" and from_path ~= "" and vim.fn.executable(from_path) == 1 then
    return from_path
  end

  local ok_mason, mason = pcall(require, "lvim.core.mason")
  if ok_mason and type(mason.get_prefix) == "function" then
    local mason_bin = join_paths(mason.get_prefix(), "bin", bin_name)
    if vim.fn.executable(mason_bin) == 1 then
      return mason_bin
    end
  end

  return nil
end

---Build default Prettier extra CLI arguments for `bufname` (empty when project config exists).
---@param bufname? string
---@param opts? table
---@return string[]
function M.get_prettier_extra_args(bufname, opts)
  opts = opts or M.get_opts()
  if M.has_prettier_config(bufname) then
    return {}
  end
  return {
    "--prose-wrap",
    tostring(opts.prose_wrap or "always"),
    "--print-width",
    tostring(opts.print_width or 90),
  }
end

---Register Prettier for Markdown with none-ls if enabled, available, and not already registered.
---@return boolean
function M.register_prettier()
  local opts = M.get_opts()
  if not opts.enabled or not opts.register_prettier then
    return false
  end

  local ok_null, null_ls = pcall(require, "null-ls")
  if not ok_null then
    return false
  end

  local ok_sources, sources = pcall(require, "null-ls.sources")
  if ok_sources and sources.is_registered { name = "prettier", method = null_ls.methods.FORMATTING } then
    return false
  end

  if not M.find_prettier() then
    Log:debug "Skipping auto-registration of prettier for markdown: executable not found"
    return false
  end

  local formatters = require "lvim.lsp.null-ls.formatters"
  formatters.setup {
    {
      name = "prettier",
      filetypes = opts.filetypes,
      extra_args = function(params)
        return M.get_prettier_extra_args(params and params.bufname or nil)
      end,
    },
  }
  return true
end

local function has_attached_lsp_formatter(bufnr)
  local lsp_utils = require "lvim.lsp.utils"
  local clients = vim.lsp.get_clients { bufnr = bufnr }
  if #clients == 0 then
    return false
  end

  local found = false
  vim.api.nvim_buf_call(bufnr, function()
    for _, client in ipairs(clients) do
      if lsp_utils.format_filter(client) then
        found = true
        break
      end
    end
  end)
  return found
end

local function apply_minimal_lines_diff(bufnr, orig_lines, new_lines)
  local orig_len = #orig_lines
  local new_len = #new_lines

  local prefix = 0
  while prefix < orig_len and prefix < new_len and orig_lines[prefix + 1] == new_lines[prefix + 1] do
    prefix = prefix + 1
  end

  if prefix == orig_len and prefix == new_len then
    return false
  end

  local suffix = 0
  while
    suffix < (orig_len - prefix)
    and suffix < (new_len - prefix)
    and orig_lines[orig_len - suffix] == new_lines[new_len - suffix]
  do
    suffix = suffix + 1
  end

  local replacement = {}
  for i = prefix + 1, new_len - suffix do
    replacement[#replacement + 1] = new_lines[i]
  end

  local cur_win = vim.api.nvim_get_current_win()
  local restore_view = vim.api.nvim_win_is_valid(cur_win) and vim.api.nvim_win_get_buf(cur_win) == bufnr
  local view = restore_view and vim.fn.winsaveview() or nil

  vim.api.nvim_buf_set_lines(bufnr, prefix, orig_len - suffix, false, replacement)

  if restore_view and view and vim.api.nvim_win_is_valid(cur_win) and vim.api.nvim_win_get_buf(cur_win) == bufnr then
    local line_count = math.max(1, vim.api.nvim_buf_line_count(bufnr))
    view.lnum = math.max(1, math.min(view.lnum or 1, line_count))
    local line = vim.api.nvim_buf_get_lines(bufnr, view.lnum - 1, view.lnum, false)[1] or ""
    view.col = math.max(0, math.min(view.col or 0, #line))
    pcall(vim.fn.winrestview, view)
  end

  return true
end

local function format_with_prettier_cli(bufnr, opts)
  local bufname = vim.api.nvim_buf_get_name(bufnr)
  local prettier_bin = M.find_prettier(bufname)
  if not prettier_bin then
    return false
  end

  local orig_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  if #orig_lines == 0 or (#orig_lines == 1 and orig_lines[1] == "") then
    return false
  end

  local filepath = bufname ~= "" and bufname or "stdin.md"
  local cmd = { prettier_bin, "--stdin-filepath", filepath }
  for _, arg in ipairs(M.get_prettier_extra_args(bufname, opts)) do
    cmd[#cmd + 1] = arg
  end

  local stdin = table.concat(orig_lines, "\n") .. "\n"
  local cwd = resolve_start_dir(bufname)
  local ok_run, proc = pcall(vim.system, cmd, { stdin = stdin, cwd = cwd, text = true })
  if not ok_run or not proc then
    return false
  end

  local res = proc:wait(opts.timeout or 2000)
  if not res or res.code ~= 0 or type(res.stdout) ~= "string" then
    Log:debug("Prettier markdown format failed: " .. tostring(res and res.stderr or "timeout"))
    return false
  end

  local normalized = res.stdout:gsub("\r\n", "\n"):gsub("\n$", "")
  local new_lines = vim.split(normalized, "\n", { plain = true })
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end

  apply_minimal_lines_diff(bufnr, orig_lines, new_lines)
  return true
end

---Format a Markdown buffer using an attached LSP/none-ls formatter or Prettier CLI fallback.
---@param bufnr? integer
---@param call_opts? table
---@return boolean
function M.format_buffer(bufnr, call_opts)
  bufnr = (not bufnr or bufnr == 0) and vim.api.nvim_get_current_buf() or bufnr
  if not vim.api.nvim_buf_is_valid(bufnr) or not vim.api.nvim_buf_is_loaded(bufnr) then
    return false
  end

  if formatting_bufs[bufnr] or vim.b[bufnr].lvim_disable_markdown_format_on_save then
    return false
  end

  local bo = vim.bo[bufnr]
  if bo.buftype ~= "" or bo.readonly or not bo.modifiable then
    return false
  end

  local opts = call_opts and vim.tbl_extend("force", M.get_opts(), call_opts) or M.get_opts()
  local allowed_fts = make_set(opts.filetypes)
  if not allowed_fts[bo.filetype] then
    return false
  end

  -- Avoid double-formatting when global lsp_format_on_save already formatted this write
  if vim.b[bufnr]._lvim_formatted_in_write then
    return false
  end

  formatting_bufs[bufnr] = true
  local ok_fmt, did_format = pcall(function()
    if has_attached_lsp_formatter(bufnr) then
      local lsp_utils = require "lvim.lsp.utils"
      lsp_utils.format { bufnr = bufnr, timeout_ms = opts.timeout }
      return true
    end
    return format_with_prettier_cli(bufnr, opts)
  end)
  formatting_bufs[bufnr] = nil

  if ok_fmt and did_format and vim.api.nvim_buf_is_valid(bufnr) then
    vim.b[bufnr]._lvim_formatted_in_write = true
    vim.schedule(function()
      if vim.api.nvim_buf_is_valid(bufnr) then
        vim.b[bufnr]._lvim_formatted_in_write = nil
      end
    end)
    return true
  end
  return false
end

function M.is_enabled()
  local exists, autocmds = pcall(vim.api.nvim_get_autocmds, {
    group = MARKDOWN_FORMAT_GROUP,
    event = "BufWritePre",
  })
  return exists and #autocmds > 0
end

function M.enable()
  local opts = M.get_opts()
  vim.api.nvim_create_augroup(MARKDOWN_FORMAT_GROUP, { clear = true })
  vim.api.nvim_create_autocmd("BufWritePre", {
    group = MARKDOWN_FORMAT_GROUP,
    pattern = opts.pattern,
    desc = "Format Markdown buffers on save",
    callback = function(args)
      M.format_buffer(args.buf)
    end,
  })
  vim.api.nvim_create_autocmd("BufWritePost", {
    group = MARKDOWN_FORMAT_GROUP,
    pattern = opts.pattern,
    desc = "Clear per-write format guard after saving Markdown buffer",
    callback = function(args)
      if vim.api.nvim_buf_is_valid(args.buf) then
        vim.b[args.buf]._lvim_formatted_in_write = nil
      end
    end,
  })
  Log:debug "enabled markdown format-on-save"
end

function M.disable()
  pcall(vim.api.nvim_clear_autocmds, { group = MARKDOWN_FORMAT_GROUP })
  Log:debug "disabled markdown format-on-save"
end

function M.configure()
  local opts = M.get_opts()
  if opts.enabled then
    M.enable()
  else
    M.disable()
  end
end

function M.toggle()
  if not M.is_enabled() then
    if type(lvim.markdown_format_on_save) == "table" then
      lvim.markdown_format_on_save.enabled = true
    else
      lvim.markdown_format_on_save = true
    end
    M.enable()
    vim.notify("Markdown format on save enabled", vim.log.levels.INFO)
    return true
  end

  M.disable()
  vim.notify("Markdown format on save disabled", vim.log.levels.INFO)
  return false
end

return M
