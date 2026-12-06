local M = {}
local Log = require "lvim.core.log"
local uv = vim.uv or vim.loop

local SESSION_VERSION = 1
local SESSION_AUGROUP = "lvim_workspace_session"
local CURSOR_AUGROUP = "lvim_session_cursor_restore"

local EXCLUDED_FILETYPES = {
  alpha = true,
  NvimTree = true,
  lir = true,
  qf = true,
  help = true,
  gitcommit = true,
  gitrebase = true,
  hgcommit = true,
  svn = true,
  lazy = true,
  mason = true,
  TelescopePrompt = true,
  toggleterm = true,
  ["dap-repl"] = true,
  netrw = true,
  oil = true,
  ["neo-tree"] = true,
  trouble = true,
  Outline = true,
}

local state = {
  session_root = nil,
  started_from_stdin = false,
  workspace_mode = nil,
  auto_restore_pending = false,
  auto_restore_done = false,
  suppress_auto_save = false,
  restoring = false,
}

local function strip_trailing_sep(path)
  if type(path) ~= "string" then
    return ""
  end
  if path == "/" or path:match "^%a:[/\\]$" then
    return path
  end
  return (path:gsub("[/\\]+$", ""))
end

local function normalize_dir(path)
  if type(path) ~= "string" or path == "" then
    return nil
  end
  local expanded = path
  if expanded:sub(1, 1) == "~" then
    expanded = vim.fn.expand(expanded)
  end
  local abs = vim.fn.fnamemodify(expanded, ":p")
  local real = uv and uv.fs_realpath and uv.fs_realpath(abs) or nil
  return strip_trailing_sep(real or abs)
end

local function normalize_file(path)
  if type(path) ~= "string" or path == "" then
    return nil
  end
  return vim.fn.fnamemodify(path, ":p")
end

local function is_regular_file(path)
  if type(path) ~= "string" or path == "" then
    return false
  end
  local stat = uv and uv.fs_stat and uv.fs_stat(path) or nil
  return stat ~= nil and stat.type == "file"
end

local function is_directory(path)
  return type(path) == "string" and path ~= "" and vim.fn.isdirectory(path) == 1
end

local function path_tail(path)
  local clean = strip_trailing_sep(path or "")
  if clean == "" or clean == "/" then
    return "root"
  end
  return clean:match "[^/\\]+$" or "workspace"
end

local function get_opts()
  local defaults = require("lvim.config.defaults").session
  if type(lvim.session) == "boolean" then
    return vim.tbl_extend("force", vim.deepcopy(defaults), { enabled = lvim.session })
  end
  if type(lvim.session) ~= "table" then
    return vim.deepcopy(defaults)
  end
  return {
    enabled = vim.F.if_nil(lvim.session.enabled, defaults.enabled),
    auto_restore = vim.F.if_nil(lvim.session.auto_restore, defaults.auto_restore),
    auto_save = vim.F.if_nil(lvim.session.auto_save, defaults.auto_save),
    restore_terminals = vim.F.if_nil(lvim.session.restore_terminals, defaults.restore_terminals),
    restore_explorer = vim.F.if_nil(lvim.session.restore_explorer, defaults.restore_explorer),
    dir = lvim.session.dir or defaults.dir,
    exclude_dirs = lvim.session.exclude_dirs or defaults.exclude_dirs,
  }
end

local function is_excluded_dir(dir, exclude_dirs)
  local normalized = normalize_dir(dir)
  if not normalized or type(exclude_dirs) ~= "table" then
    return false
  end
  for _, entry in ipairs(exclude_dirs) do
    local excluded = normalize_dir(entry)
    if excluded and excluded == normalized then
      return true
    end
  end
  return false
end

local function has_explicit_session_flag()
  for _, arg in ipairs(vim.v.argv or {}) do
    if arg == "-S" then
      return true
    end
  end
  return false
end

local function detect_startup_workspace()
  if state.started_from_stdin or has_explicit_session_flag() then
    return nil, false
  end

  local argc = vim.fn.argc()
  if argc == 0 then
    return normalize_dir(vim.fn.getcwd()), true
  end

  if argc == 1 then
    local arg0 = vim.fn.argv(0)
    if type(arg0) == "string" and is_directory(arg0) then
      return normalize_dir(arg0), true
    end
  end

  return nil, false
end

local function ensure_startup_detected()
  if state.workspace_mode == nil then
    local root, is_workspace = detect_startup_workspace()
    state.session_root = root
    state.workspace_mode = is_workspace
  end
end

---Resolve the directory where session JSON manifests are stored.
---@return string
function M.get_sessions_dir()
  local opts = get_opts()
  if type(opts.dir) == "string" and opts.dir ~= "" then
    return strip_trailing_sep(vim.fn.expand(opts.dir))
  end
  return join_paths(get_cache_dir(), "sessions")
end

---Compute the deterministic session file path for a workspace directory.
---@param dir? string
---@return string
function M.get_session_path(dir)
  local normalized = normalize_dir(dir or state.session_root or vim.fn.getcwd()) or "workspace"
  local slug = path_tail(normalized):gsub("[^%w%._%-]", "_")
  if slug == "" then
    slug = "workspace"
  end
  local hash = vim.fn.sha256(normalized):sub(1, 16)
  return join_paths(M.get_sessions_dir(), string.format("%s-%s.json", slug, hash))
end

local function read_session_file(dir)
  local path = M.get_session_path(dir)
  if not is_regular_file(path) then
    return nil
  end
  local ok_read, lines = pcall(vim.fn.readfile, path)
  if not ok_read or type(lines) ~= "table" or #lines == 0 then
    return nil
  end
  local ok_decode, data = pcall(vim.json.decode, table.concat(lines, "\n"))
  if not ok_decode or type(data) ~= "table" then
    Log:debug("Ignoring malformed session file: " .. path)
    return nil
  end
  return data
end

local function write_session_file(dir, payload)
  local sessions_dir = M.get_sessions_dir()
  vim.fn.mkdir(sessions_dir, "p")

  local path = M.get_session_path(dir)
  local tmp_path = string.format("%s.tmp.%d", path, vim.fn.getpid())
  local ok_encode, encoded = pcall(vim.json.encode, payload)
  if not ok_encode or type(encoded) ~= "string" then
    return false
  end

  local fd, open_err = io.open(tmp_path, "wb")
  if not fd then
    Log:debug("Failed to open temp session file: " .. tostring(open_err))
    return false
  end
  local ok_write = fd:write(encoded)
  fd:close()
  if not ok_write then
    pcall(uv.fs_unlink, tmp_path)
    return false
  end

  local ok_rename = pcall(uv.fs_rename, tmp_path, path)
  if not ok_rename then
    pcall(uv.fs_unlink, tmp_path)
    return false
  end
  return true
end

local function is_toggleterm_buf(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end
  if vim.bo[bufnr].filetype == "toggleterm" then
    return true
  end
  local ok_num, num = pcall(vim.api.nvim_buf_get_var, bufnr, "toggle_number")
  if ok_num and num ~= nil then
    return true
  end
  local name = vim.api.nvim_buf_get_name(bufnr)
  return name:match ";#toggleterm#%d+$" ~= nil
end

local function is_terminal_buf(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end
  if vim.bo[bufnr].buftype == "terminal" then
    return true
  end
  return vim.api.nvim_buf_get_name(bufnr):match "^term://" ~= nil
end

local function is_terminal_alive(bufnr, job_id)
  if not job_id then
    local ok_chan, chan = pcall(vim.api.nvim_buf_get_var, bufnr, "terminal_job_id")
    if ok_chan and type(chan) == "number" and chan > 0 then
      job_id = chan
    end
  end
  if type(job_id) == "number" and job_id > 0 then
    local ok_wait, res = pcall(vim.fn.jobwait, { job_id }, 0)
    if ok_wait and type(res) == "table" and res[1] ~= nil then
      return res[1] == -1
    end
  end
  return true
end

local function get_custom_term_name(bufnr)
  local ok, name = pcall(vim.api.nvim_buf_get_var, bufnr, "term_custom_name")
  if not ok or type(name) ~= "string" then
    return nil
  end
  local trimmed = vim.trim(name)
  return trimmed ~= "" and trimmed or nil
end

local function get_ordered_listed_bufs()
  local ordered = {}
  local seen = {}

  local bl_state = package.loaded["bufferline.state"]
  if bl_state and type(bl_state.components) == "table" then
    for _, comp in ipairs(bl_state.components) do
      local bufnr = comp and comp.id
      if type(bufnr) == "number" and vim.api.nvim_buf_is_valid(bufnr) and vim.bo[bufnr].buflisted and not seen[bufnr] then
        seen[bufnr] = true
        ordered[#ordered + 1] = bufnr
      end
    end
  end

  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(bufnr) and vim.bo[bufnr].buflisted and not seen[bufnr] then
      seen[bufnr] = true
      ordered[#ordered + 1] = bufnr
    end
  end

  return ordered
end

local function get_buffer_cursor(bufnr)
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == bufnr then
      local ok, pos = pcall(vim.api.nvim_win_get_cursor, win)
      if ok and type(pos) == "table" and pos[1] and pos[1] >= 1 then
        return { pos[1], pos[2] or 0 }
      end
    end
  end

  local ok_mark, mark = pcall(vim.api.nvim_buf_get_mark, bufnr, '"')
  if ok_mark and type(mark) == "table" and mark[1] and mark[1] >= 1 then
    return { mark[1], mark[2] or 0 }
  end

  return nil
end

local function collect_explorer_state(workspace_dir)
  local is_open = false
  local view_mod = package.loaded["nvim-tree.view"]
  if view_mod and type(view_mod.is_visible) == "function" then
    local ok, visible = pcall(view_mod.is_visible)
    if ok and visible then
      is_open = true
    end
  end

  if not is_open then
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      if vim.api.nvim_win_is_valid(win) then
        local buf = vim.api.nvim_win_get_buf(win)
        if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].filetype == "NvimTree" then
          is_open = true
          break
        end
      end
    end
  end

  if not is_open then
    return { open = false }
  end

  local root = workspace_dir
  local core_mod = package.loaded["nvim-tree.core"]
  if core_mod and type(core_mod.get_cwd) == "function" then
    local ok, tree_root = pcall(core_mod.get_cwd)
    if ok and type(tree_root) == "string" and is_directory(tree_root) then
      root = normalize_dir(tree_root) or workspace_dir
    end
  end

  return {
    open = true,
    root = root,
  }
end

local function collect_toggleterm_entries(workspace_dir)
  local entries = {}
  local buf_to_count = {}
  local tt_mod = package.loaded["toggleterm.terminal"]
  if not tt_mod or type(tt_mod.get_all) ~= "function" then
    return entries, buf_to_count
  end

  local terminal = require "lvim.core.terminal"
  local ok_all, terms = pcall(tt_mod.get_all, false)
  if not ok_all or type(terms) ~= "table" then
    return entries, buf_to_count
  end

  for _, term in ipairs(terms) do
    local is_valid = term
      and not term.hidden
      and term.id ~= 99
      and type(term.bufnr) == "number"
      and vim.api.nvim_buf_is_valid(term.bufnr)
      and is_terminal_alive(term.bufnr, term.job_id)

    if is_valid then
      local dir = terminal.get_terminal_cwd(term.bufnr) or term.dir or workspace_dir
      dir = normalize_dir(dir) or workspace_dir
      local ok_open, was_open = pcall(function()
        return term:is_open()
      end)
      entries[#entries + 1] = {
        kind = "toggleterm",
        count = term.id,
        direction = term.direction or lvim.builtin.terminal.direction or "float",
        dir = dir,
        custom_name = get_custom_term_name(term.bufnr),
        was_open = ok_open and was_open == true or false,
      }
      buf_to_count[term.bufnr] = term.id
    end
  end

  table.sort(entries, function(a, b)
    return (a.count or 0) < (b.count or 0)
  end)

  return entries, buf_to_count
end

---Collect the current workspace session snapshot without writing it to disk.
---@param dir? string
---@return table
function M.capture(dir)
  local workspace_dir = normalize_dir(dir or state.session_root or vim.fn.getcwd()) or ""
  local terminal = require "lvim.core.terminal"

  local buffers = {}
  local terminals = {}
  local seen_paths = {}
  local buf_to_path = {}
  local buf_to_listed_term_idx = {}

  local order = 0
  for _, bufnr in ipairs(get_ordered_listed_bufs()) do
    local bo = vim.bo[bufnr]
    if is_terminal_buf(bufnr) then
      if not is_toggleterm_buf(bufnr) and is_terminal_alive(bufnr) then
        order = order + 1
        local term_dir = normalize_dir(terminal.get_terminal_cwd(bufnr) or workspace_dir) or workspace_dir
        local listed_idx = #terminals + 1
        terminals[listed_idx] = {
          kind = "listed",
          dir = term_dir,
          custom_name = get_custom_term_name(bufnr),
          order = order,
        }
        buf_to_listed_term_idx[bufnr] = listed_idx
      end
    elseif bo.buftype == "" and not EXCLUDED_FILETYPES[bo.filetype] then
      local raw_name = vim.api.nvim_buf_get_name(bufnr)
      if raw_name ~= "" and not raw_name:match "^[%a][%w%+%-%.]*://" then
        local file_path = normalize_file(raw_name)
        if file_path and not seen_paths[file_path] and is_regular_file(file_path) then
          seen_paths[file_path] = true
          order = order + 1
          buffers[#buffers + 1] = {
            path = file_path,
            cursor = get_buffer_cursor(bufnr),
            order = order,
          }
          buf_to_path[bufnr] = file_path
        end
      end
    end
  end

  local tt_entries, tt_buf_to_count = collect_toggleterm_entries(workspace_dir)
  for _, entry in ipairs(tt_entries) do
    terminals[#terminals + 1] = entry
  end

  local active = nil
  local cur_buf = vim.api.nvim_get_current_buf()
  if buf_to_path[cur_buf] then
    active = { kind = "buffer", path = buf_to_path[cur_buf] }
  elseif buf_to_listed_term_idx[cur_buf] then
    active = { kind = "listed_terminal", index = buf_to_listed_term_idx[cur_buf] }
  elseif tt_buf_to_count[cur_buf] then
    active = { kind = "toggleterm", count = tt_buf_to_count[cur_buf] }
  else
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local win_buf = vim.api.nvim_win_get_buf(win)
      if buf_to_path[win_buf] then
        active = { kind = "buffer", path = buf_to_path[win_buf] }
        break
      elseif buf_to_listed_term_idx[win_buf] then
        active = { kind = "listed_terminal", index = buf_to_listed_term_idx[win_buf] }
        break
      end
    end
  end

  if not active and #buffers > 0 then
    active = { kind = "buffer", path = buffers[1].path }
  elseif not active and #terminals > 0 and terminals[1].kind == "listed" then
    active = { kind = "listed_terminal", index = 1 }
  end

  return {
    version = SESSION_VERSION,
    cwd = workspace_dir,
    saved_at = os.time(),
    buffers = buffers,
    terminals = terminals,
    active = active,
    explorer = collect_explorer_state(workspace_dir),
  }
end

local function has_restorable_content(data, opts)
  if type(data) ~= "table" then
    return false
  end

  for _, entry in ipairs(data.buffers or {}) do
    if type(entry) == "table" and is_regular_file(entry.path) then
      return true
    end
  end

  if opts.restore_terminals and type(data.terminals) == "table" and #data.terminals > 0 then
    return true
  end

  if opts.restore_explorer and type(data.explorer) == "table" and data.explorer.open == true then
    return true
  end

  return false
end

---Check whether a saved session with restorable content exists for `dir`.
---@param dir? string
---@return boolean
function M.has_restorable_session(dir)
  local opts = get_opts()
  local target_dir = normalize_dir(dir or state.session_root or vim.fn.getcwd())
  if not target_dir then
    return false
  end
  local data = read_session_file(target_dir)
  return has_restorable_content(data, opts)
end

---Check whether LunarVim should automatically restore a session on the current startup.
---@return boolean
function M.will_auto_restore()
  if state.started_from_stdin then
    return false
  end

  if state.auto_restore_pending then
    return true
  end

  if state.auto_restore_done or #vim.api.nvim_list_uis() == 0 then
    return false
  end

  local opts = get_opts()
  if not opts.enabled or not opts.auto_restore then
    return false
  end

  ensure_startup_detected()
  if not state.workspace_mode or not state.session_root then
    return false
  end

  if is_excluded_dir(state.session_root, opts.exclude_dirs) then
    return false
  end

  return M.has_restorable_session(state.session_root)
end

local function apply_cursor(win, buf, cursor)
  if type(cursor) ~= "table" or type(cursor[1]) ~= "number" then
    return
  end
  if not vim.api.nvim_win_is_valid(win) or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  if vim.api.nvim_win_get_buf(win) ~= buf then
    return
  end
  local line_count = vim.api.nvim_buf_line_count(buf)
  if line_count < 1 then
    return
  end
  local row = math.max(1, math.min(cursor[1], line_count))
  local line = vim.api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""
  local max_col = math.max(0, #line)
  local col = math.max(0, math.min(type(cursor[2]) == "number" and cursor[2] or 0, max_col))
  pcall(vim.api.nvim_win_set_cursor, win, { row, col })
end

local function schedule_cursor_restore(bufnr, cursor)
  if type(cursor) ~= "table" or type(cursor[1]) ~= "number" then
    return
  end
  vim.api.nvim_create_augroup(CURSOR_AUGROUP, { clear = false })
  vim.api.nvim_create_autocmd("BufWinEnter", {
    group = CURSOR_AUGROUP,
    buffer = bufnr,
    once = true,
    callback = function()
      local win = vim.api.nvim_get_current_win()
      if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == bufnr then
        apply_cursor(win, bufnr, cursor)
      end
    end,
  })
end

local function spawn_listed_terminal(dir, custom_name)
  local shell = (lvim and lvim.builtin and lvim.builtin.terminal and lvim.builtin.terminal.shell)
    or vim.o.shell
    or "sh"
  local buf = vim.api.nvim_create_buf(true, false)
  local ok = pcall(vim.api.nvim_buf_call, buf, function()
    if vim.fn.has "nvim-0.11" == 1 then
      vim.fn.jobstart({ shell }, { term = true, cwd = dir })
    else
      vim.fn.termopen({ shell }, { cwd = dir })
    end
  end)

  if not ok then
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    return nil
  end

  vim.bo[buf].buflisted = true
  if type(custom_name) == "string" and custom_name ~= "" then
    vim.b[buf].term_custom_name = custom_name
  end
  return buf
end

local function resolve_toggleterm_size(count, direction)
  local cfg = lvim and lvim.builtin and lvim.builtin.terminal or {}
  local size = cfg.size
  if type(count) == "number" and count > 100 and type(cfg.execs) == "table" then
    local exec = cfg.execs[count - 100]
    if type(exec) == "table" and exec[5] ~= nil then
      size = exec[5]
    end
  end

  if direction ~= "float" and type(size) == "number" and size > 0 and size <= 1 then
    local win_size = direction == "horizontal" and vim.api.nvim_win_get_height(0) or vim.api.nvim_win_get_width(0)
    return math.max(1, math.floor(win_size * size))
  end
  return size
end

local function restore_toggleterms(entries, workspace_dir, active_spec, main_win)
  if #entries == 0 or not (lvim.builtin.terminal and lvim.builtin.terminal.active) then
    return
  end

  local ok_tt, tt_mod = pcall(require, "toggleterm.terminal")
  if not ok_tt or not tt_mod or not tt_mod.Terminal then
    return
  end

  local Terminal = tt_mod.Terminal
  local navigation = require "lvim.core.navigation"
  local active_tt_term = nil
  local opened_any = false

  for _, entry in ipairs(entries) do
    local dir = is_directory(entry.dir) and entry.dir or workspace_dir
    local direction = entry.direction or lvim.builtin.terminal.direction or "float"
    local existing = tt_mod.get and tt_mod.get(entry.count, true) or nil
    local term = existing
      or Terminal:new {
        count = entry.count,
        direction = direction,
        dir = dir,
      }

    if entry.was_open then
      local size = resolve_toggleterm_size(entry.count, direction)
      pcall(function()
        if not term:is_open() then
          term:open(size, direction)
        end
      end)
      opened_any = true
      if active_spec and active_spec.kind == "toggleterm" and active_spec.count == entry.count then
        active_tt_term = term
      end
    else
      if not term.bufnr or not vim.api.nvim_buf_is_valid(term.bufnr) then
        pcall(function()
          term:spawn()
        end)
      end
    end

    if term.bufnr and vim.api.nvim_buf_is_valid(term.bufnr) and type(entry.custom_name) == "string" then
      if entry.custom_name ~= "" then
        vim.b[term.bufnr].term_custom_name = entry.custom_name
      end
    end
  end

  if opened_any then
    if active_tt_term and active_tt_term.window and vim.api.nvim_win_is_valid(active_tt_term.window) then
      pcall(vim.api.nvim_set_current_win, active_tt_term.window)
    elseif main_win and vim.api.nvim_win_is_valid(main_win) then
      pcall(vim.cmd, "stopinsert")
      navigation.exit_active_mode()
      pcall(vim.api.nvim_set_current_win, main_win)
      vim.schedule(function()
        if main_win and vim.api.nvim_win_is_valid(main_win) then
          pcall(vim.cmd, "stopinsert")
          navigation.exit_active_mode()
          pcall(vim.api.nvim_set_current_win, main_win)
        end
      end)
    end
  end
end

local function restore_explorer(explorer_spec, workspace_dir, main_win)
  if type(explorer_spec) ~= "table" or not explorer_spec.open then
    return
  end
  if not (lvim.builtin.nvimtree and lvim.builtin.nvimtree.active) then
    return
  end

  local target_dir = is_directory(explorer_spec.root) and explorer_spec.root or workspace_dir
  local ok_api, api = pcall(require, "nvim-tree.api")
  if ok_api and api and api.tree and type(api.tree.open) == "function" then
    local ok_lib, lib = pcall(require, "nvim-tree.lib")
    local prev_respect = ok_lib and lib.respect_buf_cwd or nil
    if ok_lib and prev_respect then
      lib.respect_buf_cwd = false
    end
    pcall(api.tree.open, { path = target_dir, find_file = false })
    if ok_lib and prev_respect ~= nil then
      lib.respect_buf_cwd = prev_respect
    end
    local ok_core, core = pcall(require, "nvim-tree.core")
    if ok_core and core and core.get_cwd and core.get_cwd() ~= target_dir and api.tree.change_root then
      pcall(api.tree.change_root, target_dir)
    end
  elseif vim.fn.exists ":NvimTreeOpen" == 2 then
    pcall(vim.cmd, "NvimTreeOpen " .. vim.fn.fnameescape(target_dir))
  end

  if main_win and vim.api.nvim_win_is_valid(main_win) then
    pcall(vim.api.nvim_set_current_win, main_win)
  end
end

local function is_disposable_startup_buf(bufnr)
  if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end
  local ft = vim.bo[bufnr].filetype
  if ft == "alpha" or ft == "netrw" then
    return true
  end
  local name = vim.api.nvim_buf_get_name(bufnr)
  if name ~= "" and is_directory(name) then
    return true
  end
  if name == "" and vim.bo[bufnr].buftype == "" and not vim.bo[bufnr].modified then
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, 2, false)
    return #lines == 0 or (#lines == 1 and lines[1] == "")
  end
  return false
end

---Save the current workspace session to disk.
---@param dir? string
---@param opts? { silent?: boolean, remove_if_empty?: boolean }
---@return boolean
function M.save(dir, opts)
  if state.restoring then
    return false
  end

  opts = opts or {}
  local workspace_dir = normalize_dir(dir or state.session_root or vim.fn.getcwd())
  if not workspace_dir then
    return false
  end

  local snapshot = M.capture(workspace_dir)
  local has_content = #snapshot.buffers > 0
    or #snapshot.terminals > 0
    or (snapshot.explorer and snapshot.explorer.open == true)

  if not has_content then
    if opts.remove_if_empty then
      local path = M.get_session_path(workspace_dir)
      if is_regular_file(path) then
        pcall(uv.fs_unlink, path)
      end
    end
    return false
  end

  local ok = write_session_file(workspace_dir, snapshot)
  if ok then
    state.suppress_auto_save = false
    if not opts.silent then
      vim.notify("Session saved for " .. path_tail(workspace_dir), vim.log.levels.INFO)
    end
  end
  return ok
end

---Restore the saved workspace session for `dir`.
---@param dir? string
---@param call_opts? { silent?: boolean }
---@return boolean
function M.restore(dir, call_opts)
  if state.restoring then
    return false
  end

  call_opts = call_opts or {}
  local opts = get_opts()
  local workspace_dir = normalize_dir(dir or state.session_root or vim.fn.getcwd())
  if not workspace_dir then
    return false
  end

  local data = read_session_file(workspace_dir)
  if not has_restorable_content(data, opts) then
    if not call_opts.silent then
      vim.notify("No saved session for " .. path_tail(workspace_dir), vim.log.levels.INFO)
    end
    return false
  end

  state.restoring = true
  local ok_restore, restored = pcall(function()
    if is_directory(workspace_dir) and normalize_dir(vim.fn.getcwd()) ~= workspace_dir then
      pcall(vim.cmd, "silent cd " .. vim.fn.fnameescape(workspace_dir))
    end

    local disposable_bufs = {}
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
      if is_disposable_startup_buf(b) then
        disposable_bufs[#disposable_bufs + 1] = b
      end
    end

    -- Interleave listed file buffers and listed terminals in exact saved tab order
    local listed_items = {}
    for idx, entry in ipairs(data.buffers or {}) do
      if type(entry) == "table" and is_regular_file(entry.path) then
        listed_items[#listed_items + 1] = {
          kind = "buffer",
          order = entry.order or idx,
          entry = entry,
        }
      end
    end

    local toggleterms = {}
    if opts.restore_terminals then
      local listed_term_idx = 0
      for _, entry in ipairs(data.terminals or {}) do
        if type(entry) == "table" then
          if entry.kind == "toggleterm" then
            toggleterms[#toggleterms + 1] = entry
          elseif entry.kind == "listed" then
            listed_term_idx = listed_term_idx + 1
            listed_items[#listed_items + 1] = {
              kind = "listed_terminal",
              order = entry.order or (#listed_items + 1000 + listed_term_idx),
              index = listed_term_idx,
              entry = entry,
            }
          end
        end
      end
    end

    table.sort(listed_items, function(a, b)
      return a.order < b.order
    end)

    local path_to_buf = {}
    local path_to_cursor = {}
    local listed_term_bufs = {}
    local first_restored_buf = nil

    for _, item in ipairs(listed_items) do
      if item.kind == "buffer" then
        local path = item.entry.path
        local buf = vim.fn.bufadd(path)
        if buf and vim.api.nvim_buf_is_valid(buf) then
          vim.bo[buf].buflisted = true
          path_to_buf[path] = buf
          path_to_cursor[path] = item.entry.cursor
          first_restored_buf = first_restored_buf or buf
        end
      elseif item.kind == "listed_terminal" then
        local term_dir = is_directory(item.entry.dir) and item.entry.dir or workspace_dir
        local buf = spawn_listed_terminal(term_dir, item.entry.custom_name)
        if buf then
          listed_term_bufs[item.index] = buf
          first_restored_buf = first_restored_buf or buf
        end
      end
    end

    local active_spec = data.active
    local active_buf = nil
    local active_cursor = nil

    if type(active_spec) == "table" then
      if active_spec.kind == "buffer" and active_spec.path then
        active_buf = path_to_buf[active_spec.path]
        active_cursor = path_to_cursor[active_spec.path]
      elseif active_spec.kind == "listed_terminal" and active_spec.index then
        active_buf = listed_term_bufs[active_spec.index]
      end
    end
    active_buf = active_buf or first_restored_buf

    local main_win = vim.api.nvim_get_current_win()
    if active_buf and vim.api.nvim_buf_is_valid(active_buf) then
      pcall(vim.cmd, "silent buffer " .. active_buf)
      main_win = vim.api.nvim_get_current_win()
      if vim.bo[active_buf].buftype == "terminal" then
        require("lvim.core.terminal").apply_terminal_win_opts(main_win, active_buf)
      end
      if active_cursor then
        apply_cursor(main_win, active_buf, active_cursor)
      end

      -- Delete disposable startup buffers (empty [No Name], alpha, or netrw dir buffer)
      for _, b in ipairs(disposable_bufs) do
        if b ~= active_buf and vim.api.nvim_buf_is_valid(b) then
          pcall(vim.api.nvim_buf_delete, b, { force = true })
        end
      end
    end

    -- Schedule one-shot cursor restoration for lazy background file buffers
    for path, buf in pairs(path_to_buf) do
      if buf ~= active_buf and path_to_cursor[path] then
        schedule_cursor_restore(buf, path_to_cursor[path])
      end
    end

    if opts.restore_explorer then
      restore_explorer(data.explorer, workspace_dir, main_win)
    end

    if opts.restore_terminals and #toggleterms > 0 then
      restore_toggleterms(toggleterms, workspace_dir, active_spec, main_win)
    end

    require("lvim.core.terminal").invalidate_terminal_cache()
    pcall(vim.cmd.redrawtabline)
    return true
  end)
  state.restoring = false

  if not ok_restore then
    Log:warn("Failed to restore session: " .. tostring(restored))
    return false
  end
  return restored == true
end

---Delete the saved session for `dir` and suppress auto-save on exit for this instance.
---@param dir? string
---@param opts? { silent?: boolean }
---@return boolean
function M.delete(dir, opts)
  opts = opts or {}
  local workspace_dir = normalize_dir(dir or state.session_root or vim.fn.getcwd())
  if not workspace_dir then
    return false
  end

  state.suppress_auto_save = true
  local path = M.get_session_path(workspace_dir)
  if not is_regular_file(path) then
    if not opts.silent then
      vim.notify("No saved session to delete for " .. path_tail(workspace_dir), vim.log.levels.INFO)
    end
    return false
  end

  local ok = pcall(uv.fs_unlink, path)
  if ok and not opts.silent then
    vim.notify("Deleted session for " .. path_tail(workspace_dir), vim.log.levels.INFO)
  end
  return ok
end

function M.is_enabled()
  local exists, autocmds = pcall(vim.api.nvim_get_autocmds, {
    group = SESSION_AUGROUP,
  })
  return exists and #autocmds > 0
end

function M.enable()
  ensure_startup_detected()
  state.suppress_auto_save = false

  vim.api.nvim_create_augroup(SESSION_AUGROUP, { clear = true })

  vim.api.nvim_create_autocmd("StdinReadPre", {
    group = SESSION_AUGROUP,
    pattern = "*",
    desc = "Skip workspace session auto-restore/save when reading from stdin",
    callback = function()
      state.started_from_stdin = true
      state.workspace_mode = false
    end,
  })

  vim.api.nvim_create_autocmd("VimEnter", {
    group = SESSION_AUGROUP,
    pattern = "*",
    nested = true,
    desc = "Auto-restore saved workspace session on startup",
    callback = function()
      if state.auto_restore_done or state.auto_restore_pending then
        return
      end
      if not M.will_auto_restore() then
        state.auto_restore_done = true
        return
      end
      state.auto_restore_pending = true
      vim.schedule(function()
        state.auto_restore_pending = false
        state.auto_restore_done = true
        if not state.started_from_stdin and state.session_root then
          M.restore(state.session_root, { silent = true })
        end
      end)
    end,
  })

  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = SESSION_AUGROUP,
    pattern = "*",
    desc = "Auto-save workspace session on exit",
    callback = function()
      if #vim.api.nvim_list_uis() == 0 or state.suppress_auto_save then
        return
      end
      local opts = get_opts()
      if not opts.enabled or not opts.auto_save then
        return
      end
      ensure_startup_detected()
      if not state.workspace_mode or not state.session_root then
        return
      end
      if is_excluded_dir(state.session_root, opts.exclude_dirs) then
        return
      end
      M.save(state.session_root, { silent = true, remove_if_empty = true })
    end,
  })

  Log:debug "enabled workspace session persistence"
end

function M.disable()
  pcall(vim.api.nvim_clear_autocmds, { group = SESSION_AUGROUP })
  state.suppress_auto_save = true
  Log:debug "disabled workspace session persistence"
end

function M.configure()
  local opts = get_opts()
  if opts.enabled then
    M.enable()
  else
    M.disable()
  end
end

function M.toggle()
  if not M.is_enabled() then
    if type(lvim.session) == "table" then
      lvim.session.enabled = true
    else
      lvim.session = true
    end
    M.enable()
    vim.notify("Workspace session persistence enabled", vim.log.levels.INFO)
    return true
  end

  M.disable()
  vim.notify("Workspace session persistence disabled", vim.log.levels.INFO)
  return false
end

---Capture internal runtime state so hot-reloading session.lua preserves startup anchors.
---@return table
function M._get_state()
  return {
    session_root = state.session_root,
    started_from_stdin = state.started_from_stdin,
    workspace_mode = state.workspace_mode,
    auto_restore_pending = state.auto_restore_pending,
    auto_restore_done = state.auto_restore_done,
    suppress_auto_save = state.suppress_auto_save,
  }
end

---Restore internal runtime state captured before hot-reloading session.lua.
---@param saved table?
function M._restore_state(saved)
  if type(saved) ~= "table" then
    return
  end
  state.session_root = saved.session_root
  state.started_from_stdin = saved.started_from_stdin == true
  state.workspace_mode = saved.workspace_mode
  state.auto_restore_pending = saved.auto_restore_pending == true
  state.auto_restore_done = saved.auto_restore_done == true
  state.suppress_auto_save = saved.suppress_auto_save == true
end

---Reset internal startup detection state (intended for unit tests).
function M._reset_state_for_tests(overrides)
  state.session_root = overrides and overrides.session_root or nil
  state.started_from_stdin = overrides and overrides.started_from_stdin or false
  state.workspace_mode = overrides and overrides.workspace_mode
  state.auto_restore_pending = overrides and overrides.auto_restore_pending or false
  state.auto_restore_done = overrides and overrides.auto_restore_done or false
  state.suppress_auto_save = overrides and overrides.suppress_auto_save or false
  state.restoring = false
end

return M
