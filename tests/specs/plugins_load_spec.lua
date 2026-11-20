describe("plugin-loader", function()
  local plugins = require "lvim.plugins"
  local loader = require "lvim.plugin-loader"

  before_each(function()
    vim.cmd [[
      let v:errmsg = ""
      let v:errors = []
    ]]
    lvim.lsp.templates_dir = join_paths(get_cache_dir(), "artifacts-plugins")
  end)

  after_each(function()
    assert.equal("", vim.v.errmsg)
    assert.equal("", vim.v.exception)
    assert.True(vim.tbl_isempty(vim.v.errors))
  end)

  it("should be able to load default packages without errors", function()
    vim.go.loadplugins = true
    loader.load { plugins, lvim.plugins }

    local startup_plugins = {
      "lazy",
    }

    for _, plugin in ipairs(startup_plugins) do
      assert.truthy(package.loaded[plugin])
    end
  end)

  it("should be able to load lsp packages without errors", function()
    require("lvim.lsp").setup()

    local lsp_packages = {
      "lspconfig",
      "nlspsettings",
      "null-ls",
    }

    for _, plugin in ipairs(lsp_packages) do
      assert.truthy(package.loaded[plugin])
    end
  end)
end)
