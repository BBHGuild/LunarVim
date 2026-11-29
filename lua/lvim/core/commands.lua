local M = {}

function M.toggle_quickfix()
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local info = vim.fn.getwininfo(win)[1]
    if info and info.quickfix == 1 and info.loclist == 0 then
      vim.cmd "cclose"
      return
    end
  end
  vim.cmd "copen"
end

M.defaults = {
  {
    name = "QuickFixToggle",
    fn = M.toggle_quickfix,
  },
  {
    name = "BufferKill",
    fn = function(opts)
      require("lvim.core.bufferline").buf_kill("bd", nil, opts and opts.bang)
    end,
    opts = { bang = true },
  },
  {
    name = "TerminalRename",
    fn = function(opts)
      local arg = opts and opts.args ~= "" and opts.args or nil
      if arg == '""' or arg == "''" then
        arg = ""
      end
      require("lvim.core.terminal").rename_terminal(0, arg)
    end,
    opts = { nargs = "*" },
  },
  {
    name = "LvimToggleFormatOnSave",
    fn = function()
      require("lvim.core.autocmds").toggle_format_on_save()
    end,
  },
  {
    name = "LvimToggleMarkdownFormatOnSave",
    fn = function()
      require("lvim.core.markdown_format").toggle()
    end,
  },
  {
    name = "LvimToggleSaveOnFocusChange",
    fn = function()
      require("lvim.core.autocmds").toggle_save_on_focus_change()
    end,
  },
  {
    name = "LvimSessionSave",
    fn = function(opts)
      local dir = opts and opts.args ~= "" and opts.args or nil
      require("lvim.core.session").save(dir)
    end,
    opts = { nargs = "?", complete = "dir" },
  },
  {
    name = "LvimSessionRestore",
    fn = function(opts)
      local dir = opts and opts.args ~= "" and opts.args or nil
      require("lvim.core.session").restore(dir)
    end,
    opts = { nargs = "?", complete = "dir" },
  },
  {
    name = "LvimSessionDelete",
    fn = function(opts)
      local dir = opts and opts.args ~= "" and opts.args or nil
      require("lvim.core.session").delete(dir)
    end,
    opts = { nargs = "?", complete = "dir" },
  },
  {
    name = "LvimToggleSession",
    fn = function()
      require("lvim.core.session").toggle()
    end,
  },
  {
    name = "LvimInfo",
    fn = function()
      require("lvim.core.info").toggle_popup(vim.bo.filetype)
    end,
  },
  {
    name = "LvimDocs",
    fn = function()
      local documentation_url = "https://www.lunarvim.org/docs/beginners-guide"
      if vim.ui.open then
        vim.ui.open(documentation_url)
      else
        vim.notify("Opening docs in a browser is not supported on your OS", vim.log.levels.WARN)
      end
    end,
  },
  {
    name = "LvimCacheReset",
    fn = function()
      require("lvim.utils.hooks").reset_cache()
    end,
  },
  {
    name = "LvimReload",
    fn = function()
      require("lvim.config"):reload()
    end,
  },
  {
    name = "LvimUpdate",
    fn = function()
      require("lvim.bootstrap"):update()
    end,
  },
  {
    name = "LvimSyncCorePlugins",
    fn = function()
      require("lvim.plugin-loader").sync_core_plugins()
    end,
  },
  {
    name = "LvimChangelog",
    fn = function()
      require("lvim.core.telescope.custom-finders").view_lunarvim_changelog()
    end,
  },
  {
    name = "LvimVersion",
    fn = function()
      print(require("lvim.utils.git").get_lvim_version())
    end,
  },
  {
    name = "LvimOpenlog",
    fn = function()
      vim.cmd.edit(require("lvim.core.log").get_path())
    end,
  },
}

function M.load(collection)
  local common_opts = { force = true }
  for _, cmd in pairs(collection) do
    local opts = vim.tbl_deep_extend("force", common_opts, cmd.opts or {})
    vim.api.nvim_create_user_command(cmd.name, cmd.fn, opts)
  end
end

return M
