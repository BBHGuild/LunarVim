local util = require "lspconfig.util"
local uv = vim.uv or vim.loop

local PYTHON_ROOT_MARKERS = {
  "pyproject.toml",
  "setup.py",
  "setup.cfg",
  "requirements.txt",
  "Pipfile",
  "pyrightconfig.json",
}

-- Git repos with an index >= 2 MiB typically track tens or hundreds of thousands
-- of files. Without an explicit Python project marker, pointing pyright at the
-- top-level .git root causes it to crawl the entire repository tree on startup.
local LARGE_GIT_INDEX_BYTES = 2 * 1024 * 1024

local function resolve_git_index_path(root_dir)
  if type(root_dir) ~= "string" or root_dir == "" then
    return nil
  end
  local dot_git = root_dir .. "/.git"
  local stat = uv.fs_stat(dot_git)
  if not stat then
    return nil
  end
  if stat.type == "directory" then
    return dot_git .. "/index"
  end
  if stat.type == "file" then
    local f = io.open(dot_git, "r")
    if not f then
      return nil
    end
    local line = f:read "*l"
    f:close()
    local gitdir = line and line:match "^gitdir:%s*(.-)%s*$"
    if not gitdir or gitdir == "" then
      return nil
    end
    if not gitdir:match "^/" and not gitdir:match "^%a:[/\\]" then
      gitdir = root_dir .. "/" .. gitdir
    end
    return gitdir .. "/index"
  end
  return nil
end

local function is_large_git_repo(root_dir)
  local index_path = resolve_git_index_path(root_dir)
  if not index_path then
    return false
  end
  local stat = uv.fs_stat(index_path)
  return stat ~= nil and type(stat.size) == "number" and stat.size >= LARGE_GIT_INDEX_BYTES
end

local function nearest_script_or_package_root(fname, stop_dir)
  local dir = vim.fs.dirname(fname)
  if not dir or dir == "" then
    return nil
  end

  local norm_stop = stop_dir and stop_dir:gsub("/+$", "") or nil
  local cur = dir:gsub("/+$", "")
  if norm_stop and cur == norm_stop then
    -- File sits directly at the massive repo root; use fast single-file mode.
    return nil
  end

  -- Step up out of Python packages (__init__.py) so sibling package imports
  -- (e.g. `from lib import ...`) still resolve, without ever ascending to the
  -- massive monorepo root.
  while cur ~= "" and cur ~= "/" do
    local has_init = uv.fs_stat(cur .. "/__init__.py") ~= nil
    if not has_init then
      return cur
    end
    local parent = vim.fs.dirname(cur)
    if not parent or parent == cur then
      return cur
    end
    local norm_parent = parent:gsub("/+$", "")
    if norm_stop and norm_parent == norm_stop then
      return cur
    end
    cur = norm_parent
  end

  return dir
end

local function get_root_dir(fname)
  local py_root = util.root_pattern(unpack(PYTHON_ROOT_MARKERS))(fname)
  if py_root then
    return py_root
  end

  local git_root = util.root_pattern ".git"(fname)
  if git_root then
    if is_large_git_repo(git_root) then
      return nearest_script_or_package_root(fname, git_root)
    end
    return git_root
  end

  return nil
end

return {
  root_dir = get_root_dir,
  single_file_support = true,
}
