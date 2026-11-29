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

  it("reloads defaults, toggles autocmds, preserves session state, and refreshes which-key mappings", function()
    local function run_reload_sync()
      local done = false
      config:reload()
      vim.schedule(function()
        done = true
      end)
      assert.True(vim.wait(5000, function()
        return done
      end, 10))
    end

    local session = require "lvim.core.session"
    session._reset_state_for_tests { session_root = "/tmp/fake-workspace", workspace_mode = true }

    -- Configure custom options and a custom which-key mapping
    append_line(user_config_path, "lvim.save_on_focus_change = false")
    append_line(user_config_path, "lvim.markdown_format_on_save = false")
    append_line(user_config_path, "lvim.reload_config_on_save = false")
    append_line(user_config_path, 'lvim.builtin.which_key.mappings["z"] = { "<cmd>echo 1<cr>", "Temp Z" }')

    -- Simulate loaded which-key with an old stale mapping on <leader>z
    vim.keymap.set("n", " z", "<cmd>echo old<cr>")
    local orig_wk_pkg = package.loaded["which-key"]
    local registered_calls = {}
    package.loaded["which-key"] = {
      setup = function() end,
      register = function(m, o)
        registered_calls[#registered_calls + 1] = { mappings = m, opts = o }
      end,
    }

    local ok_test, test_err = pcall(function()
      run_reload_sync()

      -- Autocmd toggles reflect disabled state
      assert.is_false(require("lvim.core.autocmds").is_save_on_focus_change_enabled())
      assert.is_false(require("lvim.core.markdown_format").is_enabled())
      local reload_aus = vim.api.nvim_get_autocmds { group = "lvim_reload_config_on_save" }
      assert.equal(0, #reload_aus)

      -- Session runtime anchor survived reload
      local st = require("lvim.core.session")._get_state()
      assert.equal("/tmp/fake-workspace", st.session_root)
      assert.is_true(st.workspace_mode)

      -- Which-key received the new mapping
      assert.is_true(#registered_calls >= 2)
      assert.same({ "<cmd>echo 1<cr>", "Temp Z" }, registered_calls[1].mappings["z"])

      -- Now reset config.lua back to default (removing custom z mapping & disables) and reload
      assert(uv.fs_copyfile(default_config_path, user_config_path))
      vim.keymap.set("n", " z", "<cmd>echo stale<cr>")
      registered_calls = {}
      run_reload_sync()

      -- Removed options revert to defaults and stale <leader>z leaf mapping is deleted
      assert.is_true(require("lvim.core.autocmds").is_save_on_focus_change_enabled())
      assert.is_true(require("lvim.core.markdown_format").is_enabled())
      assert.is_nil(lvim.builtin.which_key.mappings["z"])
      assert.equal("", vim.fn.maparg(" z", "n"))
    end)

    package.loaded["which-key"] = orig_wk_pkg
    pcall(vim.keymap.del, "n", " z")
    assert.is_true(ok_test, tostring(test_err))
  end)

  it("rolls back lvim and reports failure when config.lua errors during reload", function()
    local orig_echo = vim.api.nvim_echo
    local echoed = {}
    vim.api.nvim_echo = function(chunks, history, opts)
      echoed[#echoed + 1] = chunks
      return orig_echo(chunks, history, opts)
    end

    local ok_test, test_err = pcall(function()
      lvim.leader = ","
      require("lvim.core.log"):set_level "error"
      lvim.log.level = "error"
      append_line(user_config_path, "this_function_does_not_exist()")

      local done = false
      config:reload()
      vim.schedule(function()
        done = true
      end)
      assert.True(vim.wait(5000, function()
        return done
      end, 10))

      -- Previous lvim state was preserved on reload error
      assert.equal(",", lvim.leader)
      assert.is_true(#echoed > 0)
      local msg = echoed[#echoed][1][1]
      assert.truthy(msg:find("Reload failed", 1, true))
      assert.equal("ErrorMsg", echoed[#echoed][1][2])
    end)

    vim.api.nvim_echo = orig_echo
    assert.is_true(ok_test, tostring(test_err))
  end)
end)
