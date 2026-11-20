local M = {}
local uv = vim.uv or vim.loop

--- Returns a table with the default values that are missing.
--- either parameter can be empty.
---@param config table table containing entries that take priority over defaults
---@param default_config table table containing default values if found
function M.apply_defaults(config, default_config)
  config = config or {}
  default_config = default_config or {}
  local new_config = vim.tbl_deep_extend("keep", vim.empty_dict(), config)
  new_config = vim.tbl_deep_extend("keep", new_config, default_config)
  return new_config
end

--- Checks whether a given path exists and is a file.
---@param path string path to check
---@return boolean
function M.is_file(path)
  local stat = uv.fs_stat(path)
  return stat and stat.type == "file" or false
end

--- Checks whether a given path exists and is a directory
---@param path string path to check
---@return boolean
function M.is_directory(path)
  local stat = uv.fs_stat(path)
  return stat and stat.type == "directory" or false
end

M.join_paths = _G.join_paths

---Write data to a file
---@param path string can be full or relative to `cwd`
---@param txt string|table text to be written, uses `vim.inspect` internally for tables
---@param flag string used to determine access mode, common flags: "w" for `overwrite` or "a" for `append`
function M.write_file(path, txt, flag)
  local data = type(txt) == "string" and txt or vim.inspect(txt)
  uv.fs_open(path, flag, 438, function(open_err, fd)
    if open_err then
      vim.schedule(function()
        require("lvim.core.log"):error(string.format("Failed to open [%s]: %s", path, open_err))
      end)
      return
    end
    uv.fs_write(fd, data, -1, function(write_err)
      uv.fs_close(fd, function(close_err)
        local err = write_err or close_err
        if err then
          vim.schedule(function()
            require("lvim.core.log"):error(string.format("Failed to write [%s]: %s", path, err))
          end)
        end
      end)
    end)
  end)
end

---Copies a file or directory recursively
---@param source string
---@param destination string
function M.fs_copy(source, destination)
  local source_stats = assert(uv.fs_stat(source))

  if source_stats.type == "file" then
    assert(uv.fs_copyfile(source, destination))
    return
  elseif source_stats.type == "directory" then
    local handle = assert(uv.fs_scandir(source))

    assert(uv.fs_mkdir(destination, source_stats.mode))

    while true do
      local name = uv.fs_scandir_next(handle)
      if not name then
        break
      end

      M.fs_copy(M.join_paths(source, name), M.join_paths(destination, name))
    end
  end
end

return M
