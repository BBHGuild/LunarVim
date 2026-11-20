local uv = vim.uv or vim.loop

local M = {}

local function collect_files(path, files)
  local stat = uv.fs_stat(path)
  if not stat then
    return false, "no such file or directory: " .. tostring(path)
  end

  if stat.type == "file" then
    table.insert(files, path)
    return true
  end

  if stat.type ~= "directory" then
    return true
  end

  local handle, err = uv.fs_scandir(path)
  if not handle then
    return false, err
  end

  while true do
    local name, entry_type = uv.fs_scandir_next(handle)
    if not name then
      break
    end
    local child = join_paths(path, name)
    if not entry_type then
      local child_stat = uv.fs_stat(child)
      entry_type = child_stat and child_stat.type
    end
    if entry_type == "file" then
      table.insert(files, child)
    elseif entry_type == "directory" then
      local ok, sub_err = collect_files(child, files)
      if not ok then
        return false, sub_err
      end
    end
  end

  return true
end

---Recursively search a file or directory for a plain-text substring.
---@param path string file or directory path
---@param query string literal substring to search for
---@return integer ret 0 if matches found, 1 if no matches, 2 on I/O error
---@return string[] stdout matching lines formatted as `path:lnum:line`
---@return string[] stderr error messages
function M.search_file(path, query)
  local files = {}
  local ok, err = collect_files(path, files)
  if not ok then
    return 2, {}, { err }
  end

  local matches = {}
  local stderr = {}
  for _, filepath in ipairs(files) do
    local fd, open_err = io.open(filepath, "r")
    if not fd then
      table.insert(stderr, open_err)
    else
      local lnum = 0
      for line in fd:lines() do
        lnum = lnum + 1
        if line:find(query, 1, true) then
          table.insert(matches, string.format("%s:%d:%s", filepath, lnum, line))
        end
      end
      fd:close()
    end
  end

  if #stderr > 0 then
    return 2, matches, stderr
  end

  return #matches > 0 and 0 or 1, matches, stderr
end

return M
