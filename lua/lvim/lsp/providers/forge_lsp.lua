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

local function on_new_config(new_config, new_root_dir)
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

local function get_root_dir(fname)
  return util.root_pattern("foundry.toml", "hardhat.config.js", "hardhat.config.ts", "remappings.txt", ".git")(fname)
    or vim.fs.dirname(fname)
    or vim.fn.getcwd()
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

return {
  cmd = cmd,
  filetypes = { "solidity" },
  root_dir = get_root_dir,
  on_new_config = on_new_config,
}
