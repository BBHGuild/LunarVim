local uv = vim.uv or vim.loop
local config = require "lvim.config"

local function append_line(path, line)
  local fd = assert(io.open(path, "a"))
  fd:write("\n", line, "\n")
  fd:close()
end

describe("config-loader", function()
  local user_config_path = join_paths(get_config_dir(), "config.lua")
  local default_config_path = join_paths(get_lvim_base_dir(), "utils", "installer", "config.example.lua")
  local orig_log_level

  before_each(function()
    orig_log_level = lvim.log.level
    vim.fn.mkdir(get_config_dir(), "p")
    assert(uv.fs_copyfile(default_config_path, user_config_path))
    vim.cmd [[
      let v:errmsg = ""
      let v:errors = []
    ]]
  end)

  after_each(function()
    lvim.log.level = orig_log_level
    require("lvim.core.log"):set_level(orig_log_level)
    local errmsg = vim.fn.eval "v:errmsg"
    local exception = vim.fn.eval "v:exception"
    local errors = vim.fn.eval "v:errors"
    assert.equal("", errmsg)
    assert.equal("", exception)
    assert.True(vim.tbl_isempty(errors))
  end)

  it("should be able to load user-config without errors", function()
    assert.equal(user_config_path, config:get_user_config_path())
    config:load(user_config_path)
  end)

  it("should be able to reload user-config without errors", function()
    config:load(user_config_path)
    vim.go.loadplugins = true
    local plugins = require "lvim.plugins"
    require("lvim.plugin-loader").load { plugins, lvim.plugins }

    local test_path = join_paths(get_cache_dir(), "lvim-reload-undo")
    append_line(user_config_path, string.format("vim.opt.undodir = %q", test_path))

    local reloaded = false
    config:reload()
    vim.schedule(function()
      reloaded = true
    end)

    assert.True(vim.wait(5000, function()
      return reloaded
    end, 10))
    assert.equal(test_path, vim.opt.undodir:get()[1])
  end)

  it("should not get interrupted by errors in user-config", function()
    local test_path = join_paths(get_cache_dir(), "lvim-error-undo")
    append_line(user_config_path, string.format("vim.opt.undodir = %q", test_path))
    config:load(user_config_path)
    assert.equal(test_path, vim.opt.undodir:get()[1])

    require("lvim.core.log"):set_level "error"
    lvim.log.level = "error"
    append_line(user_config_path, "ignore_me()")
    config:load(user_config_path)
    assert.equal(test_path, vim.opt.undodir:get()[1])
  end)
end)
