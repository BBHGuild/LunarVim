local utils = require "lvim.utils"
local helpers = require "tests.lvim.helpers"
local spy = require "luassert.spy"

local function get_template_files(dir)
  local files = vim.fn.glob(dir .. "/*.lua", true, true)
  if #files == 0 then
    vim.wait(500, function()
      files = vim.fn.glob(dir .. "/*.lua", true, true)
      return #files > 0
    end, 10)
  end
  return files
end

describe("lsp workflow", function()
  local initialized = false

  local function ensure_initialized()
    if initialized then
      return
    end
    initialized = true
    lvim.lsp.templates_dir = join_paths(get_cache_dir(), "artifacts-lsp")
    vim.go.loadplugins = true
    local plugins = require "lvim.plugins"
    require("lvim.plugin-loader").load { plugins, lvim.plugins }
    -- trigger loading event manually for mason
    vim.api.nvim_exec_autocmds("User", { pattern = "FileOpened" })
  end

  before_each(function()
    vim.cmd [[
      let v:errmsg = ""
      let v:errors = []
    ]]
    ensure_initialized()
  end)

  after_each(function()
    local errmsg = vim.fn.eval "v:errmsg"
    local exception = vim.fn.eval "v:exception"
    local errors = vim.fn.eval "v:errors"
    assert.equal("", errmsg)
    assert.equal("", exception)
    assert.True(vim.tbl_isempty(errors))
  end)

  it("should be able to generate ftplugin templates", function()
    if utils.is_directory(lvim.lsp.templates_dir) then
      vim.fn.delete(lvim.lsp.templates_dir, "rf")
    end

    require("lvim.lsp").setup()

    local template_files = get_template_files(lvim.lsp.templates_dir)
    assert.True(utils.is_directory(lvim.lsp.templates_dir))
    assert.False(vim.tbl_isempty(template_files))
  end)

  it("should not include blacklisted servers in the generated templates", function()
    require("lvim.lsp").setup()

    local template_files = get_template_files(lvim.lsp.templates_dir)
    assert.False(vim.tbl_isempty(template_files))

    local skipped = {}
    for _, server_name in ipairs(lvim.lsp.automatic_configuration.skipped_servers) do
      skipped[server_name] = true
    end

    local first_generated_server
    for _, file in ipairs(template_files) do
      for entry in io.lines(file) do
        local server_name = entry:match [[.*setup%("(.*)"%)]]
        if server_name then
          first_generated_server = first_generated_server or server_name
          assert.falsy(skipped[server_name], string.format("blacklisted server %q found in %s", server_name, file))
        end
      end
    end

    -- Verify helpers.search_file actually inspects generated files (positive & negative checks)
    assert.truthy(first_generated_server)
    local present_cmd = string.format([[require("lvim.lsp.manager").setup(%q)]], first_generated_server)
    local present_ret, present_matches, present_err = helpers.search_file(lvim.lsp.templates_dir, present_cmd)
    assert.equal(0, present_ret)
    assert.False(vim.tbl_isempty(present_matches))
    assert.True(vim.tbl_isempty(present_err))

    local skipped_sample = lvim.lsp.automatic_configuration.skipped_servers[1]
    assert.truthy(skipped_sample)
    local skipped_cmd = string.format([[require("lvim.lsp.manager").setup(%q)]], skipped_sample)
    local skipped_ret, skipped_matches, skipped_err = helpers.search_file(lvim.lsp.templates_dir, skipped_cmd)
    assert.equal(1, skipped_ret)
    assert.True(vim.tbl_isempty(skipped_matches))
    assert.True(vim.tbl_isempty(skipped_err))
  end)

  it("should only include one server per generated template", function()
    require("lvim.lsp").setup()

    local allowed_dupes = { "tailwindcss", "ruff" }
    local template_files = get_template_files(lvim.lsp.templates_dir)
    assert.False(vim.tbl_isempty(template_files))

    for _, file in ipairs(template_files) do
      local content = {}
      for entry in io.lines(file) do
        local server_name = entry:match [[.*setup%("(.*)"%)]]
        if server_name and not vim.tbl_contains(allowed_dupes, server_name) then
          table.insert(content, server_name)
        end
      end
      local err_msg = ""
      if #content > 1 then
        err_msg = string.format(
          "found more than one server for [%q]: \n{\n %q \n}",
          file:match "[^/]*.lua$",
          table.concat(content, ", ")
        )
      end
      assert.equal("", err_msg)
    end
  end)

  it("should not attempt to re-generate ftplugin templates", function()
    require("lvim.lsp").setup()
    assert.False(vim.tbl_isempty(get_template_files(lvim.lsp.templates_dir)))

    local s = spy.on(require "lvim.lsp.templates", "generate_templates")
    local ok, err = pcall(function()
      require("lvim.lsp").setup()
      assert.spy(s):was_not_called()
    end)
    s:revert()
    assert.True(ok, err)
  end)
end)
