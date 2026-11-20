local M = {}

local Log = require "lvim.core.log"
local utils = require "lvim.utils"
local lvim_lsp_utils = require "lvim.lsp.utils"

local join_paths = _G.join_paths

local function write_file_sync(path, content, mode)
  local fd, err = io.open(path, mode or "w")
  if not fd then
    Log:error(string.format("Failed to write template [%s]: %s", path, err))
    return
  end
  fd:write(content)
  fd:close()
end

function M.remove_template_files()
  local ftplugin_dir = lvim.lsp.templates_dir
  -- remove any outdated files
  for _, file in ipairs(vim.fn.glob(ftplugin_dir .. "/*.lua", 1, 1)) do
    vim.fn.delete(file)
  end
end

---Check if we should skip generating an ftplugin file based on the server_name
---@param server_name string name of a valid language server
local function should_skip(server_name)
  return vim.tbl_contains(lvim.lsp.automatic_configuration.skipped_servers, server_name)
end

local function get_server_filetypes(server_name)
  local skipped_filetypes = lvim.lsp.automatic_configuration.skipped_filetypes
  return vim.tbl_filter(function(ft)
    return not vim.tbl_contains(skipped_filetypes, ft)
  end, lvim_lsp_utils.get_supported_filetypes(server_name) or {})
end

---Generates an ftplugin file based on the server_name in the selected directory
---@param server_name string name of a valid language server, e.g. pyright, gopls, tsserver, etc.
---@param dir string the full path to the desired directory
function M.generate_ftplugin(server_name, dir)
  if should_skip(server_name) then
    return
  end

  local filetypes = get_server_filetypes(server_name)
  for _, filetype in ipairs(filetypes) do
    filetype = filetype:match "%.([^.]*)$" or filetype
    local filename = join_paths(dir, filetype .. ".lua")
    local setup_cmd = string.format([[require("lvim.lsp.manager").setup(%q)]], server_name)
    write_file_sync(filename, setup_cmd .. "\n", "a")
  end
end

---Generates ftplugin files based on a list of server_names
---The files are generated to a runtimepath: "$LUNARVIM_RUNTIME_DIR/site/after/ftplugin/template.lua"
---@param servers_names? table list of servers to be enabled. Will add all by default
function M.generate_templates(servers_names)
  local ftplugin_dir = lvim.lsp.templates_dir
  servers_names = servers_names or lvim_lsp_utils.get_supported_servers()

  Log:debug "Templates installation in progress"

  M.remove_template_files()

  -- create the directory if it didn't exist
  if not utils.is_directory(ftplugin_dir) then
    vim.fn.mkdir(ftplugin_dir, "p")
  end

  local lines_by_ft = {}
  for _, server in ipairs(servers_names) do
    if not should_skip(server) then
      local setup_cmd = string.format([[require("lvim.lsp.manager").setup(%q)]], server)
      for _, filetype in ipairs(get_server_filetypes(server)) do
        filetype = filetype:match "%.([^.]*)$" or filetype
        lines_by_ft[filetype] = lines_by_ft[filetype] or {}
        if not vim.tbl_contains(lines_by_ft[filetype], setup_cmd) then
          table.insert(lines_by_ft[filetype], setup_cmd)
        end
      end
    end
  end

  for filetype, lines in pairs(lines_by_ft) do
    local filename = join_paths(ftplugin_dir, filetype .. ".lua")
    write_file_sync(filename, table.concat(lines, "\n") .. "\n", "w")
  end
  Log:debug "Templates installation is complete"
end

return M
