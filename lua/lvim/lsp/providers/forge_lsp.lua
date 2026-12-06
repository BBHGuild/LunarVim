local configs = require "lspconfig.configs"
local util = require "lspconfig.util"
local uv = vim.uv or vim.loop

local cmd = { "forge", "lsp", "--stdio" }
if vim.fn.executable "forge" ~= 1 then
  for _, candidate in ipairs { "~/.foundry/bin/forge", "~/.cargo/bin/forge" } do
    local expanded = vim.fn.expand(candidate)
    if vim.fn.executable(expanded) == 1 then
      cmd[1] = expanded
      break
    end
  end
end

-- Mirrors solar-lsp's default excluded directories so we only count files
-- that `forge lsp` would eagerly index into a single in-memory analysis pass.
local EXCLUDED_DIRS = {
  artifacts = true,
  broadcast = true,
  build = true,
  cache = true,
  dist = true,
  lib = true,
  node_modules = true,
  out = true,
  target = true,
}

-- Workspaces with hundreds of independent .sol files (such as PoC collections
-- like DeFiHackLabs) cause `forge lsp` / solar-lsp eager workspace indexing to
-- consume multiple gigabytes of RAM and trigger OOM kills. Above this limit,
-- switch solar-lsp to on-demand open-file indexing (which still loads
-- foundry.toml, remappings, and transitive imports) and disable whole-repo
-- `forge lint` flychecks.
local MAX_EAGER_INDEX_FILES = 100
local MAX_SCAN_DIRS = 2000

local function exceeds_sol_file_limit(root_dir, limit)
  if type(root_dir) ~= "string" or root_dir == "" then
    return false
  end

  local normalized_root = root_dir:gsub("/+$", "")
  if normalized_root == "" then
    normalized_root = "/"
  end

  local stack = { normalized_root }
  local sol_count = 0
  local visited_dirs = 0

  while #stack > 0 do
    if visited_dirs >= MAX_SCAN_DIRS then
      -- Massive directory trees (e.g. monorepos with thousands of nested folders)
      -- should always use on-demand indexing rather than falling back to eager
      -- whole-workspace indexing when the scan budget is exhausted.
      return true
    end

    local dir = stack[#stack]
    stack[#stack] = nil
    visited_dirs = visited_dirs + 1

    local prefix = dir == "/" and "" or dir
    local handle = uv.fs_scandir(dir)
    if handle then
      while true do
        local name, entry_type = uv.fs_scandir_next(handle)
        if not name then
          break
        end

        local full_path = prefix .. "/" .. name
        if entry_type == nil then
          local stat = uv.fs_lstat(full_path)
          entry_type = stat and stat.type or nil
        end

        if entry_type == "file" then
          if #name > 4 and name:sub(-4) == ".sol" then
            sol_count = sol_count + 1
            if sol_count > limit then
              return true
            end
          end
        elseif entry_type == "directory" then
          if name:sub(1, 1) ~= "." and not EXCLUDED_DIRS[name] then
            if not uv.fs_lstat(full_path .. "/.git") then
              stack[#stack + 1] = full_path
            end
          end
        end
      end
    end
  end

  return false
end

local PROJECT_CONFIG_MARKERS = {
  "foundry.toml",
  "hardhat.config.js",
  "hardhat.config.ts",
  "remappings.txt",
}

local function normalize_root(path)
  if type(path) ~= "string" or path == "" then
    return nil
  end
  local clean = (util.path and util.path.sanitize and util.path.sanitize(path)) or path
  if clean ~= "/" and not clean:match "^%a:[/\\]$" then
    clean = clean:gsub("[/\\]+$", "")
  end
  return clean
end

local function is_under_dir(path, dir)
  local p = normalize_root(path)
  local d = normalize_root(dir)
  if not p or not d then
    return false
  end
  if p == d then
    return true
  end
  if d == "/" or d:match "^%a:[/\\]$" then
    return p:sub(1, #d) == d
  end
  return p:sub(1, #d + 1) == d .. "/"
end

local function get_clients_compat(filter)
  if vim.lsp.get_clients then
    return vim.lsp.get_clients(filter)
  end
  return util.get_lsp_clients(filter)
end

local function get_root_dir(fname)
  if type(fname) == "string" and fname ~= "" then
    local path = (util.strip_archive_subpath and util.strip_archive_subpath(fname)) or fname
    local start_dir = vim.fn.isdirectory(path) == 1 and path or vim.fs.dirname(path)
    if start_dir and start_dir ~= "" then
      local marker = vim.fs.find(PROJECT_CONFIG_MARKERS, { path = start_dir, upward = true })[1]
      if marker and vim.fn.isdirectory(marker) == 0 then
        return vim.fs.dirname(marker)
      end
      local git_marker = vim.fs.find(".git", { path = start_dir, upward = true })[1]
      if git_marker then
        return vim.fs.dirname(git_marker)
      end
      return start_dir
    end
  end
  return util.root_pattern("foundry.toml", "hardhat.config.js", "hardhat.config.ts", "remappings.txt", ".git")(fname)
    or vim.fs.dirname(fname)
    or vim.fn.getcwd()
end

local function find_exact_root_client(clients_map, root_dir, server_name)
  local norm_root = normalize_root(root_dir)
  if not norm_root then
    return nil
  end
  local ids = clients_map and clients_map[root_dir]
  if type(ids) == "table" then
    for _, id in ipairs(ids) do
      local client = vim.lsp.get_client_by_id(id)
      if client and client.name == server_name and not (client.is_stopped and client:is_stopped()) then
        if normalize_root(client.config and client.config.root_dir) == norm_root then
          return client
        end
      end
    end
  end
  for _, client in ipairs(get_clients_compat { name = server_name }) do
    if not (client.is_stopped and client:is_stopped()) then
      if normalize_root(client.config and client.config.root_dir) == norm_root then
        return client
      end
    end
  end
  return nil
end

local function patch_manager_exact_root(manager)
  if not manager or manager._lvim_exact_root_patched then
    return
  end
  manager._lvim_exact_root_patched = true
  local orig_add = manager.add
  manager.add = function(self, root_dir, single_file, bufnr)
    if single_file or type(root_dir) ~= "string" or root_dir == "" then
      return orig_add(self, root_dir, single_file, bufnr)
    end
    root_dir = normalize_root(root_dir) or root_dir
    local new_config = self.make_config(root_dir)
    local exact = find_exact_root_client(self._clients, root_dir, new_config.name)
    if exact then
      if type(self._attach_and_cache) == "function" then
        self:_attach_and_cache(bufnr, root_dir, exact.id)
      else
        vim.lsp.buf_attach_client(bufnr, exact.id)
      end
      return
    end
    -- Spawn a dedicated forge_lsp client per exact foundry root rather than reusing
    -- an enclosing umbrella client (whose on-demand indexing.exclude={"**"} ignores
    -- nested 0x.../foundry.toml files and emits false "file not found" diagnostics)
    -- or merging huge parent repos into an eager small 0x client via workspaceFolders.
    return self:_start_new_client(bufnr, new_config, root_dir, false)
  end
end

local function get_forge_lsp_manager()
  local ok_lsp, lspconfig = pcall(require, "lspconfig")
  if ok_lsp and lspconfig and lspconfig.forge_lsp and lspconfig.forge_lsp.manager then
    return lspconfig.forge_lsp.manager
  end
  if configs.forge_lsp and configs.forge_lsp.manager then
    return configs.forge_lsp.manager
  end
  return nil
end

local function reconcile_buffer_root(bufnr, manager_override)
  if not bufnr or bufnr == 0 then
    bufnr = vim.api.nvim_get_current_buf()
  end
  if not vim.api.nvim_buf_is_valid(bufnr) or not vim.api.nvim_buf_is_loaded(bufnr) then
    return false
  end
  if vim.bo[bufnr].filetype ~= "solidity" or vim.bo[bufnr].buftype ~= "" then
    return false
  end
  local bufname = vim.api.nvim_buf_get_name(bufnr)
  if bufname == "" or bufname:match "^%a+://" then
    return false
  end

  local attached = get_clients_compat { bufnr = bufnr, name = "forge_lsp" }
  if #attached == 0 then
    return false
  end

  local expected_root = normalize_root(get_root_dir(bufname))
  if not expected_root then
    return false
  end

  local has_exact = false
  local mismatched = {}
  for _, client in ipairs(attached) do
    local c_root = normalize_root(client.config and client.config.root_dir)
    if c_root == expected_root then
      has_exact = true
    else
      mismatched[#mismatched + 1] = client
    end
  end

  if has_exact and #mismatched == 0 then
    return false
  end

  local manager = manager_override or get_forge_lsp_manager()
  if not manager then
    return false
  end

  if vim.b[bufnr]._lvim_forge_lsp_reconciling == expected_root then
    return false
  end
  vim.b[bufnr]._lvim_forge_lsp_reconciling = expected_root

  patch_manager_exact_root(manager)
  for _, client in ipairs(mismatched) do
    pcall(vim.lsp.buf_detach_client, bufnr, client.id)
  end
  if not has_exact then
    if type(manager.try_add_wrapper) == "function" then
      manager:try_add_wrapper(bufnr, expected_root)
    elseif type(manager.add) == "function" then
      manager:add(expected_root, false, bufnr)
    end
  end

  vim.schedule(function()
    if vim.api.nvim_buf_is_valid(bufnr) then
      vim.b[bufnr]._lvim_forge_lsp_reconciling = nil
    end
  end)
  return true
end

local function on_new_config(new_config, new_root_dir)
  patch_manager_exact_root(get_forge_lsp_manager())

  if not exceeds_sol_file_limit(new_root_dir, MAX_EAGER_INDEX_FILES) then
    return
  end

  local init_options = vim.deepcopy(new_config.init_options or {})
  if init_options.indexing == nil then
    init_options.indexing = {
      exclude = { "**" },
    }
  end
  if init_options.flychecks == nil then
    init_options.flychecks = {}
  end
  new_config.init_options = init_options

  pcall(function()
    local Log = require "lvim.core.log"
    Log:debug(
      string.format(
        "forge_lsp: large Solidity workspace (>%d .sol files) at %s; using on-demand open-file indexing",
        MAX_EAGER_INDEX_FILES,
        new_root_dir
      )
    )
  end)
end

if not configs.forge_lsp then
  configs.forge_lsp = {
    default_config = {
      cmd = cmd,
      filetypes = { "solidity" },
      root_dir = get_root_dir,
      on_new_config = on_new_config,
      settings = {},
    },
  }
end

if configs.forge_lsp and type(configs.forge_lsp.setup) == "function" and not configs.forge_lsp._lvim_setup_wrapped then
  configs.forge_lsp._lvim_setup_wrapped = true
  local orig_setup = configs.forge_lsp.setup
  configs.forge_lsp.setup = function(user_config)
    local res = orig_setup(user_config)
    patch_manager_exact_root(configs.forge_lsp.manager)
    return res
  end
end

local root_augroup = vim.api.nvim_create_augroup("LvimForgeLspRoots", { clear = true })
vim.api.nvim_create_autocmd("BufWritePost", {
  group = root_augroup,
  pattern = { "foundry.toml", "remappings.txt" },
  callback = function(args)
    local cfg_path = vim.api.nvim_buf_get_name(args.buf)
    local cfg_dir = cfg_path ~= "" and normalize_root(vim.fs.dirname(cfg_path)) or nil
    if not cfg_dir then
      return
    end
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "solidity" then
        local bname = vim.api.nvim_buf_get_name(buf)
        if bname ~= "" and is_under_dir(bname, cfg_dir) then
          reconcile_buffer_root(buf)
        end
      end
    end
  end,
})
vim.api.nvim_create_autocmd("BufEnter", {
  group = root_augroup,
  callback = function(args)
    if vim.api.nvim_buf_is_valid(args.buf) and vim.bo[args.buf].filetype == "solidity" then
      reconcile_buffer_root(args.buf)
    end
  end,
})

return setmetatable({
  cmd = cmd,
  filetypes = { "solidity" },
  root_dir = get_root_dir,
  on_new_config = on_new_config,
}, {
  __index = {
    patch_manager_exact_root = patch_manager_exact_root,
    reconcile_buffer_root = reconcile_buffer_root,
  },
})
