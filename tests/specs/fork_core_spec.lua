local autocmds = require "lvim.core.autocmds"
local bufferline = require "lvim.core.bufferline"
local commands = require "lvim.core.commands"
local compat = require "lvim.compat"
local keymappings = require "lvim.keymappings"
local markdown_format = require "lvim.core.markdown_format"
local navigation = require "lvim.core.navigation"
local session = require "lvim.core.session"
local split_winbar = require "lvim.core.split-winbar"
local terminal = require "lvim.core.terminal"

local function ensure_lspconfig_rtp()
  if pcall(require, "lspconfig.util") then
    return
  end
  local lspconfig_dir = join_paths(get_runtime_dir(), "site", "pack", "lazy", "opt", "nvim-lspconfig")
  if vim.fn.isdirectory(lspconfig_dir) == 1 then
    vim.opt.rtp:append(lspconfig_dir)
  end
end

local function ensure_telescope_rtp()
  if pcall(require, "telescope.builtin") then
    return true
  end
  local opt_dir = join_paths(get_runtime_dir(), "site", "pack", "lazy", "opt")
  for _, plugin in ipairs { "plenary.nvim", "telescope.nvim" } do
    local dir = join_paths(opt_dir, plugin)
    if vim.fn.isdirectory(dir) == 1 then
      vim.opt.rtp:append(dir)
    end
  end
  return pcall(require, "telescope.builtin")
end

describe("fork core modules", function()
  local created_bufs = {}

  local function track_buf(bufnr)
    created_bufs[#created_bufs + 1] = bufnr
    return bufnr
  end

  local function make_fake_term_buf(name, listed)
    local buf = track_buf(vim.api.nvim_create_buf(listed ~= false, true))
    vim.api.nvim_buf_set_name(buf, name)
    return buf
  end

  before_each(function()
    created_bufs = {}
    vim.cmd [[
      let v:errmsg = ""
      let v:errors = []
    ]]
  end)

  after_each(function()
    pcall(vim.cmd, "cclose")
    pcall(vim.cmd, "lclose")
    if vim.fn.tabpagenr "$" > 1 then
      pcall(vim.cmd, "tabonly!")
    end
    if #vim.api.nvim_tabpage_list_wins(0) > 1 then
      pcall(vim.cmd, "only!")
    end
    for _, buf in ipairs(created_bufs) do
      if vim.api.nvim_buf_is_valid(buf) then
        pcall(vim.api.nvim_buf_delete, buf, { force = true })
      end
    end
    terminal.invalidate_terminal_cache()

    assert.equal("", vim.fn.eval "v:errmsg")
    assert.equal("", vim.fn.eval "v:exception")
    assert.True(vim.tbl_isempty(vim.fn.eval "v:errors"))
  end)

  describe("lvim.compat", function()
    it("is idempotent and supports table and positional vim.validate forms", function()
      compat.setup()
      local validate_ref = vim.validate
      compat.setup()
      assert.equal(validate_ref, vim.validate)

      -- Legacy table form with short type aliases and optional flag
      assert.has_no.errors(function()
        vim.validate {
          str_val = { "hello", "s" },
          num_val = { 42, "n" },
          tbl_val = { {}, "t" },
          bool_val = { true, "b" },
          fn_val = { function() end, "f" },
          callable_val = { setmetatable({}, { __call = function() end }), "c" },
          union_val = { 10, { "s", "n" } },
          opt_val = { nil, "s", true },
        }
      end)

      assert.has_error(function()
        vim.validate {
          bad_val = { 123, "s" },
        }
      end)

      -- Modern positional form
      assert.has_no.errors(function()
        vim.validate("pos_str", "ok", "string")
        vim.validate("pos_opt", nil, "number", true)
      end)

      assert.has_error(function()
        vim.validate("pos_bad", 99, "string")
      end)
    end)

    it("supports diagnostic.is_disabled(nil, ns) and diagnostic.disable", function()
      compat.setup()
      local buf = track_buf(vim.api.nvim_create_buf(false, true))
      local ns = vim.api.nvim_create_namespace "lvim_compat_test_ns"

      vim.api.nvim_win_set_buf(0, buf)
      vim.diagnostic.enable(true, { bufnr = buf, ns_id = ns })
      vim.diagnostic.enable(true, { ns_id = ns })

      assert.is_false(vim.diagnostic.is_disabled(buf, ns))
      assert.is_false(vim.diagnostic.is_disabled(nil, ns))

      vim.diagnostic.disable(buf, ns)
      assert.is_true(vim.diagnostic.is_disabled(buf, ns))
      assert.is_true(vim.diagnostic.is_disabled { bufnr = buf, ns_id = ns })

      vim.diagnostic.disable(nil, ns)
      assert.is_true(vim.diagnostic.is_disabled(nil, ns))

      vim.diagnostic.enable(true, { bufnr = buf, ns_id = ns })
      vim.diagnostic.enable(true, { ns_id = ns })
      assert.is_false(vim.diagnostic.is_disabled(nil, ns))
    end)

    it("wraps LSP client methods for both dot-call and colon-call including request_sync", function()
      local calls = {}
      local client = {
        request = function(self, method, params, handler, bufnr)
          calls[#calls + 1] = { fn = "request", self = self, method = method, params = params, bufnr = bufnr }
          return true, 1
        end,
        request_sync = function(self, method, params, timeout_ms, bufnr)
          calls[#calls + 1] = {
            fn = "request_sync",
            self = self,
            method = method,
            params = params,
            timeout_ms = timeout_ms,
            bufnr = bufnr,
          }
          return { result = { ok = true } }
        end,
      }

      compat.wrap_lsp_client(client)
      local wrapped_req = client.request
      compat.wrap_lsp_client(client)
      assert.is_true(client._lvim_wrapped)
      assert.equal(wrapped_req, client.request)

      -- Dot-call (legacy plugin call without self)
      local ok1, id1 = client.request("textDocument/hover", { line = 1 }, nil, 0)
      assert.is_true(ok1)
      assert.equal(1, id1)
      assert.equal(client, calls[1].self)
      assert.equal("textDocument/hover", calls[1].method)

      -- Colon-call (select(1, ...) == client must not double-prepend self)
      client:request("textDocument/definition", { line = 2 }, nil, 0)
      assert.equal(client, calls[2].self)
      assert.equal("textDocument/definition", calls[2].method)

      -- Dot-call and colon-call on request_sync
      local res_dot = client.request_sync("textDocument/formatting", { tabSize = 2 }, 500, 0)
      assert.same({ result = { ok = true } }, res_dot)
      assert.equal(client, calls[3].self)
      assert.equal(500, calls[3].timeout_ms)

      local res_colon = client:request_sync("textDocument/codeAction", { only = {} }, 250, 0)
      assert.same({ result = { ok = true } }, res_colon)
      assert.equal(client, calls[4].self)
      assert.equal(250, calls[4].timeout_ms)
    end)
  end)

  describe("lvim.core.terminal and lvim.core.navigation", function()
    it("deduplicates terminal labels, formats custom names, and invalidates cache on rename_terminal", function()
      local b1 = make_fake_term_buf("term:///tmp/app-service//101:/bin/bash;#toggleterm#1", true)
      local b2 = make_fake_term_buf("term:///tmp/app-service//102:/bin/bash;#toggleterm#2", true)
      terminal.invalidate_terminal_cache()

      local info1 = terminal.get_terminal_info(b1)
      assert.is_not_nil(info1)
      assert.equal("app-service", info1.dir_name)
      assert.equal("bash", info1.shell_name)
      assert.is_nil(info1.custom_name)

      assert.equal("app-service (bash)", terminal.get_terminal_label(b1))
      assert.equal("app-service (bash #2)", terminal.get_terminal_label(b2))

      -- Renaming b1 invalidates the cache immediately and leaves b2 as the sole default-named terminal
      local callback_name
      terminal.rename_terminal(b1, "  backend  ", function(_, cname)
        callback_name = cname
      end)
      assert.equal("backend", callback_name)
      assert.equal("backend", terminal.get_terminal_info(b1).custom_name)
      assert.equal("backend", terminal.get_terminal_label(b1))
      assert.equal("backend  [app-service · bash]", terminal.get_terminal_label(b1, { picker = true }))
      assert.equal("app-service (bash)", terminal.get_terminal_label(b2))

      -- Renaming b2 to the same custom name deduplicates custom labels
      terminal.rename_terminal(b2, "backend")
      assert.equal("backend", terminal.get_terminal_label(b1))
      assert.equal("backend #2", terminal.get_terminal_label(b2))

      -- Empty/whitespace name resets back to default dir (shell) label
      terminal.rename_terminal(b1, "   ")
      terminal.rename_terminal(b2, "")
      assert.is_nil(terminal.get_terminal_info(b1).custom_name)
      assert.equal("app-service (bash)", terminal.get_terminal_label(b1))
      assert.equal("app-service (bash #2)", terminal.get_terminal_label(b2))
    end)

    it("focus_main_window skips AUX_FILETYPES (including toggleterm) and floating windows", function()
      assert.is_true(navigation.AUX_FILETYPES.toggleterm)
      assert.is_true(navigation.AUX_FILETYPES.NvimTree)
      assert.is_true(navigation.AUX_FILETYPES.qf)

      local main_buf = track_buf(vim.api.nvim_create_buf(true, false))
      vim.bo[main_buf].buftype = ""
      vim.bo[main_buf].filetype = "lua"
      local main_win = vim.api.nvim_get_current_win()
      vim.api.nvim_win_set_buf(main_win, main_buf)

      -- Open a toggleterm auxiliary split window
      vim.cmd "split"
      local term_win = vim.api.nvim_get_current_win()
      local term_buf = track_buf(vim.api.nvim_create_buf(false, true))
      vim.bo[term_buf].filetype = "toggleterm"
      vim.api.nvim_win_set_buf(term_win, term_buf)

      navigation.focus_main_window()
      assert.equal(main_win, vim.api.nvim_get_current_win())

      -- Open a floating window and verify focus_main_window returns to main_win
      local float_buf = track_buf(vim.api.nvim_create_buf(false, true))
      local float_win = vim.api.nvim_open_win(float_buf, true, {
        relative = "editor",
        row = 1,
        col = 1,
        width = 20,
        height = 5,
      })
      assert.equal(float_win, vim.api.nvim_get_current_win())

      navigation.focus_main_window()
      assert.equal(main_win, vim.api.nvim_get_current_win())
      pcall(vim.api.nvim_win_close, float_win, true)
    end)

    it("exposes backward-compatible navigation helpers on lvim.core.terminal", function()
      local helpers = {
        "focus_main_window",
        "switch_recent_buffer",
        "open_buffer_picker",
        "toggle_explorer",
        "find_files",
        "live_grep",
        "toggle_lazygit",
        "recent_files",
        "toggle_terminal_normal_mode",
        "open_leader_menu",
      }
      for _, name in ipairs(helpers) do
        assert.is_function(terminal[name], "missing terminal." .. name)
        assert.equal(navigation[name], terminal[name])
      end
    end)

    it("resolves submodule git and project roots from files and live terminal buffers", function()
      local tmp = vim.fn.tempname()
      local sub = tmp .. "/sub-mod"
      local sub_src = sub .. "/src"
      local incident = tmp .. "/incident-a"
      local incident_src = incident .. "/src"
      vim.fn.mkdir(tmp .. "/.git", "p")
      vim.fn.mkdir(sub_src, "p")
      vim.fn.mkdir(incident_src, "p")
      -- Submodule uses a .git file rather than a directory
      vim.fn.writefile({ "gitdir: ../.git/modules/sub-mod" }, sub .. "/.git")
      vim.fn.writefile({ "[profile.default]" }, incident .. "/foundry.toml")
      local sub_file = sub_src .. "/Token.sol"
      local incident_file = incident_src .. "/Exploit.sol"
      vim.fn.writefile({ "// sub" }, sub_file)
      vim.fn.writefile({ "// incident" }, incident_file)

      local orig_patterns = lvim.builtin.project.patterns
      lvim.builtin.project.patterns = { ".git", "foundry.toml" }

      local ok, err = pcall(function()
        -- Regular file inside submodule resolves both git and project root to submodule
        local fbuf = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_set_name(fbuf, sub_file)
        assert.equal(sub, terminal.resolve_git_root(false, fbuf))
        assert.equal(sub, terminal.resolve_project_root(fbuf))
        assert.equal(vim.fn.getcwd(), terminal.resolve_git_root(true, fbuf))

        -- Regular file inside foundry.toml incident subdir resolves project root to incident, git root to umbrella
        local ibuf = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_set_name(ibuf, incident_file)
        assert.equal(incident, terminal.resolve_project_root(ibuf))
        assert.equal(tmp, terminal.resolve_git_root(false, ibuf))

        -- Flat-repo 0x<40-hex> address dir and 0x<64-hex> tx-hash dir resolve project root to the 0x dir
        -- while git root still resolves to the flat repo root
        local addr_dir = tmp .. "/test/Addresses/bsc/liquidityPools/PancakeSwapV2/2021/0x00093912A2Bc24E76efDa5625cD7dc3c4341b5c8"
        local addr_src = addr_dir .. "/src"
        local tx_dir = tmp .. "/test/2026/11/0xd5a678978cfece2a1a6d31696d2e92af4be6a0e57e29f12000d138296a8679fd"
        local tx_src = tx_dir .. "/src"
        vim.fn.mkdir(addr_src, "p")
        vim.fn.mkdir(tx_src, "p")
        local addr_file = addr_src .. "/Pair.sol"
        local tx_file = tx_src .. "/Exploit.sol"
        vim.fn.writefile({ "// pair" }, addr_file)
        vim.fn.writefile({ "// exploit" }, tx_file)

        local abuf = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_set_name(abuf, addr_file)
        assert.equal(addr_dir, terminal.resolve_project_root(abuf))
        assert.equal(tmp, terminal.resolve_git_root(false, abuf))

        local txbuf = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_set_name(txbuf, tx_file)
        assert.equal(tx_dir, terminal.resolve_project_root(txbuf))
        assert.equal(tmp, terminal.resolve_git_root(false, txbuf))

        -- Non-hex repo root file still resolves to repo root
        local root_file = tmp .. "/foundry.toml"
        vim.fn.writefile({ "[profile.default]" }, root_file)
        local rbuf = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_set_name(rbuf, root_file)
        assert.equal(tmp, terminal.resolve_project_root(rbuf))
        assert.equal(tmp, terminal.resolve_git_root(false, rbuf))

        -- Terminal buffer name fallback resolves submodule cwd
        local tbuf = make_fake_term_buf("term://" .. sub_src .. "//999999:/bin/sh", true)
        assert.equal(sub_src, terminal.get_terminal_cwd(tbuf))
        assert.equal(sub, terminal.resolve_git_root(false, tbuf))
        assert.equal(sub, terminal.resolve_project_root(tbuf))

        -- Live terminal buffer: /proc/<pid>/cwd reflects cd into submodule
        local live_buf = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_win_set_buf(0, live_buf)
        local job_id = vim.fn.termopen({ "sh", "-c", "cd " .. vim.fn.shellescape(sub_src) .. " && sleep 5" }, {
          cwd = tmp,
        })
        assert.is_true(job_id > 0)
        local resolved_cwd = nil
        vim.wait(1000, function()
          resolved_cwd = terminal.get_terminal_cwd(live_buf)
          return resolved_cwd == sub_src
        end, 20)
        assert.equal(sub_src, resolved_cwd)
        assert.equal(sub, terminal.resolve_git_root(false, live_buf))
        assert.equal(sub, terminal.resolve_project_root(live_buf))
        pcall(vim.fn.jobstop, job_id)
      end)

      lvim.builtin.project.patterns = orig_patterns
      vim.fn.delete(tmp, "rf")
      assert.is_true(ok, tostring(err))
    end)

    it("opens listed terminal buffer rooted at submodule from lir, files, and NvimTree", function()
      local tmp = vim.fn.tempname()
      local sub = tmp .. "/sub-mod"
      local sub_src = sub .. "/src"
      vim.fn.mkdir(tmp .. "/.git", "p")
      vim.fn.mkdir(sub_src, "p")
      vim.fn.writefile({ "gitdir: ../.git/modules/sub-mod" }, sub .. "/.git")
      local sub_file = sub_src .. "/Token.sol"
      vim.fn.writefile({ "// sub" }, sub_file)

      local orig_patterns = lvim.builtin.project.patterns
      local orig_shell = lvim.builtin.terminal and lvim.builtin.terminal.shell
      local orig_lir = package.loaded["lir"]
      local orig_nt_api = package.loaded["nvim-tree.api"]
      lvim.builtin.project.patterns = { ".git", "foundry.toml" }
      lvim.builtin.terminal.shell = "sh"

      local spawned_jobs = {}
      local function stop_buf_job(buf)
        if buf and vim.api.nvim_buf_is_valid(buf) then
          local ok_j, jid = pcall(vim.api.nvim_buf_get_var, buf, "terminal_job_id")
          if ok_j and type(jid) == "number" and jid > 0 then
            spawned_jobs[#spawned_jobs + 1] = jid
          end
        end
      end

      local function set_lir_filetype(buf)
        vim.api.nvim_buf_call(buf, function()
          vim.cmd "noautocmd setlocal filetype=lir buftype=nofile"
        end)
      end

      local ok, err = pcall(function()
        -- 1. lir buffer at submodule root (via lir.get_context(bufnr))
        local lir_buf = track_buf(vim.api.nvim_create_buf(false, true))
        set_lir_filetype(lir_buf)
        vim.api.nvim_win_set_buf(0, lir_buf)

        local lir_dir = sub .. "/"
        package.loaded["lir"] = {
          init = function() end,
          get_context = function(b)
            if not b or b == 0 or b == lir_buf then
              return { dir = lir_dir }
            end
            return nil
          end,
        }

        assert.equal(sub, terminal.resolve_context_dir(lir_buf))
        assert.equal(sub, terminal.resolve_project_root(lir_buf))

        local term1 = terminal.open_terminal_buffer()
        assert.is_number(term1)
        track_buf(term1)
        stop_buf_job(term1)
        assert.is_true(vim.bo[term1].buflisted)
        assert.equal("terminal", vim.bo[term1].buftype)
        assert.equal(sub, terminal.get_terminal_cwd(term1))

        -- 2. lir buffer inside a subdirectory of the submodule still resolves to submodule root
        local lir_sub_buf = track_buf(vim.api.nvim_create_buf(false, true))
        set_lir_filetype(lir_sub_buf)
        vim.api.nvim_win_set_buf(0, lir_sub_buf)
        lir_dir = sub_src .. "/"
        package.loaded["lir"] = {
          init = function() end,
          get_context = function(b)
            if not b or b == 0 or b == lir_sub_buf then
              return { dir = lir_dir }
            end
            return nil
          end,
        }

        local term2 = terminal.open_terminal_buffer()
        assert.is_number(term2)
        track_buf(term2)
        stop_buf_job(term2)
        assert.equal(sub, terminal.get_terminal_cwd(term2))

        -- 3. Regular file inside submodule opens terminal at submodule root
        local fbuf = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_set_name(fbuf, sub_file)
        vim.api.nvim_win_set_buf(0, fbuf)

        local term_file = terminal.open_terminal_buffer()
        assert.is_number(term_file)
        track_buf(term_file)
        stop_buf_job(term_file)
        assert.equal(sub, terminal.get_terminal_cwd(term_file))

        -- 4. NvimTree window hovering over a file inside submodule opens terminal in main window with submodule CWD
        local main_win = vim.api.nvim_get_current_win()
        local main_buf = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_win_set_buf(main_win, main_buf)

        vim.cmd "vsplit"
        local tree_win = vim.api.nvim_get_current_win()
        local tree_buf = track_buf(vim.api.nvim_create_buf(false, true))
        vim.bo[tree_buf].filetype = "NvimTree"
        vim.api.nvim_win_set_buf(tree_win, tree_buf)

        package.loaded["nvim-tree.api"] = {
          tree = {
            get_node_under_cursor = function()
              return { absolute_path = sub_file }
            end,
          },
        }

        local term3 = terminal.open_terminal_buffer()
        assert.is_number(term3)
        track_buf(term3)
        stop_buf_job(term3)
        assert.equal(main_win, vim.api.nvim_get_current_win())
        assert.equal(term3, vim.api.nvim_win_get_buf(main_win))
        assert.equal(tree_buf, vim.api.nvim_win_get_buf(tree_win))
        assert.equal(sub, terminal.get_terminal_cwd(term3))

        pcall(vim.api.nvim_win_close, tree_win, true)
      end)

      for _, jid in ipairs(spawned_jobs) do
        pcall(vim.fn.jobstop, jid)
      end
      package.loaded["lir"] = orig_lir
      package.loaded["nvim-tree.api"] = orig_nt_api
      lvim.builtin.project.patterns = orig_patterns
      lvim.builtin.terminal.shell = orig_shell
      vim.fn.delete(tmp, "rf")
      assert.is_true(ok, tostring(err))
    end)

    it("guards open_buffer_picker when no listed buffers exist", function()
      local orig_notify = vim.notify
      local orig_list_bufs = vim.api.nvim_list_bufs
      local notices = {}

      local ok, err = pcall(function()
        vim.api.nvim_list_bufs = function()
          return {}
        end
        vim.notify = function(msg, level)
          notices[#notices + 1] = { msg = msg, level = level }
        end
        navigation.open_buffer_picker()
        assert.equal(1, #notices)
        assert.is_truthy(notices[1].msg:find "No open buffers")
      end)

      vim.notify = orig_notify
      vim.api.nvim_list_bufs = orig_list_bufs
      assert.is_true(ok, tostring(err))
    end)

    it("tracks listed buffers in sub-second MRU order, ignores aux/unlisted buffers, and survives reload snapshots", function()
      navigation._reset_mru()
      navigation.setup_mru()

      local b1 = track_buf(vim.api.nvim_create_buf(true, true))
      local b2 = track_buf(vim.api.nvim_create_buf(true, true))
      local b3 = track_buf(vim.api.nvim_create_buf(true, true))
      local b4 = track_buf(vim.api.nvim_create_buf(true, true))
      local unlisted = track_buf(vim.api.nvim_create_buf(false, true))
      local aux_buf = track_buf(vim.api.nvim_create_buf(false, true))
      vim.bo[aux_buf].filetype = "NvimTree"

      -- Rapid sub-second switches where getbufinfo().lastused is identical across all buffers
      vim.api.nvim_set_current_buf(b1)
      vim.api.nvim_set_current_buf(b3)
      vim.api.nvim_set_current_buf(b2)
      vim.api.nvim_set_current_buf(b4)
      vim.api.nvim_set_current_buf(b2)

      -- Entering unlisted/aux or floating windows must not corrupt listed MRU order
      local float_win = vim.api.nvim_open_win(b1, true, {
        relative = "editor",
        width = 10,
        height = 2,
        row = 1,
        col = 1,
      })
      pcall(vim.api.nvim_win_close, float_win, true)
      vim.api.nvim_set_current_buf(unlisted)
      vim.api.nvim_set_current_buf(aux_buf)
      vim.api.nvim_set_current_buf(b2)

      local list = { b1, b2, b3, b4 }
      table.sort(list, navigation.sort_buffers_mru)
      assert.same({ b2, b4, b3, b1 }, list)

      -- Deleting a buffer removes its MRU entry cleanly
      vim.api.nvim_buf_delete(b4, { force = true })
      local after_delete = { b1, b2, b3 }
      table.sort(after_delete, navigation.sort_buffers_mru)
      assert.same({ b2, b3, b1 }, after_delete)

      -- Snapshot/restore preserves exact order across hot reload
      local snap = navigation._get_mru_state()
      navigation._reset_mru()
      navigation._restore_mru_state(snap)
      local after_restore = { b1, b2, b3 }
      table.sort(after_restore, navigation.sort_buffers_mru)
      assert.same({ b2, b3, b1 }, after_restore)
    end)

    it("switches immediately between two recent buffers on switch_recent_buffer and opens MRU picker on open_buffer_picker", function()
      assert.is_true(ensure_telescope_rtp(), "telescope.nvim should be available in test runtime")
      local telescope_core = require "lvim.core.telescope"
      telescope_core.config()
      telescope_core.setup()

      local action_state = require "telescope.actions.state"
      local actions = require "telescope.actions"

      -- Keep listed buffers clean and deterministic for this test
      for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted then
          vim.bo[buf].buflisted = false
        end
      end

      local orig_notify = vim.notify
      local notices = {}
      local ok, err = pcall(function()
        vim.notify = function(msg, level)
          notices[#notices + 1] = { msg = msg, level = level }
        end

        navigation._reset_mru()
        navigation.setup_mru()

        -- 0 listed buffers: notifies cleanly and returns false
        assert.is_false(navigation.switch_recent_buffer())
        assert.equal(1, #notices)
        assert.is_truthy(notices[1].msg:find "No open buffers")

        local b1 = track_buf(vim.api.nvim_create_buf(true, true))
        vim.api.nvim_buf_set_name(b1, "/tmp/mru_alpha.lua")
        vim.api.nvim_set_current_buf(b1)

        -- Only 1 listed buffer: quiet no-op
        assert.is_false(navigation.switch_recent_buffer())
        assert.equal(1, #notices)
        assert.equal(b1, vim.api.nvim_get_current_buf())

        local b2 = track_buf(vim.api.nvim_create_buf(true, true))
        local b3 = track_buf(vim.api.nvim_create_buf(true, true))
        vim.api.nvim_buf_set_name(b2, "/tmp/mru_beta.lua")
        vim.api.nvim_buf_set_name(b3, "/tmp/mru_gamma.lua")

        vim.api.nvim_set_current_buf(b1)
        vim.api.nvim_set_current_buf(b2)
        vim.api.nvim_set_current_buf(b3)

        -- 1. Instant <C-Tab> toggle bounces immediately between b3 and b2 with zero delay
        assert.is_true(navigation.switch_recent_buffer())
        assert.equal(b2, vim.api.nvim_get_current_buf())
        assert.is_true(navigation.switch_recent_buffer())
        assert.equal(b3, vim.api.nvim_get_current_buf())
        assert.is_true(navigation.switch_recent_buffer())
        assert.equal(b2, vim.api.nvim_get_current_buf())

        -- Works even when invoked from an auxiliary window (e.g. NvimTree)
        local main_win = vim.api.nvim_get_current_win()
        local tree_buf = track_buf(vim.api.nvim_create_buf(false, true))
        vim.bo[tree_buf].filetype = "NvimTree"
        vim.cmd "vsplit"
        local tree_win = vim.api.nvim_get_current_win()
        vim.api.nvim_win_set_buf(tree_win, tree_buf)
        assert.is_true(navigation.switch_recent_buffer())
        assert.equal(main_win, vim.api.nvim_get_current_win())
        assert.equal(b3, vim.api.nvim_get_current_buf())
        pcall(vim.api.nvim_win_close, tree_win, true)

        -- 2. open_buffer_picker (<leader>bf) opens MRU-ordered Telescope picker hovering entry #2 (b2) and stays open until Enter/Esc
        local function wait_picker_ready()
          vim.api.nvim_feedkeys("", "nx", false)
          local ready = vim.wait(1000, function()
            if vim.bo.filetype ~= "TelescopePrompt" then
              return false
            end
            local cur = action_state.get_current_picker(vim.api.nvim_get_current_buf())
            return cur ~= nil and cur:get_selection() ~= nil
          end, 10)
          assert.is_true(ready, "Telescope buffer picker should open and populate selection")
        end

        navigation.open_buffer_picker()
        wait_picker_ready()
        local picker = action_state.get_current_picker(vim.api.nvim_get_current_buf())
        local order = {}
        for _, item in ipairs(picker.finder.results) do
          order[#order + 1] = item.bufnr
        end
        assert.same({ b3, b2, b1 }, order)
        assert.equal(b2, picker:get_selection().bufnr)

        -- Picker stays open (does not auto-close) and lets user cycle with <C-Tab> and confirm with <CR>
        vim.wait(150, function()
          return vim.bo.filetype ~= "TelescopePrompt"
        end, 10)
        assert.equal("TelescopePrompt", vim.bo.filetype)

        vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<C-Tab>", true, false, true), "tx", false)
        assert.equal(b1, picker:get_selection().bufnr)

        vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<CR>", true, false, true), "tx", false)
        local selected_b1 = vim.wait(500, function()
          return vim.bo.filetype ~= "TelescopePrompt" and vim.api.nvim_get_current_buf() == b1
        end, 10)
        assert.is_true(selected_b1, "<CR> should switch to selected buffer b1")

        -- Now MRU is [b1, b3, b2], so <C-Tab> toggles between b1 and b3
        assert.is_true(navigation.switch_recent_buffer())
        assert.equal(b3, vim.api.nvim_get_current_buf())

        -- Deleting b1 leaves [b3, b2], so <C-Tab> falls back cleanly to b2
        vim.api.nvim_buf_delete(b1, { force = true })
        assert.is_true(navigation.switch_recent_buffer())
        assert.equal(b2, vim.api.nvim_get_current_buf())
      end)

      vim.notify = orig_notify
      if vim.bo.filetype == "TelescopePrompt" then
        pcall(actions.close, vim.api.nvim_get_current_buf())
      end
      vim.api.nvim_feedkeys("", "nx", false)
      assert.is_true(ok, tostring(err))
    end)

    it("cycles through all open buffers on <C-S-Tab> across modes and auxiliary windows", function()
      keymappings.load_defaults()
      for _, mode in ipairs { "n", "i", "t", "x" } do
        local found = nil
        for _, map in ipairs(vim.api.nvim_get_keymap(mode)) do
          if map.lhs == "<C-S-Tab>" then
            found = map
            break
          end
        end
        assert.is_not_nil(found, "Expected <C-S-Tab> mapping in mode " .. mode)
        assert.equal("Next buffer", found.desc)
      end

      -- Keep listed buffers clean and deterministic for this test
      for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted then
          vim.bo[buf].buflisted = false
        end
      end

      local tmp = vim.fn.tempname()
      vim.fn.mkdir(tmp, "p")
      local b1 = track_buf(vim.api.nvim_create_buf(true, false))
      local b2 = track_buf(vim.api.nvim_create_buf(true, false))
      local b3 = track_buf(vim.api.nvim_create_buf(true, false))
      vim.api.nvim_buf_set_name(b1, tmp .. "/one.lua")
      vim.api.nvim_buf_set_name(b2, tmp .. "/two.lua")
      vim.api.nvim_buf_set_name(b3, tmp .. "/three.lua")

      local had_user_cmd = vim.fn.exists ":BufferLineCycleNext" == 2
      local cycle_cmd_calls = 0

      local ok, err = pcall(function()
        -- Remove BufferLineCycleNext temporarily if present so :bnext fallback is exercised
        if had_user_cmd then
          pcall(vim.api.nvim_del_user_command, "BufferLineCycleNext")
        end

        vim.api.nvim_set_current_buf(b1)
        keymappings.get_defaults().normal_mode["<C-S-Tab>"]()
        assert.equal(b2, vim.api.nvim_get_current_buf())
        keymappings.get_defaults().normal_mode["<C-S-Tab>"]()
        assert.equal(b3, vim.api.nvim_get_current_buf())
        keymappings.get_defaults().normal_mode["<C-S-Tab>"]()
        assert.equal(b1, vim.api.nvim_get_current_buf())

        -- Invoking from an auxiliary NvimTree split moves focus to main window and cycles it
        local main_win = vim.api.nvim_get_current_win()
        local tree_buf = track_buf(vim.api.nvim_create_buf(false, true))
        vim.bo[tree_buf].filetype = "NvimTree"
        vim.cmd "vsplit"
        local tree_win = vim.api.nvim_get_current_win()
        vim.api.nvim_win_set_buf(tree_win, tree_buf)
        assert.is_true(navigation.cycle_buffer "next")
        assert.equal(main_win, vim.api.nvim_get_current_win())
        assert.equal(b2, vim.api.nvim_get_current_buf())
        assert.equal(tree_buf, vim.api.nvim_win_get_buf(tree_win))
        pcall(vim.api.nvim_win_close, tree_win, true)

        -- Uses BufferLineCycleNext when available
        vim.api.nvim_create_user_command("BufferLineCycleNext", function()
          cycle_cmd_calls = cycle_cmd_calls + 1
          vim.cmd "bnext"
        end, {})
        assert.is_true(navigation.cycle_buffer "next")
        assert.equal(1, cycle_cmd_calls)
        assert.equal(b3, vim.api.nvim_get_current_buf())

        -- Returns false cleanly instead of raising E85 when no listed buffers remain
        pcall(vim.api.nvim_del_user_command, "BufferLineCycleNext")
        for _, b in ipairs(vim.api.nvim_list_bufs()) do
          if vim.api.nvim_buf_is_valid(b) and vim.bo[b].buflisted then
            vim.bo[b].buflisted = false
          end
        end
        assert.is_false(navigation.cycle_buffer "next")
      end)

      if not had_user_cmd then
        pcall(vim.api.nvim_del_user_command, "BufferLineCycleNext")
      end
      vim.fn.delete(tmp, "rf")
      assert.is_true(ok, tostring(err))
    end)

    it("preserves mouse wheel passthrough and zero scrolloff on the lazygit terminal", function()
      local orig_executable = vim.fn.executable
      local orig_toggleterm = package.loaded["toggleterm.terminal"]
      local saved_up = vim.fn.maparg("<ScrollWheelUp>", "t", false, true)
      local saved_down = vim.fn.maparg("<ScrollWheelDown>", "t", false, true)
      local lg_buf = track_buf(vim.api.nvim_create_buf(false, true))
      local lg_win = nil
      local fake_term = nil

      local ok, err = pcall(function()
        vim.keymap.set("t", "<ScrollWheelUp>", "<C-\\><C-n><ScrollWheelUp>", { noremap = true })
        vim.keymap.set("t", "<ScrollWheelDown>", "<C-\\><C-n><ScrollWheelDown>", { noremap = true })

        vim.fn.executable = function(bin)
          if bin == "lazygit" then
            return 1
          end
          return orig_executable(bin)
        end

        package.loaded["toggleterm.terminal"] = {
          get = function()
            return nil
          end,
          Terminal = {
            new = function(_, spec)
              local obj = {
                bufnr = lg_buf,
                window = nil,
                job_id = nil,
                _open = false,
                on_open = spec.on_open,
                on_exit = spec.on_exit,
                is_open = function(self)
                  return self._open
                end,
                toggle = function(self)
                  if self._open then
                    self._open = false
                    if self.window and vim.api.nvim_win_is_valid(self.window) then
                      vim.api.nvim_win_close(self.window, true)
                    end
                    self.window = nil
                  else
                    lg_win = vim.api.nvim_open_win(lg_buf, true, {
                      relative = "editor",
                      row = 0,
                      col = 0,
                      width = 40,
                      height = 10,
                    })
                    vim.wo[lg_win].scrolloff = 8
                    vim.wo[lg_win].sidescrolloff = 8
                    self.window = lg_win
                    self._open = true
                    if self.on_open then
                      self.on_open(self)
                    end
                  end
                end,
                shutdown = function(self)
                  if self._open then
                    self:toggle()
                  end
                end,
              }
              fake_term = obj
              return obj
            end,
          },
        }

        terminal.lazygit_toggle { use_root = true }
        assert.is_not_nil(fake_term)
        assert.is_true(fake_term:is_open())
        assert.equal(0, vim.wo[lg_win].scrolloff)
        assert.equal(0, vim.wo[lg_win].sidescrolloff)

        local buf_maps = {}
        for _, m in ipairs(vim.api.nvim_buf_get_keymap(lg_buf, "t")) do
          buf_maps[m.lhs] = m
        end
        for _, key in ipairs { "<ScrollWheelUp>", "<ScrollWheelDown>", "<ScrollWheelLeft>", "<ScrollWheelRight>" } do
          assert.is_not_nil(buf_maps[key], "expected buffer-local t-mode passthrough for " .. key)
          assert.equal(key, buf_maps[key].rhs)
          assert.equal(1, buf_maps[key].noremap)
        end

        -- Close and clean up module state
        terminal.lazygit_toggle { use_root = true }
        if fake_term.on_exit then
          fake_term.on_exit(fake_term)
        end
      end)

      if lg_win and vim.api.nvim_win_is_valid(lg_win) then
        pcall(vim.api.nvim_win_close, lg_win, true)
      end
      vim.fn.executable = orig_executable
      package.loaded["toggleterm.terminal"] = orig_toggleterm
      pcall(vim.keymap.del, "t", "<ScrollWheelUp>")
      pcall(vim.keymap.del, "t", "<ScrollWheelDown>")
      if saved_up and not vim.tbl_isempty(saved_up) and saved_up.rhs then
        vim.keymap.set("t", "<ScrollWheelUp>", saved_up.rhs, { noremap = saved_up.noremap == 1 })
      end
      if saved_down and not vim.tbl_isempty(saved_down) and saved_down.rhs then
        vim.keymap.set("t", "<ScrollWheelDown>", saved_down.rhs, { noremap = saved_down.noremap == 1 })
      end
      assert.is_true(ok, tostring(err))
    end)

    it("shows constant-height split winbars only for 2+ main splits and formats files, duplicates, and terminals", function()
      local orig_bc_active = lvim.builtin.breadcrumbs.active
      local orig_colors = vim.g.colors_name
      lvim.builtin.breadcrumbs.active = false
      pcall(vim.cmd.colorscheme, "xy-zed")

      local ok, err = pcall(function()
        local b1 = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_set_name(b1, "/tmp/proj/src/Factory.sol")
        local b2 = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_set_name(b2, "/tmp/proj/test/Factory.sol")
        local tbuf = make_fake_term_buf("term:///tmp/proj/v2//123:/bin/zsh", true)

        local win1 = vim.api.nvim_get_current_win()
        vim.api.nvim_win_set_buf(win1, b1)
        split_winbar.refresh()
        assert.equal("", vim.wo[win1].winbar)

        -- Adding an auxiliary dock (NvimTree) with only 1 main window must NOT enable winbar
        vim.cmd "split"
        local aux_win = vim.api.nvim_get_current_win()
        local aux_buf = track_buf(vim.api.nvim_create_buf(false, true))
        vim.bo[aux_buf].filetype = "NvimTree"
        vim.api.nvim_win_set_buf(aux_win, aux_buf)
        split_winbar.refresh()
        assert.equal("", vim.wo[win1].winbar)
        assert.equal("", vim.wo[aux_win].winbar)
        vim.api.nvim_win_close(aux_win, true)

        -- Opening a second main split enables winbar on BOTH splits (including terminal buffers!)
        vim.api.nvim_set_current_win(win1)
        vim.cmd "vsplit"
        local win2 = vim.api.nvim_get_current_win()
        vim.api.nvim_win_set_buf(win2, tbuf)
        split_winbar.refresh()
        assert.equal(split_winbar.WINBAR_EXPR, vim.wo[win1].winbar)
        assert.equal(split_winbar.WINBAR_EXPR, vim.wo[win2].winbar)

        -- Active terminal split renders its clean terminal label with active highlight
        vim.g.statusline_winid = win2
        local active_term_bar = split_winbar.render()
        assert.is_truthy(active_term_bar:find "v2 %(zsh%)")
        assert.is_truthy(active_term_bar:find "WinBarActive")

        -- Inactive file split renders its filename with inactive highlight
        vim.g.statusline_winid = win1
        local inactive_file_bar = split_winbar.render()
        assert.is_truthy(inactive_file_bar:find "Factory%.sol")
        assert.is_truthy(inactive_file_bar:find "WinBarInactive")

        -- Switching win2 from terminal to a file with the same basename disambiguates with parent dir
        -- and keeps winbar set (no height toggle)
        vim.api.nvim_win_set_buf(win2, b2)
        split_winbar.refresh()
        assert.equal(split_winbar.WINBAR_EXPR, vim.wo[win2].winbar)
        vim.g.statusline_winid = win1
        assert.is_truthy(split_winbar.render():find "src/Factory%.sol")
        vim.g.statusline_winid = win2
        assert.is_truthy(split_winbar.render():find "test/Factory%.sol")

        -- Closing back down to 1 main split clears winbar
        vim.api.nvim_win_close(win2, true)
        split_winbar.refresh()
        assert.equal("", vim.wo[win1].winbar)
      end)

      vim.g.statusline_winid = nil
      lvim.builtin.breadcrumbs.active = orig_bc_active
      if orig_colors and orig_colors ~= "" then
        pcall(vim.cmd.colorscheme, orig_colors)
      end
      assert.is_true(ok, tostring(err))
    end)
  end)

  describe("lvim.core.bufferline", function()
    it("guards invalid bufnr and force-closes terminal buffers without prompting in buf_kill", function()
      assert.has_no.errors(function()
        bufferline.buf_kill("bd", 999999, true)
      end)

      local main_buf = track_buf(vim.api.nvim_create_buf(true, false))
      vim.api.nvim_win_set_buf(0, main_buf)
      assert.equal("", vim.bo[main_buf].buftype)

      local term_buf = track_buf(vim.api.nvim_create_buf(true, false))
      local chan = vim.api.nvim_open_term(term_buf, {})
      assert.is_true(chan > 0)
      assert.equal("terminal", vim.bo[term_buf].buftype)
      -- Keep main_buf as current buffer (buf = 0) while targeting non-current term_buf
      assert.equal(main_buf, vim.api.nvim_get_current_buf())

      local orig_confirm = vim.fn.confirm
      local prompts = {}
      local ok, err = pcall(function()
        vim.fn.confirm = function(msg)
          prompts[#prompts + 1] = msg
          return 3
        end
        bufferline.buf_kill("bd", term_buf, false)
        assert.equal(0, #prompts)
        assert.is_true(not vim.api.nvim_buf_is_valid(term_buf) or not vim.bo[term_buf].buflisted)
        assert.equal(main_buf, vim.api.nvim_get_current_buf())
      end)
      vim.fn.confirm = orig_confirm
      assert.is_true(ok, tostring(err))
    end)

    it("uses O(1) single-tab fast path in custom_filter and separates logs across multiple tabs", function()
      bufferline.config()
      local custom_filter = lvim.builtin.bufferline.options.custom_filter
      assert.is_function(custom_filter)

      local code_buf = track_buf(vim.api.nvim_create_buf(true, false))
      vim.bo[code_buf].filetype = "lua"
      local log_buf = track_buf(vim.api.nvim_create_buf(true, false))
      vim.bo[log_buf].filetype = "log"
      local all_bufs = { code_buf, log_buf }

      -- Single tab: fast path returns true for all buffers without hiding logs
      assert.equal(1, vim.fn.tabpagenr "$")
      assert.is_true(custom_filter(code_buf, all_bufs))
      assert.is_true(custom_filter(log_buf, all_bufs))

      -- Multi-tab with log buffer present: last tab shows only logs, primary tab hides logs
      vim.cmd "tabnew"
      assert.equal(2, vim.fn.tabpagenr "$")
      assert.equal(2, vim.fn.tabpagenr())
      assert.is_false(custom_filter(code_buf, all_bufs))
      assert.is_true(custom_filter(log_buf, all_bufs))

      vim.cmd "tabfirst"
      assert.equal(1, vim.fn.tabpagenr())
      assert.is_true(custom_filter(code_buf, all_bufs))
      assert.is_false(custom_filter(log_buf, all_bufs))
    end)
  end)

  describe("lvim.core.commands", function()
    it("QuickFixToggle ignores location list windows (loclist == 1)", function()
      local function count_qf_and_loc_wins()
        local qf_count, loc_count = 0, 0
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          local info = vim.fn.getwininfo(win)[1]
          if info and info.quickfix == 1 then
            if info.loclist == 1 then
              loc_count = loc_count + 1
            else
              qf_count = qf_count + 1
            end
          end
        end
        return qf_count, loc_count
      end

      vim.fn.setloclist(0, { { text = "loclist entry" } })
      vim.cmd "lopen"
      local qf_before, loc_before = count_qf_and_loc_wins()
      assert.equal(0, qf_before)
      assert.equal(1, loc_before)

      -- With location list open, toggle_quickfix must open quickfix instead of closing/noop
      commands.toggle_quickfix()
      local qf_open, loc_still_open = count_qf_and_loc_wins()
      assert.equal(1, qf_open)
      assert.equal(1, loc_still_open)

      -- Toggling again closes quickfix while leaving location list open
      commands.toggle_quickfix()
      local qf_closed, loc_after = count_qf_and_loc_wins()
      assert.equal(0, qf_closed)
      assert.equal(1, loc_after)
    end)
  end)

  describe("lvim.keymappings", function()
    it("clears mappings safely with short mode names and operator_pending_mode", function()
      keymappings.load_defaults()
      assert.are_not.equal("", vim.fn.maparg("]w", "n"))

      assert.has_no.errors(function()
        keymappings.clear {
          n = { ["]w"] = true },
          operator_pending_mode = { ["af"] = true },
          o = { ["if"] = true },
        }
      end)
      assert.equal("", vim.fn.maparg("]w", "n"))

      -- Restore defaults after clearing
      keymappings.load_defaults()
      assert.are_not.equal("", vim.fn.maparg("]w", "n"))
    end)

    it("has no duplicate <M-S-h>/<M-S-l>, <C-f>, or broken term <C-\\>/<C-n> bindings", function()
      local defaults = keymappings.get_defaults()

      for mode_name, mappings in pairs(defaults) do
        assert.is_nil(mappings["<M-S-h>"], "unexpected <M-S-h> in " .. mode_name)
        assert.is_nil(mappings["<M-S-l>"], "unexpected <M-S-l> in " .. mode_name)
        assert.is_nil(mappings["<C-f>"], "unexpected <C-f> in " .. mode_name)
      end

      -- Cross-mode shortcuts live on visual_block_mode ("x"), not visual_mode ("v")
      for _, mode_name in ipairs { "insert_mode", "normal_mode", "term_mode", "visual_block_mode" } do
        assert.is_function(defaults[mode_name]["<M-H>"])
        assert.is_function(defaults[mode_name]["<M-L>"])
        assert.is_function(defaults[mode_name]["<C-p>"])
        assert.is_function(defaults[mode_name]["<C-t>"])
      end
      assert.is_nil(defaults.visual_mode["<M-H>"])
      assert.is_nil(defaults.visual_mode["<C-p>"])
      assert.is_nil(defaults.visual_mode["<C-t>"])

      -- lir does not shadow global <C-t>
      require("lvim.core.lir").config()
      assert.is_nil(lvim.builtin.lir.mappings["<C-t>"])

      -- Terminal escape mappings do not shadow bare <C-\> or <C-n>
      assert.is_nil(defaults.term_mode["<C-\\>"])
      assert.is_nil(defaults.term_mode["<C-n>"])
      assert.equal("<C-\\><C-N>", defaults.term_mode["<S-Esc>"])
      assert.equal("<C-\\><C-N>", defaults.term_mode["<C-Esc>"])
      assert.equal("<C-\\><C-N>", defaults.term_mode["<M-Esc>"])
    end)

    it("maps <leader>w to Window menu with <leader>ww for Save and <leader>wn for cycling windows", function()
      require("lvim.core.which-key").config()
      local mappings = lvim.builtin.which_key.mappings

      assert.is_nil(mappings.W)
      assert.is_table(mappings.w)
      assert.equal("Window", mappings.w.name)
      assert.same({ "<cmd>w!<cr>", "Save" }, mappings.w.w)
      assert.same({ "<C-w>w", "Cycle to next window" }, mappings.w.n)
      assert.same({ "<C-w>h", "Move to left window" }, mappings.w.h)
      assert.same({ "<C-w>j", "Move to lower window" }, mappings.w.j)
      assert.same({ "<C-w>k", "Move to upper window" }, mappings.w.k)
      assert.same({ "<C-w>l", "Move to right window" }, mappings.w.l)
      assert.same({ "<C-w>p", "Previous window" }, mappings.w.p)
      assert.same({ "<cmd>split<cr>", "Split horizontal" }, mappings.w.s)
      assert.same({ "<cmd>vsplit<cr>", "Split vertical" }, mappings.w.v)
      assert.same({ "<cmd>close<cr>", "Close window" }, mappings.w.c)
      assert.same({ "<cmd>only<cr>", "Close other windows" }, mappings.w.o)
      assert.same({ "<C-w>=", "Balance windows" }, mappings.w["="])
    end)

    it("maps <leader>bc to close the current buffer via BufferKill", function()
      require("lvim.core.which-key").config()
      local mappings = lvim.builtin.which_key.mappings

      assert.same({ "<cmd>BufferKill<CR>", "Close Buffer" }, mappings.c)
      assert.is_table(mappings.b)
      assert.same({ "<cmd>BufferKill<cr>", "Close Buffer" }, mappings.b.c)
    end)
  end)

  describe("lvim.lsp.providers", function()
    before_each(function()
      ensure_lspconfig_rtp()
    end)

    it("configures marksman with single_file_support and .marksman.toml root detection", function()
      local marksman = require "lvim.lsp.providers.marksman"
      assert.is_true(marksman.single_file_support)
      assert.is_function(marksman.root_dir)

      local tmp_dir = vim.fn.tempname()
      vim.fn.mkdir(tmp_dir .. "/nested", "p")
      local md_file = tmp_dir .. "/nested/README.md"

      -- Without .marksman.toml, root_dir returns nil so single-file mode is used
      assert.is_nil(marksman.root_dir(md_file))

      -- With .marksman.toml present, root_dir resolves the project root
      local toml_path = tmp_dir .. "/.marksman.toml"
      vim.fn.writefile({}, toml_path)
      assert.equal(tmp_dir, marksman.root_dir(md_file))

      vim.fn.delete(tmp_dir, "rf")
    end)

    it("configures forge_lsp and trace_lsp cleanly without redundant on_attach override", function()
      local configs = require "lspconfig.configs"
      local forge_lsp = require "lvim.lsp.providers.forge_lsp"
      local trace_lsp = require "lvim.lsp.providers.trace_lsp"

      assert.is_nil(forge_lsp.on_attach)
      assert.same({ "solidity" }, forge_lsp.filetypes)
      assert.is_table(forge_lsp.cmd)
      assert.is_function(forge_lsp.root_dir)
      assert.is_function(forge_lsp.on_new_config)
      assert.is_table(configs.forge_lsp)

      assert.is_nil(trace_lsp.on_attach)
      assert.same({ "evm_trace", "trace" }, trace_lsp.filetypes)
      assert.is_table(trace_lsp.cmd)
      assert.is_function(trace_lsp.root_dir)
      assert.is_table(configs.trace_lsp)
    end)

    it("switches forge_lsp to on-demand indexing only for large Solidity workspaces", function()
      local forge_lsp = require "lvim.lsp.providers.forge_lsp"
      local small_dir = vim.fn.tempname()
      local large_dir = vim.fn.tempname()

      local ok, err = pcall(function()
        -- Small workspace: 5 project files + >100 excluded files in lib/ and nested .git repo
        vim.fn.mkdir(small_dir .. "/src", "p")
        vim.fn.mkdir(small_dir .. "/lib/dep", "p")
        vim.fn.mkdir(small_dir .. "/nested_repo/.git", "p")
        vim.fn.mkdir(small_dir .. "/nested_repo/src", "p")
        for i = 1, 5 do
          vim.fn.writefile({}, string.format("%s/src/C%d.sol", small_dir, i))
        end
        for i = 1, 120 do
          vim.fn.writefile({}, string.format("%s/lib/dep/D%d.sol", small_dir, i))
          vim.fn.writefile({}, string.format("%s/nested_repo/src/N%d.sol", small_dir, i))
        end

        local small_cfg = {}
        forge_lsp.on_new_config(small_cfg, small_dir)
        assert.is_nil(small_cfg.init_options)

        -- Large workspace: >100 non-excluded .sol files (e.g. PoC monorepos like DeFiHackLabs)
        vim.fn.mkdir(large_dir .. "/src/test/2026-01", "p")
        for i = 1, 105 do
          vim.fn.writefile({}, string.format("%s/src/test/2026-01/Poc%d_exp.sol", large_dir, i))
        end

        local large_cfg = {}
        forge_lsp.on_new_config(large_cfg, large_dir)
        assert.same({ exclude = { "**" } }, large_cfg.init_options.indexing)
        assert.same({}, large_cfg.init_options.flychecks)
        assert.is_truthy(vim.json.encode(large_cfg.init_options):find('"flychecks":%[%s*%]'))

        -- Preserves explicit user overrides without mutating the original table
        local shared_opts = {
          indexing = { exclude = { "src/test/**" } },
          sourceChangeDebounce = 300,
        }
        local custom_cfg = { init_options = shared_opts }
        forge_lsp.on_new_config(custom_cfg, large_dir)
        assert.same({ exclude = { "src/test/**" } }, custom_cfg.init_options.indexing)
        assert.same({}, custom_cfg.init_options.flychecks)
        assert.equal(300, custom_cfg.init_options.sourceChangeDebounce)
        assert.is_nil(shared_opts.flychecks)
      end)

      vim.fn.delete(small_dir, "rf")
      vim.fn.delete(large_dir, "rf")
      if not ok then
        error(err)
      end
    end)

    it("switches forge_lsp to on-demand indexing on wide/deep directory trees via DFS", function()
      local forge_lsp = require "lvim.lsp.providers.forge_lsp"
      local wide_dir = vim.fn.tempname()

      local ok, err = pcall(function()
        -- Create many sibling dirs plus >100 nested .sol files under one branch
        for i = 1, 50 do
          vim.fn.mkdir(string.format("%s/empty_%02d", wide_dir, i), "p")
        end
        for i = 1, 105 do
          local addr_dir = string.format("%s/test/Addresses/mainnet/contracts/2025/0x%04d", wide_dir, i)
          vim.fn.mkdir(addr_dir, "p")
          vim.fn.writefile({}, addr_dir .. "/Contract.sol")
        end

        local cfg = {}
        forge_lsp.on_new_config(cfg, wide_dir)
        assert.same({ exclude = { "**" } }, cfg.init_options.indexing)
        assert.same({}, cfg.init_options.flychecks)
      end)

      vim.fn.delete(wide_dir, "rf")
      if not ok then
        error(err)
      end
    end)

    it("resolves nearest nested foundry.toml/remappings.txt and isolates forge_lsp clients per exact root", function()
      local forge_lsp = require "lvim.lsp.providers.forge_lsp"
      local tmp = vim.fn.tempname()
      local hex_a = tmp .. "/test/2026/06/0x55856d9fda4c5be5193561c7d775e823c3d6e499da44aab9da963daf61c50b0c"
      local hex_b = tmp .. "/test/Addresses/bsc/2025/0x9F3c1A6B279A18f59B0f862eD264Ab0D4e636287"
      vim.fn.mkdir(tmp .. "/.git", "p")
      vim.fn.mkdir(hex_a .. "/test", "p")
      vim.fn.mkdir(hex_b .. "/src", "p")
      vim.fn.writefile({ '[profile.default]', 'libs = ["lib"]' }, tmp .. "/foundry.toml")
      vim.fn.writefile({ '[profile.default]', 'libs = ["../../../../lib"]' }, hex_a .. "/foundry.toml")
      vim.fn.writefile({ "forge-std/=../../../../../../../lib/forge-std/src/" }, hex_b .. "/remappings.txt")
      local file_a = hex_a .. "/test/Proof.t.sol"
      local file_a2 = hex_a .. "/test/Helper.sol"
      local file_b = hex_b .. "/src/Contract.sol"
      vim.fn.writefile({ "// a" }, file_a)
      vim.fn.writefile({ "// a2" }, file_a2)
      vim.fn.writefile({ "// b" }, file_b)

      local orig_get_client_by_id = vim.lsp.get_client_by_id
      local orig_get_clients = vim.lsp.get_clients
      local orig_detach = vim.lsp.buf_detach_client
      local orig_attach = vim.lsp.buf_attach_client

      local ok, err = pcall(function()
        -- Own provider keys stay clean for lspconfig tbl_deep_extend
        assert.is_nil(rawget(forge_lsp, "patch_manager_exact_root"))
        assert.is_nil(rawget(forge_lsp, "reconcile_buffer_root"))

        -- Nearest config marker wins over umbrella foundry.toml
        assert.equal(hex_a, forge_lsp.root_dir(file_a))
        assert.equal(hex_b, forge_lsp.root_dir(file_b))

        local next_id = 100
        local clients_by_id = {}
        local buf_clients = {}
        local started_roots = {}
        local attached_pairs = {}
        local detached_pairs = {}

        vim.lsp.get_client_by_id = function(id)
          return clients_by_id[id]
        end
        vim.lsp.get_clients = function(filter)
          local out = {}
          for _, c in pairs(clients_by_id) do
            local name_ok = not filter or not filter.name or c.name == filter.name
            local buf_ok = not filter or not filter.bufnr or (buf_clients[filter.bufnr] and buf_clients[filter.bufnr][c.id])
            if name_ok and buf_ok then
              out[#out + 1] = c
            end
          end
          return out
        end
        vim.lsp.buf_attach_client = function(bufnr, id)
          buf_clients[bufnr] = buf_clients[bufnr] or {}
          buf_clients[bufnr][id] = true
          attached_pairs[#attached_pairs + 1] = { bufnr = bufnr, id = id }
        end
        vim.lsp.buf_detach_client = function(bufnr, id)
          if buf_clients[bufnr] then
            buf_clients[bufnr][id] = nil
          end
          detached_pairs[#detached_pairs + 1] = { bufnr = bufnr, id = id }
        end

        local fake_manager = {
          _clients = {},
          make_config = function(root_dir)
            return { name = "forge_lsp", root_dir = root_dir }
          end,
          _attach_and_cache = function(self, bufnr, root, client_id)
            vim.lsp.buf_attach_client(bufnr, client_id)
            self._clients[root] = self._clients[root] or {}
            if not vim.tbl_contains(self._clients[root], client_id) then
              self._clients[root][#self._clients[root] + 1] = client_id
            end
          end,
          _start_new_client = function(self, bufnr, new_config, root_dir)
            next_id = next_id + 1
            local id = next_id
            clients_by_id[id] = {
              id = id,
              name = new_config.name,
              config = { root_dir = root_dir },
              workspace_folders = { { name = root_dir, uri = vim.uri_from_fname(root_dir) } },
            }
            started_roots[#started_roots + 1] = root_dir
            self:_attach_and_cache(bufnr, root_dir, id)
          end,
          add = function()
            error "orig add should not be called for non-single-file roots"
          end,
          try_add_wrapper = function(self, bufnr, project_root)
            self:add(project_root, false, bufnr)
          end,
        }

        forge_lsp.patch_manager_exact_root(fake_manager)
        -- Idempotent patch
        forge_lsp.patch_manager_exact_root(fake_manager)

        local b_root = track_buf(vim.api.nvim_create_buf(true, false))
        local b_a1 = track_buf(vim.api.nvim_create_buf(true, false))
        local b_a2 = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_set_name(b_a1, file_a)
        vim.api.nvim_buf_set_name(b_a2, file_a2)
        vim.bo[b_a1].filetype = "solidity"

        -- 1. Umbrella repo client exists first -> nested 0x55 root spawns its OWN dedicated client
        fake_manager:add(tmp, false, b_root)
        fake_manager:add(hex_a, false, b_a1)
        assert.same({ tmp, hex_a }, started_roots)

        -- 2. Second file in the same 0x55 dir reuses the existing 0x55 client (no duplicate spawn)
        fake_manager:add(hex_a, false, b_a2)
        assert.same({ tmp, hex_a }, started_roots)
        assert.is_true(buf_clients[b_a2][102])

        -- 3. reconcile_buffer_root detaches a buffer stuck on the parent repo client and moves it to hex_a
        buf_clients[b_a1] = { [101] = true }
        detached_pairs = {}
        local moved = forge_lsp.reconcile_buffer_root(b_a1, fake_manager)
        assert.is_true(moved)
        assert.same({ { bufnr = b_a1, id = 101 } }, detached_pairs)
        assert.is_nil(buf_clients[b_a1][101])
        assert.is_true(buf_clients[b_a1][102])

        -- Already aligned buffer is a no-op
        assert.is_false(forge_lsp.reconcile_buffer_root(b_a1, fake_manager))
      end)

      vim.lsp.get_client_by_id = orig_get_client_by_id
      vim.lsp.get_clients = orig_get_clients
      vim.lsp.buf_detach_client = orig_detach
      vim.lsp.buf_attach_client = orig_attach
      vim.fn.delete(tmp, "rf")
      assert.is_true(ok, tostring(err))
    end)

    it("scopes pyright root_dir cleanly on large git monorepos without Python root markers", function()
      local pyright = require "lvim.lsp.providers.pyright"
      assert.is_true(pyright.single_file_support)
      assert.is_function(pyright.root_dir)

      local small_repo = vim.fn.tempname()
      local large_repo = vim.fn.tempname()

      local ok, err = pcall(function()
        -- Normal git repo without pyproject.toml -> resolves to git root
        vim.fn.mkdir(small_repo .. "/.git", "p")
        vim.fn.writefile({ "small" }, small_repo .. "/.git/index")
        vim.fn.mkdir(small_repo .. "/pkg", "p")
        local small_py = small_repo .. "/pkg/app.py"
        vim.fn.writefile({}, small_py)
        assert.equal(small_repo, pyright.root_dir(small_py))

        -- Large git monorepo (.git/index >= 2 MiB) without Python markers
        vim.fn.mkdir(large_repo .. "/.git", "p")
        local f = assert(io.open(large_repo .. "/.git/index", "wb"))
        f:seek("set", 2 * 1024 * 1024)
        f:write "\0"
        f:close()

        vim.fn.mkdir(large_repo .. "/script", "p")
        vim.fn.mkdir(large_repo .. "/docs/crawler/lib", "p")
        vim.fn.mkdir(large_repo .. "/subproj/pkg", "p")
        vim.fn.writefile({}, large_repo .. "/docs/crawler/lib/__init__.py")
        vim.fn.writefile({}, large_repo .. "/subproj/pyproject.toml")

        local root_py = large_repo .. "/top.py"
        local script_py = large_repo .. "/script/run.py"
        local pkg_py = large_repo .. "/docs/crawler/lib/rpc.py"
        local subproj_py = large_repo .. "/subproj/pkg/mod.py"
        vim.fn.writefile({}, root_py)
        vim.fn.writefile({}, script_py)
        vim.fn.writefile({}, pkg_py)
        vim.fn.writefile({}, subproj_py)

        -- Explicit Python project marker always wins
        assert.equal(large_repo .. "/subproj", pyright.root_dir(subproj_py))
        -- Script dir stays scoped to script/
        assert.equal(large_repo .. "/script", pyright.root_dir(script_py))
        -- Nested __init__.py package resolves to parent crawler root (not monorepo root)
        assert.equal(large_repo .. "/docs/crawler", pyright.root_dir(pkg_py))
        -- Top-level file in massive repo falls back to single-file mode (nil)
        assert.is_nil(pyright.root_dir(root_py))
      end)

      vim.fn.delete(small_repo, "rf")
      vim.fn.delete(large_repo, "rf")
      if not ok then
        error(err)
      end
    end)

    it("excludes .git in telescope find_files and uses rg find_files on large git repos", function()
      local telescope_core = require "lvim.core.telescope"
      telescope_core.config()
      local find_cmd = lvim.builtin.telescope.pickers.find_files.find_command
      if vim.fn.executable "rg" == 1 then
        assert.is_function(find_cmd)
        local cmd1 = find_cmd()
        local cmd2 = find_cmd()
        assert.not_equal(cmd1, cmd2)
        assert.equal("rg", cmd1[1])
        assert.is_true(vim.tbl_contains(cmd1, "--glob=!.git/"))
      end

      local custom_finders = require "lvim.core.telescope.custom-finders"
      local small_repo = vim.fn.tempname()
      local large_repo = vim.fn.tempname()
      local called = {}
      local orig_builtin = package.loaded["telescope.builtin"]

      package.loaded["telescope.builtin"] = {
        git_files = function(opts)
          called[#called + 1] = { fn = "git_files", cwd = opts.cwd }
        end,
        find_files = function(opts)
          called[#called + 1] = { fn = "find_files", cwd = opts.cwd }
        end,
      }

      local ok, err = pcall(function()
        vim.fn.mkdir(small_repo .. "/.git", "p")
        vim.fn.writefile({ "small" }, small_repo .. "/.git/index")

        vim.fn.mkdir(large_repo .. "/.git", "p")
        local f = assert(io.open(large_repo .. "/.git/index", "wb"))
        f:seek("set", 2 * 1024 * 1024)
        f:write "\0"
        f:close()

        custom_finders.find_project_files { cwd = small_repo }
        custom_finders.find_project_files { cwd = large_repo }

        assert.equal("git_files", called[1].fn)
        if vim.fn.executable "rg" == 1 then
          assert.equal("find_files", called[2].fn)
        else
          assert.equal("git_files", called[2].fn)
        end
      end)

      package.loaded["telescope.builtin"] = orig_builtin
      vim.fn.delete(small_repo, "rf")
      vim.fn.delete(large_repo, "rf")
      if not ok then
        error(err)
      end
    end)
  end)

  describe("lvim.core.autocmds save_on_focus_change", function()
    local orig_save_cfg
    local tmp_dirs

    local function make_tmp_dir()
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir, "p")
      tmp_dirs[#tmp_dirs + 1] = dir
      return dir
    end

    before_each(function()
      orig_save_cfg = vim.deepcopy(lvim.save_on_focus_change)
      tmp_dirs = {}
      lvim.save_on_focus_change = vim.deepcopy(require("lvim.config.defaults").save_on_focus_change)
      autocmds.configure_save_on_focus_change()
    end)

    after_each(function()
      lvim.save_on_focus_change = orig_save_cfg
      autocmds.configure_save_on_focus_change()
      for _, dir in ipairs(tmp_dirs) do
        vim.fn.delete(dir, "rf")
      end
    end)

    it("is enabled by default and saves modified files on BufLeave, WinLeave, TabLeave, and FocusLost", function()
      assert.is_true(lvim.save_on_focus_change.enabled)
      assert.is_true(autocmds.is_save_on_focus_change_enabled())

      local dir = make_tmp_dir()
      local file_a = dir .. "/a.lua"
      local file_b = dir .. "/b.lua"
      local file_c = dir .. "/c.lua"
      vim.fn.writefile({ "a0" }, file_a)
      vim.fn.writefile({ "b0" }, file_b)
      vim.fn.writefile({ "c0" }, file_c)

      -- BufLeave (switching buffers in the same window)
      vim.cmd("edit " .. vim.fn.fnameescape(file_a))
      local buf_a = track_buf(vim.api.nvim_get_current_buf())
      vim.api.nvim_buf_set_lines(buf_a, 0, -1, false, { "a1" })
      assert.is_true(vim.bo[buf_a].modified)

      vim.cmd("edit " .. vim.fn.fnameescape(file_b))
      local buf_b = track_buf(vim.api.nvim_get_current_buf())
      assert.is_false(vim.bo[buf_a].modified)
      assert.same({ "a1" }, vim.fn.readfile(file_a))

      -- WinLeave (switching splits)
      vim.api.nvim_buf_set_lines(buf_b, 0, -1, false, { "b1" })
      vim.cmd("vsplit " .. vim.fn.fnameescape(file_c))
      local buf_c = track_buf(vim.api.nvim_get_current_buf())
      assert.is_false(vim.bo[buf_b].modified)
      assert.same({ "b1" }, vim.fn.readfile(file_b))

      -- TabLeave (opening / switching tabs)
      vim.api.nvim_buf_set_lines(buf_c, 0, -1, false, { "c1" })
      vim.cmd "tabnew"
      track_buf(vim.api.nvim_get_current_buf())
      assert.is_false(vim.bo[buf_c].modified)
      assert.same({ "c1" }, vim.fn.readfile(file_c))

      -- FocusLost saves all modified buffers even when focus is on another buffer
      vim.api.nvim_buf_set_lines(buf_a, 0, -1, false, { "a2" })
      vim.api.nvim_buf_set_lines(buf_b, 0, -1, false, { "b2" })
      assert.is_true(vim.bo[buf_a].modified)
      assert.is_true(vim.bo[buf_b].modified)

      vim.api.nvim_exec_autocmds("FocusLost", {})
      assert.is_false(vim.bo[buf_a].modified)
      assert.is_false(vim.bo[buf_b].modified)
      assert.same({ "a2" }, vim.fn.readfile(file_a))
      assert.same({ "b2" }, vim.fn.readfile(file_b))
    end)

    it("saves while in Insert mode on FocusLost without leaving Insert mode", function()
      local dir = make_tmp_dir()
      local file = dir .. "/insert.lua"
      vim.fn.writefile({ "orig" }, file)

      vim.cmd("edit " .. vim.fn.fnameescape(file))
      local buf = track_buf(vim.api.nvim_get_current_buf())

      local mode_before, mode_after
      vim.keymap.set("i", "<F9>", function()
        mode_before = vim.api.nvim_get_mode().mode
        vim.api.nvim_exec_autocmds("FocusLost", {})
        mode_after = vim.api.nvim_get_mode().mode
      end, { buffer = buf })

      local keys = vim.api.nvim_replace_termcodes("ihello<F9> world<Esc>", true, false, true)
      vim.api.nvim_feedkeys(keys, "tx", false)

      assert.equal("i", mode_before)
      assert.equal("i", mode_after)
      assert.same({ "helloorig" }, vim.fn.readfile(file))
      assert.same({ "hello worldorig" }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
    end)

    it("skips unnamed, special, readonly, excluded filetype, URI, missing-parent, and opted-out buffers", function()
      local dir = make_tmp_dir()

      -- Unnamed modified buffer
      local unnamed = track_buf(vim.api.nvim_create_buf(true, false))
      vim.api.nvim_win_set_buf(0, unnamed)
      vim.api.nvim_buf_set_lines(unnamed, 0, -1, false, { "draft" })
      vim.api.nvim_exec_autocmds("FocusLost", {})
      assert.is_true(vim.bo[unnamed].modified)

      -- Special buftype=nofile
      local scratch = track_buf(vim.api.nvim_create_buf(true, true))
      vim.api.nvim_buf_set_name(scratch, dir .. "/scratch.txt")
      vim.api.nvim_buf_set_lines(scratch, 0, -1, false, { "scratch" })
      vim.bo[scratch].modified = true
      vim.api.nvim_exec_autocmds("FocusLost", {})
      assert.equal(0, vim.fn.filereadable(dir .. "/scratch.txt"))

      -- Readonly buffer
      local ro_file = dir .. "/readonly.txt"
      vim.fn.writefile({ "ro0" }, ro_file)
      vim.cmd("edit " .. vim.fn.fnameescape(ro_file))
      local ro_buf = track_buf(vim.api.nvim_get_current_buf())
      vim.api.nvim_buf_set_lines(ro_buf, 0, -1, false, { "ro1" })
      vim.bo[ro_buf].readonly = true
      vim.api.nvim_exec_autocmds("FocusLost", {})
      assert.is_true(vim.bo[ro_buf].modified)
      assert.same({ "ro0" }, vim.fn.readfile(ro_file))

      -- Excluded filetype (gitcommit)
      local commit_file = dir .. "/COMMIT_EDITMSG"
      vim.fn.writefile({ "initial" }, commit_file)
      vim.cmd("edit " .. vim.fn.fnameescape(commit_file))
      local commit_buf = track_buf(vim.api.nvim_get_current_buf())
      vim.bo[commit_buf].filetype = "gitcommit"
      vim.api.nvim_buf_set_lines(commit_buf, 0, -1, false, { "wip commit" })
      vim.api.nvim_exec_autocmds("FocusLost", {})
      assert.is_true(vim.bo[commit_buf].modified)
      assert.same({ "initial" }, vim.fn.readfile(commit_file))

      -- Missing parent directory
      local missing_file = dir .. "/does_not_exist/new.lua"
      vim.cmd("edit " .. vim.fn.fnameescape(missing_file))
      local missing_buf = track_buf(vim.api.nvim_get_current_buf())
      vim.api.nvim_buf_set_lines(missing_buf, 0, -1, false, { "content" })
      vim.api.nvim_exec_autocmds("FocusLost", {})
      assert.is_true(vim.bo[missing_buf].modified)
      assert.equal(0, vim.fn.filereadable(missing_file))

      -- URI scheme buffer (e.g. fugitive://) even if buftype is empty
      local uri_buf = track_buf(vim.api.nvim_create_buf(true, false))
      vim.api.nvim_buf_set_name(uri_buf, "fugitive://" .. dir .. "/.git//0/file.lua")
      vim.api.nvim_buf_set_lines(uri_buf, 0, -1, false, { "virtual" })
      vim.bo[uri_buf].modified = true
      vim.api.nvim_exec_autocmds("FocusLost", {})
      assert.is_true(vim.bo[uri_buf].modified)

      -- Buffer-local opt-out flag
      local optout_file = dir .. "/optout.lua"
      vim.fn.writefile({ "orig" }, optout_file)
      vim.cmd("edit " .. vim.fn.fnameescape(optout_file))
      local optout_buf = track_buf(vim.api.nvim_get_current_buf())
      vim.b[optout_buf].lvim_disable_save_on_focus_change = true
      vim.api.nvim_buf_set_lines(optout_buf, 0, -1, false, { "edited" })
      vim.api.nvim_exec_autocmds("FocusLost", {})
      assert.is_true(vim.bo[optout_buf].modified)
      assert.same({ "orig" }, vim.fn.readfile(optout_file))
    end)

    it("respects custom pattern on both BufLeave and FocusLost", function()
      lvim.save_on_focus_change.pattern = { "*.lua" }
      autocmds.configure_save_on_focus_change()

      local dir = make_tmp_dir()
      local lua_file = dir .. "/app.lua"
      local txt_file = dir .. "/notes.txt"
      vim.fn.writefile({ "lua0" }, lua_file)
      vim.fn.writefile({ "txt0" }, txt_file)

      vim.cmd("edit " .. vim.fn.fnameescape(lua_file))
      local lua_buf = track_buf(vim.api.nvim_get_current_buf())
      vim.cmd("vsplit " .. vim.fn.fnameescape(txt_file))
      local txt_buf = track_buf(vim.api.nvim_get_current_buf())

      -- Focus is on txt_buf (non-matching); edit both buffers and fire FocusLost
      vim.api.nvim_buf_set_lines(lua_buf, 0, -1, false, { "lua1" })
      vim.api.nvim_buf_set_lines(txt_buf, 0, -1, false, { "txt1" })
      vim.api.nvim_exec_autocmds("FocusLost", {})

      assert.is_false(vim.bo[lua_buf].modified)
      assert.same({ "lua1" }, vim.fn.readfile(lua_file))
      assert.is_true(vim.bo[txt_buf].modified)
      assert.same({ "txt0" }, vim.fn.readfile(txt_file))

      -- Leaving txt_buf to lua_buf also does not save txt_buf
      vim.cmd "wincmd h"
      assert.is_true(vim.bo[txt_buf].modified)
      assert.same({ "txt0" }, vim.fn.readfile(txt_file))
    end)

    it("does not save discarded changes on :q! or :BufferKill!", function()
      local dir = make_tmp_dir()
      local file_a = dir .. "/keep.lua"
      local file_b = dir .. "/discard_q.lua"
      local file_c = dir .. "/discard_kill.lua"
      vim.fn.writefile({ "a0" }, file_a)
      vim.fn.writefile({ "b0" }, file_b)
      vim.fn.writefile({ "c0" }, file_c)

      vim.cmd("edit " .. vim.fn.fnameescape(file_a))
      track_buf(vim.api.nvim_get_current_buf())

      -- :q! on a split should not save the buffer being quit
      vim.cmd("vsplit " .. vim.fn.fnameescape(file_b))
      local buf_b = track_buf(vim.api.nvim_get_current_buf())
      vim.api.nvim_buf_set_lines(buf_b, 0, -1, false, { "b_discarded" })
      vim.cmd "q!"
      assert.same({ "b0" }, vim.fn.readfile(file_b))

      -- :BufferKill! (force) should not save the discarded buffer
      vim.cmd("edit " .. vim.fn.fnameescape(file_c))
      local buf_c = track_buf(vim.api.nvim_get_current_buf())
      vim.api.nvim_buf_set_lines(buf_c, 0, -1, false, { "c_discarded" })
      bufferline.buf_kill("bd", buf_c, true)
      assert.same({ "c0" }, vim.fn.readfile(file_c))
    end)

    it("supports disabling via config and toggling via LvimToggleSaveOnFocusChange", function()
      commands.load(commands.defaults)

      local dir = make_tmp_dir()
      local file = dir .. "/toggle.lua"
      vim.fn.writefile({ "v0" }, file)
      vim.cmd("edit " .. vim.fn.fnameescape(file))
      local buf = track_buf(vim.api.nvim_get_current_buf())

      -- Disable via config boolean
      lvim.save_on_focus_change = false
      autocmds.configure_save_on_focus_change()
      assert.is_false(autocmds.is_save_on_focus_change_enabled())

      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "v1" })
      vim.api.nvim_exec_autocmds("FocusLost", {})
      assert.is_true(vim.bo[buf].modified)
      assert.same({ "v0" }, vim.fn.readfile(file))

      -- Toggle back on via user command
      vim.cmd "LvimToggleSaveOnFocusChange"
      assert.is_true(autocmds.is_save_on_focus_change_enabled())
      vim.api.nvim_exec_autocmds("FocusLost", {})
      assert.is_false(vim.bo[buf].modified)
      assert.same({ "v1" }, vim.fn.readfile(file))

      -- Toggle off via user command
      vim.cmd "LvimToggleSaveOnFocusChange"
      assert.is_false(autocmds.is_save_on_focus_change_enabled())
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "v2" })
      vim.api.nvim_exec_autocmds("FocusLost", {})
      assert.is_true(vim.bo[buf].modified)
      assert.same({ "v1" }, vim.fn.readfile(file))
    end)
  end)

  describe("lvim.core.session", function()
    local uv = vim.uv or vim.loop
    local orig_session_cfg
    local orig_cwd
    local tmp_dirs
    local spawned_jobs

    local function make_tmp_dir()
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir, "p")
      tmp_dirs[#tmp_dirs + 1] = dir
      return (uv.fs_realpath(dir) or dir):gsub("[/\\]+$", "")
    end

    local function clear_all_bufs()
      local scratch = track_buf(vim.api.nvim_create_buf(true, false))
      vim.api.nvim_win_set_buf(0, scratch)
      for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if b ~= scratch and vim.api.nvim_buf_is_valid(b) then
          local ok_j, jid = pcall(vim.api.nvim_buf_get_var, b, "terminal_job_id")
          if ok_j and type(jid) == "number" and jid > 0 then
            pcall(vim.fn.jobstop, jid)
          end
          pcall(vim.api.nvim_buf_delete, b, { force = true })
        end
      end
      return scratch
    end

    before_each(function()
      orig_session_cfg = vim.deepcopy(lvim.session)
      orig_cwd = vim.fn.getcwd()
      tmp_dirs = {}
      spawned_jobs = {}

      local sessions_dir = make_tmp_dir()
      lvim.session = vim.deepcopy(require("lvim.config.defaults").session)
      lvim.session.dir = sessions_dir
      session._reset_state_for_tests()
      session.configure()
    end)

    after_each(function()
      for _, jid in ipairs(spawned_jobs) do
        pcall(vim.fn.jobstop, jid)
      end
      for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_valid(b) and vim.bo[b].buftype == "terminal" then
          local ok_j, jid = pcall(vim.api.nvim_buf_get_var, b, "terminal_job_id")
          if ok_j and type(jid) == "number" and jid > 0 then
            pcall(vim.fn.jobstop, jid)
          end
          pcall(vim.api.nvim_buf_delete, b, { force = true })
        end
      end
      pcall(vim.cmd, "silent cd " .. vim.fn.fnameescape(orig_cwd))
      lvim.session = orig_session_cfg
      session._reset_state_for_tests()
      session.configure()
      for _, dir in ipairs(tmp_dirs) do
        vim.fn.delete(dir, "rf")
      end
    end)

    it("saves and restores buffer list order, active buffer, cursor positions, and skips deleted files", function()
      local workspace = make_tmp_dir()
      local file_a = workspace .. "/a.lua"
      local file_b = workspace .. "/b.lua"
      local file_c = workspace .. "/c.lua"
      vim.fn.writefile({ "alpha 1", "alpha 2", "alpha 3" }, file_a)
      vim.fn.writefile({ "beta 1", "beta 2", "beta 3", "beta 4" }, file_b)
      vim.fn.writefile({ "gamma 1" }, file_c)

      clear_all_bufs()
      vim.cmd("edit " .. vim.fn.fnameescape(file_a))
      local buf_a = track_buf(vim.api.nvim_get_current_buf())
      vim.api.nvim_win_set_cursor(0, { 2, 3 })

      vim.cmd("edit " .. vim.fn.fnameescape(file_b))
      local buf_b = track_buf(vim.api.nvim_get_current_buf())
      vim.api.nvim_win_set_cursor(0, { 3, 2 })

      vim.cmd("edit " .. vim.fn.fnameescape(file_c))
      track_buf(vim.api.nvim_get_current_buf())

      -- Make file_b the active buffer before saving
      vim.cmd("silent buffer " .. buf_b)
      vim.api.nvim_win_set_cursor(0, { 3, 2 })

      assert.is_true(session.save(workspace, { silent = true }))
      assert.is_true(session.has_restorable_session(workspace))

      -- Remove file_c on disk and reset Neovim to a clean startup state
      vim.fn.delete(file_c)
      local empty_buf = clear_all_bufs()

      assert.is_true(session.restore(workspace, { silent = true }))

      -- Disposable empty startup buffer should have been removed
      assert.is_false(vim.api.nvim_buf_is_valid(empty_buf))

      -- Listed file buffers should be restored in original order without deleted file_c
      local restored_paths = {}
      local restored_by_path = {}
      for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_valid(b) and vim.bo[b].buflisted and vim.bo[b].buftype == "" then
          local name = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(b), ":p")
          restored_paths[#restored_paths + 1] = name
          restored_by_path[name] = b
          track_buf(b)
        end
      end
      assert.same({ file_a, file_b }, restored_paths)

      -- Active buffer is file_b with saved cursor position restored
      assert.equal(file_b, vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ":p"))
      assert.same({ 3, 2 }, vim.api.nvim_win_get_cursor(0))

      -- Switching to lazily restored background buffer file_a restores its cursor too
      assert.is_not_nil(restored_by_path[file_a])
      vim.cmd("silent buffer " .. restored_by_path[file_a])
      assert.same({ 2, 3 }, vim.api.nvim_win_get_cursor(0))
    end)

    it("saves and reopens listed terminals with live CWD, custom name, and interleaved tab order", function()
      local workspace = make_tmp_dir()
      local sub_dir = workspace .. "/sub"
      vim.fn.mkdir(sub_dir, "p")
      local file_a = workspace .. "/a.lua"
      local file_b = workspace .. "/b.lua"
      vim.fn.writefile({ "a" }, file_a)
      vim.fn.writefile({ "b" }, file_b)

      clear_all_bufs()
      vim.cmd("edit " .. vim.fn.fnameescape(file_a))
      track_buf(vim.api.nvim_get_current_buf())

      local term_buf = track_buf(vim.api.nvim_create_buf(true, false))
      local job_id = vim.api.nvim_buf_call(term_buf, function()
        return vim.fn.jobstart({ vim.o.shell }, { term = true, cwd = sub_dir })
      end)
      spawned_jobs[#spawned_jobs + 1] = job_id
      vim.bo[term_buf].buflisted = true
      vim.b[term_buf].term_custom_name = "runner"
      vim.wait(150)

      vim.cmd("edit " .. vim.fn.fnameescape(file_b))
      track_buf(vim.api.nvim_get_current_buf())

      local snap = session.capture(workspace)
      assert.equal(2, #snap.buffers)
      assert.equal(1, #snap.terminals)
      assert.equal("listed", snap.terminals[1].kind)
      assert.equal(sub_dir, snap.terminals[1].dir)
      assert.equal("runner", snap.terminals[1].custom_name)
      assert.is_true(snap.buffers[1].order < snap.terminals[1].order)
      assert.is_true(snap.terminals[1].order < snap.buffers[2].order)

      assert.is_true(session.save(workspace, { silent = true }))

      clear_all_bufs()
      assert.is_true(session.restore(workspace, { silent = true }))

      local items = {}
      local restored_term_buf = nil
      for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_valid(b) and vim.bo[b].buflisted then
          track_buf(b)
          if vim.bo[b].buftype == "terminal" then
            items[#items + 1] = "term:" .. tostring(vim.b[b].term_custom_name)
            restored_term_buf = b
          else
            items[#items + 1] = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(b), ":t")
          end
        end
      end

      assert.same({ "a.lua", "term:runner", "b.lua" }, items)
      assert.is_not_nil(restored_term_buf)
      vim.wait(150)
      assert.equal(sub_dir, terminal.get_terminal_cwd(restored_term_buf))
    end)

    it("saves and restores toggleterm terminals (excluding hidden/lazygit) and NvimTree explorer state", function()
      local workspace = make_tmp_dir()
      local sub_dir = workspace .. "/pkg"
      vim.fn.mkdir(sub_dir, "p")
      local file_a = workspace .. "/main.lua"
      vim.fn.writefile({ "return true" }, file_a)

      clear_all_bufs()
      vim.cmd("edit " .. vim.fn.fnameescape(file_a))
      track_buf(vim.api.nvim_get_current_buf())

      local tt_open_buf = make_fake_term_buf("term://" .. sub_dir .. "//1001:/bin/sh;#toggleterm#101", false)
      vim.bo[tt_open_buf].filetype = "toggleterm"
      vim.b[tt_open_buf].term_custom_name = "server"

      local tt_bg_buf = make_fake_term_buf("term://" .. workspace .. "//1002:/bin/sh;#toggleterm#1", false)
      vim.bo[tt_bg_buf].filetype = "toggleterm"

      local tt_lazygit_buf = make_fake_term_buf("term://" .. workspace .. "//1003:lazygit;#toggleterm#99", false)
      vim.bo[tt_lazygit_buf].filetype = "toggleterm"

      local orig_tt_mod = package.loaded["toggleterm.terminal"]
      local orig_nt_api = package.loaded["nvim-tree.api"]
      local orig_nt_view = package.loaded["nvim-tree.view"]
      local orig_nt_core = package.loaded["nvim-tree.core"]
      local orig_nt_lib = package.loaded["nvim-tree.lib"]

      local actions = {}
      local created_terms = {}

      local fake_tt_mod = {
        get_all = function(include_hidden)
          local list = {
            {
              id = 101,
              bufnr = tt_open_buf,
              direction = "horizontal",
              dir = sub_dir,
              hidden = false,
              is_open = function()
                return true
              end,
            },
            {
              id = 1,
              bufnr = tt_bg_buf,
              direction = "float",
              dir = workspace,
              hidden = false,
              is_open = function()
                return false
              end,
            },
          }
          if include_hidden then
            list[#list + 1] = {
              id = 99,
              bufnr = tt_lazygit_buf,
              direction = "float",
              dir = workspace,
              hidden = true,
              is_open = function()
                return true
              end,
            }
          end
          return list
        end,
        get = function(id)
          return created_terms[id]
        end,
        Terminal = {
          new = function(_, spec)
            local instance = {
              id = spec.count,
              direction = spec.direction,
              dir = spec.dir,
              bufnr = nil,
              _open = false,
              is_open = function(self)
                return self._open
              end,
              open = function(self, size, dir_mode)
                self._open = true
                self.bufnr = track_buf(vim.api.nvim_create_buf(false, true))
                actions[#actions + 1] = {
                  op = "tt_open",
                  count = self.id,
                  direction = dir_mode or self.direction,
                  dir = self.dir,
                  size = size,
                }
              end,
              spawn = function(self)
                self.bufnr = track_buf(vim.api.nvim_create_buf(false, true))
                actions[#actions + 1] = {
                  op = "tt_spawn",
                  count = self.id,
                  direction = self.direction,
                  dir = self.dir,
                }
              end,
            }
            created_terms[spec.count] = instance
            return instance
          end,
        },
      }

      local fake_nt_view = {
        is_visible = function()
          return true
        end,
      }
      local fake_nt_core = {
        get_cwd = function()
          return sub_dir
        end,
      }
      local fake_nt_lib = { respect_buf_cwd = true }
      local fake_nt_api = {
        tree = {
          open = function(opts)
            actions[#actions + 1] = { op = "nt_open", path = opts and opts.path or nil }
          end,
          change_root = function(path)
            actions[#actions + 1] = { op = "nt_change_root", path = path }
          end,
        },
      }

      package.loaded["toggleterm.terminal"] = fake_tt_mod
      package.loaded["nvim-tree.api"] = fake_nt_api
      package.loaded["nvim-tree.view"] = fake_nt_view
      package.loaded["nvim-tree.core"] = fake_nt_core
      package.loaded["nvim-tree.lib"] = fake_nt_lib

      local ok_test, test_err = pcall(function()
        local snap = session.capture(workspace)
        assert.is_true(snap.explorer.open)
        assert.equal(sub_dir, snap.explorer.root)
        assert.equal(2, #snap.terminals)
        assert.equal(1, snap.terminals[1].count)
        assert.is_false(snap.terminals[1].was_open)
        assert.equal(101, snap.terminals[2].count)
        assert.is_true(snap.terminals[2].was_open)
        assert.equal("server", snap.terminals[2].custom_name)

        assert.is_true(session.save(workspace, { silent = true }))
        clear_all_bufs()

        assert.is_true(session.restore(workspace, { silent = true }))

        -- Explorer opened at saved root and respect_buf_cwd restored
        assert.is_true(fake_nt_lib.respect_buf_cwd)
        assert.same({ op = "nt_open", path = sub_dir }, actions[1])

        -- Hidden toggleterm spawned in background; open toggleterm opened visibly with custom name
        assert.same({ op = "tt_spawn", count = 1, direction = "float", dir = workspace }, actions[2])
        assert.equal("tt_open", actions[3].op)
        assert.equal(101, actions[3].count)
        assert.equal("horizontal", actions[3].direction)
        assert.equal(sub_dir, actions[3].dir)
        assert.equal("server", vim.b[created_terms[101].bufnr].term_custom_name)

        -- Main file buffer retains focus
        assert.equal(file_a, vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ":p"))
      end)

      package.loaded["toggleterm.terminal"] = orig_tt_mod
      package.loaded["nvim-tree.api"] = orig_nt_api
      package.loaded["nvim-tree.view"] = orig_nt_view
      package.loaded["nvim-tree.core"] = orig_nt_core
      package.loaded["nvim-tree.lib"] = orig_nt_lib

      assert.is_true(ok_test, tostring(test_err))
    end)

    it("handles empty cleanup, malformed JSON, delete, commands, and toggle cleanly", function()
      commands.load(commands.defaults)

      local workspace = make_tmp_dir()
      local file = workspace .. "/app.lua"
      vim.fn.writefile({ "x = 1" }, file)

      clear_all_bufs()
      vim.cmd("edit " .. vim.fn.fnameescape(file))
      track_buf(vim.api.nvim_get_current_buf())

      -- Save via user command
      vim.cmd("LvimSessionSave " .. vim.fn.fnameescape(workspace))
      local session_path = session.get_session_path(workspace)
      assert.equal(1, vim.fn.filereadable(session_path))

      -- Removing all open buffers and saving with remove_if_empty deletes stale session
      clear_all_bufs()
      assert.is_false(session.save(workspace, { silent = true, remove_if_empty = true }))
      assert.equal(0, vim.fn.filereadable(session_path))

      -- Malformed JSON on disk is ignored cleanly without error
      vim.fn.writefile({ "{not valid json" }, session_path)
      assert.is_false(session.has_restorable_session(workspace))
      assert.is_false(session.restore(workspace, { silent = true }))

      -- Delete via user command removes session file
      vim.cmd("LvimSessionDelete " .. vim.fn.fnameescape(workspace))
      assert.equal(0, vim.fn.filereadable(session_path))

      -- Toggle command disables and re-enables session augroup cleanly
      assert.is_true(session.is_enabled())
      vim.cmd "LvimToggleSession"
      assert.is_false(session.is_enabled())
      vim.cmd "LvimToggleSession"
      assert.is_true(session.is_enabled())
    end)

    it("falls back to workspace root if saved terminal dir is gone and gates auto-restore properly", function()
      local workspace = make_tmp_dir()
      local vanished_dir = workspace .. "/gone"
      vim.fn.mkdir(vanished_dir, "p")

      clear_all_bufs()
      local term_buf = track_buf(vim.api.nvim_create_buf(true, false))
      local job_id = vim.api.nvim_buf_call(term_buf, function()
        return vim.fn.jobstart({ vim.o.shell }, { term = true, cwd = vanished_dir })
      end)
      spawned_jobs[#spawned_jobs + 1] = job_id
      vim.bo[term_buf].buflisted = true
      vim.b[term_buf].term_custom_name = "ephemeral"
      vim.wait(150)

      assert.is_true(session.save(workspace, { silent = true }))
      clear_all_bufs()
      vim.fn.delete(vanished_dir, "rf")

      assert.is_true(session.restore(workspace, { silent = true }))
      local restored_term = nil
      for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_valid(b) and vim.bo[b].buftype == "terminal" then
          track_buf(b)
          restored_term = b
        end
      end
      assert.is_not_nil(restored_term)
      vim.wait(150)
      assert.equal(workspace, terminal.get_terminal_cwd(restored_term))
      assert.equal("ephemeral", vim.b[restored_term].term_custom_name)

      -- Headless has no UI so will_auto_restore() is false unless auto_restore_pending is active
      session._reset_state_for_tests { session_root = workspace, workspace_mode = true }
      assert.is_false(session.will_auto_restore())

      -- Verify UI-attached gating via stubbed nvim_list_uis
      local orig_list_uis = vim.api.nvim_list_uis
      vim.api.nvim_list_uis = function()
        return { { width = 120, height = 40 } }
      end
      local ok_gate, gate_err = pcall(function()
        session._reset_state_for_tests { session_root = workspace, workspace_mode = true }
        assert.is_true(session.will_auto_restore())

        -- Excluded workspace skips auto-restore
        lvim.session.exclude_dirs = { workspace }
        assert.is_false(session.will_auto_restore())
        lvim.session.exclude_dirs = {}

        -- Non-workspace mode (e.g. opened with explicit file args) skips auto-restore
        session._reset_state_for_tests { session_root = workspace, workspace_mode = false }
        assert.is_false(session.will_auto_restore())

        -- Stdin mode skips auto-restore
        session._reset_state_for_tests { session_root = workspace, workspace_mode = true, started_from_stdin = true }
        assert.is_false(session.will_auto_restore())

        -- Pending flag keeps will_auto_restore() true so alpha.setup() suppresses autostart
        session._reset_state_for_tests {
          session_root = workspace,
          workspace_mode = true,
          auto_restore_pending = true,
          auto_restore_done = true,
        }
        assert.is_true(session.will_auto_restore())

        -- auto_restore = false skips auto-restore
        session._reset_state_for_tests { session_root = workspace, workspace_mode = true }
        lvim.session.auto_restore = false
        assert.is_false(session.will_auto_restore())
      end)
      vim.api.nvim_list_uis = orig_list_uis
      assert.is_true(ok_gate, tostring(gate_err))
    end)
  end)

  describe("lvim.core.markdown_format", function()
    local uv = vim.uv or vim.loop
    local orig_md_cfg
    local orig_save_cfg
    local tmp_dirs

    local function make_tmp_dir()
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir, "p")
      tmp_dirs[#tmp_dirs + 1] = dir
      return (uv.fs_realpath(dir) or dir):gsub("[/\\]+$", "")
    end

    local function make_fake_prettier(project_dir, script_body)
      local bin_dir = project_dir .. "/node_modules/.bin"
      vim.fn.mkdir(bin_dir, "p")
      local bin_path = bin_dir .. "/prettier"
      vim.fn.writefile(vim.split(script_body, "\n", { plain = true }), bin_path)
      vim.fn.setfperm(bin_path, "rwxr-xr-x")
      return bin_path
    end

    before_each(function()
      orig_md_cfg = vim.deepcopy(lvim.markdown_format_on_save)
      orig_save_cfg = vim.deepcopy(lvim.save_on_focus_change)
      tmp_dirs = {}
      lvim.markdown_format_on_save = vim.deepcopy(require("lvim.config.defaults").markdown_format_on_save)
      lvim.save_on_focus_change = vim.deepcopy(require("lvim.config.defaults").save_on_focus_change)
      markdown_format.configure()
      autocmds.configure_save_on_focus_change()
    end)

    after_each(function()
      lvim.markdown_format_on_save = orig_md_cfg
      lvim.save_on_focus_change = orig_save_cfg
      markdown_format.configure()
      autocmds.configure_save_on_focus_change()
      for _, dir in ipairs(tmp_dirs) do
        vim.fn.delete(dir, "rf")
      end
    end)

    it("detects project Prettier configs and defaults to 90-char prose wrapping otherwise", function()
      local root = make_tmp_dir()
      local nested = root .. "/docs"
      vim.fn.mkdir(nested, "p")
      local md_file = nested .. "/guide.md"
      vim.fn.writefile({ "# Guide" }, md_file)

      -- No config anywhere upward -> default 90-char prose wrap args
      assert.is_false(markdown_format.has_prettier_config(md_file))
      assert.same({ "--prose-wrap", "always", "--print-width", "90" }, markdown_format.get_prettier_extra_args(md_file))

      -- package.json without "prettier" key does not count as Prettier config
      vim.fn.writefile({ '{"name": "demo"}' }, root .. "/package.json")
      assert.is_false(markdown_format.has_prettier_config(md_file))

      -- package.json with "prettier" key defers to project config
      vim.fn.writefile({ '{"name": "demo", "prettier": {"printWidth": 100}}' }, root .. "/package.json")
      assert.is_true(markdown_format.has_prettier_config(md_file))
      assert.same({}, markdown_format.get_prettier_extra_args(md_file))

      -- Remove package.json prettier key and test .prettierrc detection
      vim.fn.writefile({ '{"name": "demo"}' }, root .. "/package.json")
      assert.is_false(markdown_format.has_prettier_config(md_file))
      vim.fn.writefile({ '{"proseWrap": "preserve"}' }, root .. "/.prettierrc")
      assert.is_true(markdown_format.has_prettier_config(md_file))
      assert.same({}, markdown_format.get_prettier_extra_args(md_file))
    end)

    it("formats Markdown on manual save and save-on-focus-change (including Insert mode) and respects guards", function()
      local project = make_tmp_dir()
      local args_log = project .. "/prettier_args.log"
      local bin = make_fake_prettier(
        project,
        table.concat({
          "#!/usr/bin/env bash",
          'printf "%s\\n" "$*" > ' .. vim.fn.shellescape(args_log),
          'content="$(cat)"',
          'if [[ "$content" == *"TRIGGER_FAIL"* ]]; then',
          '  echo "syntax error" >&2',
          "  exit 1",
          "fi",
          'printf "%s\\n" "$content" | sed "s/UNFORMATTED/FORMATTED/g"',
        }, "\n")
      )

      local md_file = project .. "/notes.md"
      local other_file = project .. "/other.lua"
      vim.fn.writefile({ "# Title", "", "UNFORMATTED line" }, md_file)
      vim.fn.writefile({ "local x = 'UNFORMATTED'" }, other_file)

      assert.equal(bin, markdown_format.find_prettier(md_file))
      assert.is_true(markdown_format.is_enabled())

      -- Manual :w formats Markdown and passes default 90-char prose-wrap flags
      vim.cmd("edit " .. vim.fn.fnameescape(md_file))
      local md_buf = track_buf(vim.api.nvim_get_current_buf())
      assert.equal("markdown", vim.bo[md_buf].filetype)
      vim.cmd "silent write"

      assert.same({ "# Title", "", "FORMATTED line" }, vim.fn.readfile(md_file))
      local logged = table.concat(vim.fn.readfile(args_log), " ")
      assert.truthy(logged:find("--prose-wrap always --print-width 90", 1, true))

      -- With project .prettierrc, default prose-wrap flags are omitted
      vim.fn.writefile({ '{"printWidth": 100}' }, project .. "/.prettierrc")
      vim.api.nvim_buf_set_lines(md_buf, 2, 3, false, { "UNFORMATTED again" })
      vim.cmd "silent write"
      assert.same({ "# Title", "", "FORMATTED again" }, vim.fn.readfile(md_file))
      local logged_with_cfg = table.concat(vim.fn.readfile(args_log), " ")
      assert.is_nil(logged_with_cfg:find("--prose-wrap", 1, true))
      vim.fn.delete(project .. "/.prettierrc")

      -- Works automatically via save_on_focus_change (FocusLost) while staying in Insert mode
      local mode_before, mode_after
      vim.keymap.set("i", "<F9>", function()
        mode_before = vim.api.nvim_get_mode().mode
        vim.api.nvim_exec_autocmds("FocusLost", {})
        mode_after = vim.api.nvim_get_mode().mode
      end, { buffer = md_buf })
      vim.api.nvim_buf_set_lines(md_buf, 0, -1, false, { "UNFORMATTED " })
      local keys = vim.api.nvim_replace_termcodes("Atext<F9><Esc>", true, false, true)
      vim.api.nvim_feedkeys(keys, "tx", false)
      assert.equal("i", mode_before)
      assert.equal("i", mode_after)
      assert.same({ "FORMATTED text" }, vim.fn.readfile(md_file))

      -- Formatter failure does not corrupt or blank the buffer
      vim.api.nvim_buf_set_lines(md_buf, 0, -1, false, { "TRIGGER_FAIL keep me" })
      vim.cmd "silent write"
      assert.same({ "TRIGGER_FAIL keep me" }, vim.fn.readfile(md_file))

      -- Buffer-local opt-out skips formatting
      vim.b[md_buf].lvim_disable_markdown_format_on_save = true
      vim.api.nvim_buf_set_lines(md_buf, 0, -1, false, { "UNFORMATTED optout" })
      vim.cmd "silent write"
      assert.same({ "UNFORMATTED optout" }, vim.fn.readfile(md_file))
      vim.b[md_buf].lvim_disable_markdown_format_on_save = nil

      -- Non-markdown files are untouched
      vim.cmd("edit " .. vim.fn.fnameescape(other_file))
      local lua_buf = track_buf(vim.api.nvim_get_current_buf())
      assert.equal("lua", vim.bo[lua_buf].filetype)
      vim.cmd "silent write"
      assert.same({ "local x = 'UNFORMATTED'" }, vim.fn.readfile(other_file))
    end)

    it("supports toggling via LvimToggleMarkdownFormatOnSave and delegates to attached LSP formatter without double-formatting", function()
      commands.load(commands.defaults)

      local project = make_tmp_dir()
      make_fake_prettier(
        project,
        table.concat({
          "#!/usr/bin/env bash",
          'cat | sed "s/RAW/CLI_FMT/g"',
        }, "\n")
      )

      local md_file = project .. "/toggle.md"
      vim.fn.writefile({ "RAW 1" }, md_file)
      vim.cmd("edit " .. vim.fn.fnameescape(md_file))
      local md_buf = track_buf(vim.api.nvim_get_current_buf())
      assert.equal("markdown", vim.bo[md_buf].filetype)

      -- Toggle off via command -> save skips formatting
      assert.is_true(markdown_format.is_enabled())
      vim.cmd "LvimToggleMarkdownFormatOnSave"
      assert.is_false(markdown_format.is_enabled())
      vim.cmd "silent write"
      assert.same({ "RAW 1" }, vim.fn.readfile(md_file))

      -- Toggle back on -> save formats
      vim.cmd "LvimToggleMarkdownFormatOnSave"
      assert.is_true(markdown_format.is_enabled())
      vim.cmd "silent write"
      assert.same({ "CLI_FMT 1" }, vim.fn.readfile(md_file))

      -- When an LSP formatting client is attached, delegates to lvim.lsp.utils.format once (no double format)
      local lsp_utils = require "lvim.lsp.utils"
      local orig_get_clients = vim.lsp.get_clients
      local orig_format = lsp_utils.format
      local orig_filter = lsp_utils.format_filter
      local format_calls = 0

      vim.lsp.get_clients = function()
        return {
          {
            name = "null-ls",
            supports_method = function()
              return true
            end,
          },
        }
      end
      lsp_utils.format_filter = function()
        return true
      end
      lsp_utils.format = function(opts)
        format_calls = format_calls + 1
        vim.api.nvim_buf_set_lines(opts.bufnr or 0, 0, -1, false, { "LSP_FMT" })
      end

      autocmds.enable_format_on_save()
      local ok_lsp, lsp_err = pcall(function()
        vim.api.nvim_buf_set_lines(md_buf, 0, -1, false, { "RAW 2" })
        vim.cmd "silent write"
        assert.equal(1, format_calls)
        assert.same({ "LSP_FMT" }, vim.fn.readfile(md_file))
      end)

      autocmds.disable_format_on_save()
      vim.lsp.get_clients = orig_get_clients
      lsp_utils.format = orig_format
      lsp_utils.format_filter = orig_filter
      assert.is_true(ok_lsp, tostring(lsp_err))
    end)
  end)

  describe("modifier keymaps and which-key <leader>k menus", function()
    it("merges default opts in set_keymaps and preserves descriptions without binding <C-o>/<M-o>", function()
      local defaults = keymappings.get_defaults()
      assert.is_nil(defaults.term_mode["<C-o>"])
      assert.is_nil(defaults.term_mode["<M-o>"])
      assert.is_nil(defaults.normal_mode["<C-o>"])

      local fired = 0
      keymappings.set_keymaps("n", "<M-z>", {
        function()
          fired = fired + 1
        end,
        { desc = "Test alt action" },
      })

      local found = nil
      for _, km in ipairs(vim.api.nvim_get_keymap "n") do
        if km.lhs == "<M-z>" then
          found = km
          break
        end
      end
      assert.is_table(found)
      assert.equal("Test alt action", found.desc)
      assert.equal(1, found.silent)
      assert.equal(1, found.noremap)
      found.callback()
      assert.equal(1, fired)

      pcall(vim.api.nvim_del_keymap, "n", "<M-z>")
    end)

    it("populates <leader>ka and <leader>kc dynamically, collapses digits, filters defaults, and respects overrides", function()
      local wk = require "lvim.core.which-key"
      wk.config()

      local mappings = lvim.builtin.which_key.mappings
      assert.is_table(mappings.k)
      assert.equal("Keys", mappings.k.name)
      assert.equal("Alt", mappings.k.a.name)
      assert.equal("Ctrl", mappings.k.c.name)

      local orig_get_keymap = vim.api.nvim_get_keymap
      local invoked = 0
      local fake_maps = {
        n = {
          { lhs = "<M-f>", desc = "Recent files", callback = function() invoked = invoked + 1 end },
          { lhs = "<M-O>", desc = "Toggle symbols dock", callback = function() end },
          { lhs = "<M-h>", rhs = "<C-W>h", desc = "Window left" },
          { lhs = "<M-H>", desc = "Move buffer prev", callback = function() end },
          { lhs = "<C-E>", desc = "Toggle explorer", callback = function() end },
          { lhs = "<C-L>", desc = ":help CTRL-L-default", rhs = "<Cmd>nohlsearch<CR>" },
          { lhs = "<C-W>d", desc = "Show diagnostics", callback = function() end },
        },
        t = {
          { lhs = "<M-Space>", desc = "Open leader menu", callback = function() end },
          { lhs = "<M-Esc>", rhs = "<C-\\><C-N>", desc = "Exit terminal mode" },
          { lhs = "<C-N>", rhs = "<C-\\><C-N>", desc = "Exit terminal mode" },
          { lhs = "<C-Bslash>", rhs = "<C-\\><C-N>", desc = "Exit terminal mode" },
          { lhs = "<C-S-Tab>", desc = "Buffer picker", callback = function() end },
          { lhs = "<C-Tab>", desc = "Buffer picker", callback = function() end },
        },
        i = {},
        x = {},
      }
      for d = 1, 9 do
        table.insert(fake_maps.n, {
          lhs = string.format("<M-%d>", d),
          desc = string.format("Go to buffer %d", d),
          callback = function() end,
        })
      end

      -- Pre-existing user override must be preserved
      mappings.k.a["r"] = { function() end, "Alt+r · Rename terminal (term)" }

      vim.api.nvim_get_keymap = function(mode)
        return fake_maps[mode] or {}
      end
      local ok, err = pcall(function()
        wk.populate_modifier_menus(mappings)
        -- Second call must be idempotent (e.g. must not re-expand collapsed 2..9)
        wk.populate_modifier_menus(mappings)
      end)
      vim.api.nvim_get_keymap = orig_get_keymap
      assert.is_true(ok, tostring(err))

      -- Alt menu checks (case preserved, digits collapsed, <Esc> skipped, user override kept)
      assert.equal("Alt+f · Recent files", mappings.k.a["f"][2])
      assert.equal("Alt+O · Toggle symbols dock", mappings.k.a["O"][2])
      assert.equal("Alt+h · Window left", mappings.k.a["h"][2])
      assert.equal("Alt+H · Move buffer prev", mappings.k.a["H"][2])
      assert.equal("Alt+Space · Open leader menu", mappings.k.a["<Space>"][2])
      assert.equal("Alt+1..9 · Go to buffer", mappings.k.a["1"][2])
      assert.is_nil(mappings.k.a["2"])
      assert.is_nil(mappings.k.a["9"])
      assert.is_nil(mappings.k.a["<Esc>"])
      assert.equal("Alt+r · Rename terminal (term)", mappings.k.a["r"][2])

      -- Normal-mode action executes directly
      mappings.k.a["f"][1]()
      assert.equal(1, invoked)

      -- Ctrl menu checks (lowercased letter, built-in :help filtered, multi-key <C-w>d skipped, <C-Bslash> normalized)
      assert.equal("Ctrl+e · Toggle explorer", mappings.k.c["e"][2])
      assert.equal("Ctrl+n · Exit terminal mode", mappings.k.c["n"][2])
      assert.equal("Ctrl+\\ · Exit terminal mode", mappings.k.c["\\"][2])
      assert.equal("Ctrl+Tab · Buffer picker", mappings.k.c["<Tab>"][2])
      assert.is_nil(mappings.k.c["l"])
      assert.is_nil(mappings.k.c["w"])
      assert.is_nil(mappings.k.c["<S-Tab>"])
    end)
  end)

  describe("nvimtree and project root preservation", function()
    it("preserves explicit user false overrides and keeps scoped 0x roots across change_root and DirChanged", function()
      local nvimtree = require "lvim.core.nvimtree"
      local tmp = vim.fn.tempname()
      local hex_a = tmp .. "/test/Addresses/bsc/2025/0x9F3c1A6B279A18f59B0f862eD264Ab0D4e636287"
      local hex_b = tmp .. "/test/Addresses/bsc/2025/0x9f20a2Af3C8d7443FAb6C3d33066f19967015769"
      local other = vim.fn.tempname()
      vim.fn.mkdir(tmp .. "/.git", "p")
      vim.fn.mkdir(hex_a .. "/src", "p")
      vim.fn.mkdir(hex_b .. "/src", "p")
      vim.fn.mkdir(other, "p")
      local sol_a = hex_a .. "/src/0x9f44bbd4Efae0a1f8F75d5d67332Bb2e5f4723aE.sol"
      local meta_a = hex_a .. "/metadata.json"
      local sol_b = hex_b .. "/src/Other.sol"
      local readme = tmp .. "/README.md"
      vim.fn.writefile({ "library SafeMath {}" }, sol_a)
      vim.fn.writefile({ "{}" }, meta_a)
      vim.fn.writefile({ "contract Other {}" }, sol_b)
      vim.fn.writefile({ "# repo" }, readme)

      local orig_cwd = vim.fn.getcwd()
      local orig_proj_active = lvim.builtin.project.active
      local orig_nt_cfg = vim.deepcopy(lvim.builtin.nvimtree)
      local orig_loaded = {
        ["nvim-tree"] = package.loaded["nvim-tree"],
        ["nvim-tree.core"] = package.loaded["nvim-tree.core"],
        ["nvim-tree.actions"] = package.loaded["nvim-tree.actions"],
        ["nvim-tree.utils"] = package.loaded["nvim-tree.utils"],
        ["nvim-tree.events"] = package.loaded["nvim-tree.events"],
        ["nvim-tree.view"] = package.loaded["nvim-tree.view"],
      }

      local current_root = hex_a
      local received_opts = nil
      local change_dir_calls = {}
      local fake_nt = {
        setup = function(opts)
          received_opts = vim.deepcopy(opts)
        end,
        get_config = function()
          return received_opts
        end,
        change_root = function(path)
          current_root = vim.fn.fnamemodify(path, ":p:h")
        end,
        change_dir = function(dir)
          change_dir_calls[#change_dir_calls + 1] = dir
          current_root = dir
        end,
      }
      package.loaded["nvim-tree"] = fake_nt
      package.loaded["nvim-tree.core"] = {
        get_cwd = function()
          return current_root
        end,
      }
      package.loaded["nvim-tree.actions"] = {
        root = {
          change_dir = {
            fn = function(dir)
              change_dir_calls[#change_dir_calls + 1] = dir
              current_root = dir
            end,
          },
        },
      }
      package.loaded["nvim-tree.utils"] = {
        str_find = function(haystack, needle)
          return string.find(haystack, needle, 1, true) ~= nil
        end,
      }
      package.loaded["nvim-tree.events"] = { Event = { Resize = "Resize" }, subscribe = function() end }
      package.loaded["nvim-tree.view"] = {
        View = { winopts = { winfixwidth = true, winfixheight = false }, float = { enable = false } },
        open = function() end,
        reposition_window = function() end,
        resize = function() end,
        is_visible = function()
          return false
        end,
      }

      local ok, err = pcall(function()
        lvim.builtin.project.active = true
        nvimtree.config()
        lvim.builtin.nvimtree.setup.respect_buf_cwd = false
        lvim.builtin.nvimtree.setup.update_focused_file.update_root.enable = false
        nvimtree.setup()
        -- Idempotent on reload
        nvimtree.setup()

        assert.is_false(received_opts.respect_buf_cwd)
        assert.is_true(received_opts.sync_root_with_cwd)
        assert.is_false(received_opts.update_focused_file.update_root.enable)

        -- Focusing a file inside the active 0x root does not widen root back to repo vim_cwd
        local buf_a = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_set_name(buf_a, sol_a)
        vim.api.nvim_set_current_buf(buf_a)
        vim.cmd("cd " .. vim.fn.fnameescape(tmp))
        change_dir_calls = {}
        assert.equal(hex_a, nvimtree.resolve_focused_root(sol_a, hex_a, buf_a, tmp))
        fake_nt.change_root(sol_a, buf_a)
        assert.equal(hex_a, current_root)
        assert.equal(0, #change_dir_calls)

        -- Manual subdirectory root under 0x is also preserved for files inside it
        current_root = hex_a .. "/src"
        fake_nt.change_root(sol_a, buf_a)
        assert.equal(hex_a .. "/src", current_root)

        -- Focusing a file in another 0x dir switches directly to that 0x dir (not umbrella repo root)
        current_root = hex_a
        local buf_b = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_set_name(buf_b, sol_b)
        fake_nt.change_root(sol_b, buf_b)
        assert.equal(hex_b, current_root)

        -- Focusing a file at the repo root resolves to repo root
        local buf_readme = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_set_name(buf_readme, readme)
        fake_nt.change_root(readme, buf_readme)
        assert.equal(tmp, current_root)

        -- Global DirChanged from 0x dir up to enclosing repo keeps 0x root while buffer is inside 0x
        current_root = hex_a
        local buf_meta = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_set_name(buf_meta, meta_a)
        vim.api.nvim_set_current_buf(buf_meta)
        vim.cmd("cd " .. vim.fn.fnameescape(hex_a))
        change_dir_calls = {}
        vim.cmd("cd " .. vim.fn.fnameescape(tmp))
        assert.equal(hex_a, current_root)
        assert.equal(0, #change_dir_calls)

        -- Changing cwd to an enclosing repo while focused on a different 0x dir roots at that 0x dir
        assert.equal(hex_b, nvimtree.resolve_sync_root(tmp, other, buf_b))

        -- Changing cwd to an unrelated directory still syncs explorer root
        vim.cmd("cd " .. vim.fn.fnameescape(other))
        assert.equal(other, current_root)
      end)

      pcall(vim.cmd, "cd " .. vim.fn.fnameescape(orig_cwd))
      pcall(vim.api.nvim_del_augroup_by_name, "LvimNvimTreeDirSync")
      pcall(vim.api.nvim_del_augroup_by_name, "LvimNvimTreeBottomResize")
      lvim.builtin.project.active = orig_proj_active
      lvim.builtin.nvimtree = orig_nt_cfg
      for k, v in pairs(orig_loaded) do
        package.loaded[k] = v
      end
      vim.fn.delete(tmp, "rf")
      vim.fn.delete(other, "rf")
      assert.is_true(ok, tostring(err))
    end)

    it("ignores unnamed, directory, lir, and NvimTree buffers in project.nvim is_file", function()
      local project_mod = require "lvim.core.project"
      local tmp = vim.fn.tempname()
      vim.fn.mkdir(tmp, "p")
      local file = tmp .. "/note.txt"
      vim.fn.writefile({ "ok" }, file)

      local orig_project_nvim = package.loaded["project_nvim"]
      local orig_project_sub = package.loaded["project_nvim.project"]
      local fake_proj = {
        is_file = function()
          return vim.bo.buftype == ""
        end,
      }
      package.loaded["project_nvim"] = { setup = function() end }
      package.loaded["project_nvim.project"] = fake_proj

      local ok, err = pcall(function()
        project_mod.setup()
        -- Idempotent on reload
        project_mod.setup()

        local empty_buf = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_set_current_buf(empty_buf)
        assert.is_false(fake_proj.is_file())

        local dir_buf = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_set_name(dir_buf, tmp)
        vim.api.nvim_buf_call(dir_buf, function()
          assert.is_false(fake_proj.is_file())
        end)

        local lir_buf = track_buf(vim.api.nvim_create_buf(false, true))
        vim.api.nvim_buf_set_name(lir_buf, tmp .. "/lir-view")
        vim.bo[lir_buf].buftype = ""
        vim.api.nvim_buf_call(lir_buf, function()
          vim.cmd "noautocmd setlocal filetype=lir"
          assert.is_false(fake_proj.is_file())
        end)

        local nt_buf = track_buf(vim.api.nvim_create_buf(false, true))
        vim.api.nvim_buf_set_name(nt_buf, tmp .. "/NvimTree_1")
        vim.bo[nt_buf].buftype = ""
        vim.bo[nt_buf].filetype = "NvimTree"
        vim.api.nvim_set_current_buf(nt_buf)
        assert.is_false(fake_proj.is_file())

        local file_buf = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_set_name(file_buf, file)
        vim.api.nvim_set_current_buf(file_buf)
        assert.is_true(fake_proj.is_file())
      end)

      package.loaded["project_nvim"] = orig_project_nvim
      package.loaded["project_nvim.project"] = orig_project_sub
      vim.fn.delete(tmp, "rf")
      assert.is_true(ok, tostring(err))
    end)
  end)

  describe("terminal window options on session restore", function()
    it("applies fixed-width absolute line numbers on regular terminals and hides numbers on floats without clobbering file windows", function()
      local orig_num = vim.go.number
      local orig_rnu = vim.go.relativenumber
      local orig_nw = vim.go.numberwidth
      local orig_sc = vim.go.signcolumn
      local orig_fc = vim.go.foldcolumn
      local orig_so = vim.go.scrolloff
      local orig_hide = lvim.builtin.terminal.hide_numbers
      local orig_ln = lvim.builtin.terminal.line_numbers
      local orig_tnw = lvim.builtin.terminal.numberwidth
      local tmp = vim.fn.tempname()
      vim.fn.mkdir(tmp, "p")
      local f1 = tmp .. "/README.md"
      local f2 = tmp .. "/TODO.md"
      vim.fn.writefile({ "# readme" }, f1)
      vim.fn.writefile({ "# todo" }, f2)

      local ok, err = pcall(function()
        vim.o.number = true
        vim.o.relativenumber = true
        vim.o.numberwidth = 4
        vim.o.signcolumn = "yes"
        vim.o.foldcolumn = "1"
        vim.o.scrolloff = 8
        lvim.builtin.terminal.hide_numbers = true
        lvim.builtin.terminal.line_numbers = true
        lvim.builtin.terminal.numberwidth = 6

        local win = vim.api.nvim_get_current_win()
        local b1 = track_buf(vim.fn.bufadd(f1))
        vim.bo[b1].buflisted = true
        vim.cmd("silent buffer " .. b1)
        assert.is_true(vim.wo[win].number)
        assert.equal(4, vim.wo[win].numberwidth)
        assert.equal("yes", vim.wo[win].signcolumn)

        -- Spawn listed terminal in background via nvim_buf_call (same path as session.restore)
        local tbuf = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_call(tbuf, function()
          if vim.fn.has "nvim-0.11" == 1 then
            vim.fn.jobstart({ "sh" }, { term = true, cwd = tmp })
          else
            vim.fn.termopen({ "sh" }, { cwd = tmp })
          end
        end)

        -- Switching main window to restored regular terminal enables fixed 6-col absolute numbers
        -- while keeping signcolumn/foldcolumn/scrolloff clean
        vim.cmd("silent buffer " .. tbuf)
        assert.is_true(vim.wo[win].number)
        assert.is_false(vim.wo[win].relativenumber)
        assert.equal(6, vim.wo[win].numberwidth)
        assert.equal("no", vim.wo[win].signcolumn)
        assert.equal("0", vim.wo[win].foldcolumn)
        assert.is_false(vim.wo[win].list)
        assert.is_false(vim.wo[win].wrap)
        assert.equal(0, vim.wo[win].scrolloff)
        assert.equal(0, vim.wo[win].sidescrolloff)

        -- Switching to a previously unseen file buffer preserves global file window options
        local b2 = track_buf(vim.fn.bufadd(f2))
        vim.bo[b2].buflisted = true
        vim.cmd("silent buffer " .. b2)
        assert.is_true(vim.wo[win].number)
        assert.is_true(vim.wo[win].relativenumber)
        assert.equal(4, vim.wo[win].numberwidth)
        assert.equal("yes", vim.wo[win].signcolumn)
        assert.equal("1", vim.wo[win].foldcolumn)
        assert.equal(8, vim.wo[win].scrolloff)

        -- Opening the same terminal in a new split also applies fixed 6-col absolute numbers
        vim.cmd "vsplit"
        local win2 = vim.api.nvim_get_current_win()
        vim.api.nvim_win_set_buf(win2, tbuf)
        assert.is_true(vim.wo[win2].number)
        assert.equal(6, vim.wo[win2].numberwidth)
        assert.equal("no", vim.wo[win2].signcolumn)
        vim.api.nvim_win_close(win2, true)

        -- Floating / toggleterm terminals stay numberless
        local fbuf = track_buf(vim.api.nvim_create_buf(false, false))
        local fwin = vim.api.nvim_open_win(fbuf, true, {
          relative = "editor",
          width = 30,
          height = 6,
          row = 1,
          col = 1,
        })
        if vim.fn.has "nvim-0.11" == 1 then
          vim.fn.jobstart({ "sh" }, { term = true, cwd = tmp })
        else
          vim.fn.termopen({ "sh" }, { cwd = tmp })
        end
        assert.is_false(vim.wo[fwin].number)
        assert.is_false(vim.wo[fwin].relativenumber)
        vim.api.nvim_win_close(fwin, true)

        -- Respects line_numbers = false opt-out on regular terminals
        lvim.builtin.terminal.line_numbers = false
        local tbuf2 = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_call(tbuf2, function()
          if vim.fn.has "nvim-0.11" == 1 then
            vim.fn.jobstart({ "sh" }, { term = true, cwd = tmp })
          else
            vim.fn.termopen({ "sh" }, { cwd = tmp })
          end
        end)
        vim.cmd("silent buffer " .. b1)
        vim.cmd("silent buffer " .. tbuf2)
        assert.is_false(vim.wo[win].number)
      end)

      lvim.builtin.terminal.hide_numbers = orig_hide
      lvim.builtin.terminal.line_numbers = orig_ln
      lvim.builtin.terminal.numberwidth = orig_tnw
      vim.o.number = orig_num
      vim.o.relativenumber = orig_rnu
      vim.o.numberwidth = orig_nw
      vim.o.signcolumn = orig_sc
      vim.o.foldcolumn = orig_fc
      vim.o.scrolloff = orig_so
      vim.fn.delete(tmp, "rf")
      assert.is_true(ok, tostring(err))
    end)
  end)

  describe("terminal desktop notifications", function()
    it("parses OSC 9, OSC 777, and OSC 99 payloads while ignoring non-notification sequences", function()
      -- OSC 9: plain, BEL/ST-terminated, and numeric text vs ignored ConEmu subcommands
      assert.same({ body = "hello", protocol = "osc9" }, terminal.parse_terminal_notification "\027]9;hello")
      assert.same({ body = "bel msg", protocol = "osc9" }, terminal.parse_terminal_notification "\027]9;bel msg\007")
      assert.same({ body = "st msg", protocol = "osc9" }, terminal.parse_terminal_notification "\027]9;st msg\027\\")
      assert.same(
        { body = "3 tasks done", protocol = "osc9" },
        terminal.parse_terminal_notification "\027]9;3 tasks done"
      )

      assert.is_nil(terminal.parse_terminal_notification "\027]9;4;1;50")
      assert.is_nil(terminal.parse_terminal_notification "\027]9;4;0")
      assert.is_nil(terminal.parse_terminal_notification "\027]9;9;/tmp/dir")
      assert.is_nil(terminal.parse_terminal_notification "\027]9;1;100")
      assert.is_nil(terminal.parse_terminal_notification "\027]9;5")
      assert.is_nil(terminal.parse_terminal_notification "\027]9;   ")

      -- OSC 777: title + body (preserving semicolons in body), title-only, and ignored subcommands
      assert.same(
        { title = "Title", body = "Body;with;semis", protocol = "osc777" },
        terminal.parse_terminal_notification "\027]777;notify;Title;Body;with;semis"
      )
      assert.same({ title = "OnlyTitle", protocol = "osc777" }, terminal.parse_terminal_notification "\027]777;notify;OnlyTitle")
      assert.is_nil(terminal.parse_terminal_notification "\027]777;tab;foo")
      assert.is_nil(terminal.parse_terminal_notification "\027]777;notify;;  ")

      -- OSC 99: single-chunk, multi-chunk assembly, base64 decoding, urgency, and ignored probes
      local buf = 9001
      assert.same(
        { title = "Quick", protocol = "osc99" },
        terminal.parse_terminal_notification("\027]99;;Quick", buf)
      )
      assert.is_nil(terminal.parse_terminal_notification("\027]99;i=id1:d=0:u=2;Agy ", buf))
      assert.is_nil(terminal.parse_terminal_notification("\027]99;i=id1:d=0;Finished", buf))
      local b64_body = vim.base64.encode "All tests passed"
      assert.same(
        { title = "Agy Finished", body = "All tests passed", urgency = "critical", protocol = "osc99" },
        terminal.parse_terminal_notification("\027]99;i=id1:d=1:p=body:e=1;" .. b64_body, buf)
      )

      assert.is_nil(terminal.parse_terminal_notification("\027]99;p=?;", buf))
      assert.is_nil(terminal.parse_terminal_notification("\027]99;i=id2:p=alive;", buf))
      assert.is_nil(terminal.parse_terminal_notification("\027]99;i=id2:p=close;", buf))
      assert.is_nil(terminal.parse_terminal_notification("\027]99;i=id2:a=close;", buf))
      assert.is_nil(terminal.parse_terminal_notification "\027]0;window title")
    end)

    it("enforces focus, cooldown, cmd flags, config toggles, and clears OSC 99 state on wipeout", function()
      local orig_cfg = vim.deepcopy(lvim.builtin.terminal.desktop_notifications)
      local tmp = vim.fn.tempname()
      vim.fn.mkdir(tmp, "p")

      local ok, err = pcall(function()
        lvim.builtin.terminal.desktop_notifications = {
          enabled = true,
          cooldown_ms = 5000,
          when_focused = false,
          app_name = "LunarVim",
          urgency = "normal",
          timeout_ms = 4000,
          debug = false,
        }

        local other_buf = track_buf(vim.api.nvim_create_buf(true, false))
        local term_buf = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_call(term_buf, function()
          if vim.fn.has "nvim-0.11" == 1 then
            vim.fn.jobstart({ "sh" }, { term = true, cwd = tmp })
          else
            vim.fn.termopen({ "sh" }, { cwd = tmp })
          end
        end)
        vim.b[term_buf].term_custom_name = "agy-main"
        terminal.invalidate_terminal_cache()

        local sent = {}
        local function dispatcher(cmd, info)
          sent[#sent + 1] = { cmd = cmd, info = info }
        end

        -- 1. Suppresses when Neovim is focused AND terminal buffer is currently active
        vim.api.nvim_set_current_buf(term_buf)
        local ok1, reason1 = terminal.handle_terminal_request(term_buf, "\027]9;-flag", {
          focused = true,
          now_ns = 10 * 1e9,
          dispatcher = dispatcher,
        })
        assert.is_false(ok1)
        assert.equal("focused", reason1)
        assert.equal(0, #sent)

        -- 2. Dispatches when viewing another buffer, preserving `--` before `-flag` and sync hint
        vim.api.nvim_set_current_buf(other_buf)
        local ok2, cmd2 = terminal.handle_terminal_request(term_buf, "\027]9;-flag", {
          focused = true,
          now_ns = 10 * 1e9,
          dispatcher = dispatcher,
        })
        assert.is_true(ok2)
        assert.same({
          "notify-send",
          "-a",
          "LunarVim",
          "-u",
          "normal",
          "-h",
          "string:x-canonical-private-synchronous:lvim-term-" .. tostring(term_buf),
          "-t",
          "4000",
          "--",
          "agy-main",
          "-flag",
        }, cmd2)

        -- 3. Cooldown suppresses rapid repeat within 5000ms
        local ok3, reason3 = terminal.handle_terminal_request(term_buf, "\027]9;second", {
          focused = false,
          now_ns = 12 * 1e9,
          dispatcher = dispatcher,
        })
        assert.is_false(ok3)
        assert.equal("cooldown", reason3)

        -- 4. Sends after cooldown elapses, even if current buf is term_buf when Neovim lost OS focus
        vim.api.nvim_set_current_buf(term_buf)
        local ok4 = terminal.handle_terminal_request(term_buf, "\027]777;notify;Done;Turn complete", {
          focused = false,
          now_ns = 16 * 1e9,
          dispatcher = dispatcher,
        })
        assert.is_true(ok4)
        assert.equal("agy-main · Done", sent[#sent].info.summary)
        assert.equal("Turn complete", sent[#sent].info.body)

        -- 5. Sends while focused when when_focused = true
        lvim.builtin.terminal.desktop_notifications.when_focused = true
        local ok5 = terminal.handle_terminal_request(term_buf, "\027]9;focused alert", {
          focused = true,
          now_ns = 25 * 1e9,
          dispatcher = dispatcher,
        })
        assert.is_true(ok5)

        -- 6. Disabled config skips dispatch
        lvim.builtin.terminal.desktop_notifications.enabled = false
        local ok6, reason6 = terminal.handle_terminal_request(term_buf, "\027]9;ignored", {
          focused = false,
          now_ns = 35 * 1e9,
          dispatcher = dispatcher,
        })
        assert.is_false(ok6)
        assert.equal("disabled", reason6)

        -- 7. BufWipeout clears buffered partial OSC 99 chunks
        assert.is_nil(terminal.parse_terminal_notification("\027]99;i=orphan:d=0;stale ", term_buf))
        pcall(vim.api.nvim_buf_delete, term_buf, { force = true })
        assert.same(
          { title = "fresh", protocol = "osc99" },
          terminal.parse_terminal_notification("\027]99;i=orphan:d=1;fresh", term_buf)
        )
      end)

      lvim.builtin.terminal.desktop_notifications = orig_cfg
      vim.fn.delete(tmp, "rf")
      assert.is_true(ok, tostring(err))
    end)

    it("forwards live TermRequest events from background terminal buffers", function()
      if vim.fn.exists "##TermRequest" ~= 1 then
        return
      end

      local orig_cfg = vim.deepcopy(lvim.builtin.terminal.desktop_notifications)
      local tmp = vim.fn.tempname()
      vim.fn.mkdir(tmp, "p")

      local ok, err = pcall(function()
        local captured = {}
        lvim.builtin.terminal.desktop_notifications = {
          enabled = true,
          cooldown_ms = 0,
          when_focused = false,
          app_name = "LunarVim",
          urgency = "normal",
          dispatcher = function(cmd, info)
            captured[#captured + 1] = { cmd = cmd, info = info }
          end,
        }

        local main_buf = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_set_current_buf(main_buf)

        local term_buf = track_buf(vim.api.nvim_create_buf(true, false))
        vim.b[term_buf].term_custom_name = "agy-cli"
        vim.api.nvim_buf_call(term_buf, function()
          vim.fn.jobstart({ "bash", "-c", "printf '\\033]9;agy turn done\\007'" }, { term = true, cwd = tmp })
        end)

        local received = vim.wait(1000, function()
          return #captured > 0
        end, 20)
        assert.is_true(received, "Expected live TermRequest to invoke desktop notification dispatcher")
        assert.equal("agy-cli", captured[1].info.summary)
        assert.equal("agy turn done", captured[1].info.body)
        assert.is_true(
          vim.tbl_contains(captured[1].cmd, "string:x-canonical-private-synchronous:lvim-term-" .. tostring(term_buf))
        )
      end)

      lvim.builtin.terminal.desktop_notifications = orig_cfg
      vim.fn.delete(tmp, "rf")
      assert.is_true(ok, tostring(err))
    end)

    it("resolves desktop notification sound commands and respects opt-out/custom overrides", function()
      local orig_cfg = vim.deepcopy(lvim.builtin.terminal.desktop_notifications)
      local tmp = vim.fn.tempname()
      vim.fn.mkdir(tmp, "p")
      local custom_sound = tmp .. "/ping.oga"
      vim.fn.writefile({ "fake-audio" }, custom_sound)

      local ok, err = pcall(function()
        -- Default config enables sound
        terminal.config()
        assert.is_true(lvim.builtin.terminal.desktop_notifications.sound)

        -- Opt-out returns nil
        assert.is_nil(terminal.resolve_notification_sound_cmd(false))
        assert.is_nil(terminal.resolve_notification_sound_cmd(nil))

        -- Custom command table is preserved when executable and rejected otherwise
        assert.same({ "sh", "-c", "true" }, terminal.resolve_notification_sound_cmd { "sh", "-c", "true" })
        assert.is_nil(terminal.resolve_notification_sound_cmd { "__nonexistent_audio_player__", custom_sound })
        assert.is_nil(terminal.resolve_notification_sound_cmd {})

        -- Non-existent file path returns nil
        assert.is_nil(terminal.resolve_notification_sound_cmd(tmp .. "/missing.oga"))

        -- Readable custom file path resolves when a supported player is installed
        local has_player = vim.fn.executable "pw-play" == 1
          or vim.fn.executable "paplay" == 1
          or vim.fn.executable "afplay" == 1
        local file_cmd = terminal.resolve_notification_sound_cmd(custom_sound)
        if has_player then
          assert.is_table(file_cmd)
          assert.equal(custom_sound, file_cmd[2])
        else
          assert.is_nil(file_cmd)
        end

        -- Boolean true resolves default freedesktop sound or canberra fallback when available
        local default_cmd = terminal.resolve_notification_sound_cmd(true)
        if
          (has_player and vim.fn.filereadable "/usr/share/sounds/freedesktop/stereo/complete.oga" == 1)
          or vim.fn.executable "canberra-gtk-play" == 1
        then
          assert.is_table(default_cmd)
          assert.is_true(#default_cmd >= 2)
        end

        -- Dispatcher receives resolved sound_cmd only when sound is enabled and notification is not suppressed
        local term_buf = track_buf(vim.api.nvim_create_buf(true, false))
        vim.api.nvim_buf_call(term_buf, function()
          if vim.fn.has "nvim-0.11" == 1 then
            vim.fn.jobstart({ "sh" }, { term = true, cwd = tmp })
          else
            vim.fn.termopen({ "sh" }, { cwd = tmp })
          end
        end)

        local captured = {}
        local function dispatcher(cmd, info)
          captured[#captured + 1] = { cmd = cmd, info = info }
        end

        lvim.builtin.terminal.desktop_notifications = {
          enabled = true,
          cooldown_ms = 0,
          when_focused = true,
          sound = { "sh", "-c", "true" },
        }
        assert.is_true(terminal.handle_terminal_request(term_buf, "\027]9;with sound", {
          focused = true,
          now_ns = 100 * 1e9,
          dispatcher = dispatcher,
        }))
        assert.same({ "sh", "-c", "true" }, captured[1].info.sound_cmd)

        lvim.builtin.terminal.desktop_notifications.sound = false
        assert.is_true(terminal.handle_terminal_request(term_buf, "\027]9;muted", {
          focused = true,
          now_ns = 101 * 1e9,
          dispatcher = dispatcher,
        }))
        assert.is_nil(captured[2].info.sound_cmd)
      end)

      lvim.builtin.terminal.desktop_notifications = orig_cfg
      vim.fn.delete(tmp, "rf")
      assert.is_true(ok, tostring(err))
    end)
  end)

  describe("terminal and insert mode unwinding without state corruption", function()
    it("uses :stopinsert instead of synchronous feedkeys('nx') for t/i/R modes and preserves t mode in focus_main_window", function()
      local orig_get_mode = vim.api.nvim_get_mode
      local orig_feedkeys = vim.api.nvim_feedkeys
      local orig_cmd = vim.cmd
      local orig_schedule = vim.schedule
      local orig_nt_view = package.loaded["nvim-tree.view"]
      local orig_nt_api = package.loaded["nvim-tree.api"]

      local fake_mode = "n"
      local feedkeys_calls = {}
      local cmd_calls = {}
      local scheduled = {}

      local ok, err = pcall(function()
        vim.api.nvim_get_mode = function()
          return { mode = fake_mode, blocking = false }
        end
        vim.api.nvim_feedkeys = function(keys, mode, escape_ks)
          feedkeys_calls[#feedkeys_calls + 1] = { keys = keys, mode = mode, escape_ks = escape_ks }
        end
        vim.cmd = function(arg)
          cmd_calls[#cmd_calls + 1] = arg
        end
        vim.schedule = function(fn)
          scheduled[#scheduled + 1] = fn
        end

        -- 1. exit_active_mode must use :stopinsert (never feedkeys 'nx') in t, i, and R modes
        for _, m in ipairs { "t", "i", "ic", "R", "Rv" } do
          feedkeys_calls = {}
          cmd_calls = {}
          fake_mode = m
          navigation.exit_active_mode()
          assert.same({ "stopinsert" }, cmd_calls, "expected :stopinsert for mode " .. m)
          assert.same({}, feedkeys_calls, "must not call nvim_feedkeys in mode " .. m)
        end

        -- 2. Visual and Select modes still exit synchronously via <Esc> 'nx'
        for _, m in ipairs { "v", "V", "\22", "s", "S", "\19" } do
          feedkeys_calls = {}
          cmd_calls = {}
          fake_mode = m
          navigation.exit_active_mode()
          assert.same({}, cmd_calls)
          assert.equal(1, #feedkeys_calls)
          assert.equal("nx", feedkeys_calls[1].mode)
        end

        -- 3. focus_main_window preserves Terminal mode by default so term->term stays in terminal_enter()
        feedkeys_calls = {}
        cmd_calls = {}
        fake_mode = "t"
        navigation.focus_main_window()
        assert.same({}, cmd_calls)
        assert.same({}, feedkeys_calls)

        -- Explicit opt-in exits Terminal mode via :stopinsert
        navigation.focus_main_window { exit_terminal = true }
        assert.same({ "stopinsert" }, cmd_calls)
        assert.same({}, feedkeys_calls)

        -- Insert/Replace modes still exit on focus_main_window()
        cmd_calls = {}
        fake_mode = "i"
        navigation.focus_main_window()
        assert.same({ "stopinsert" }, cmd_calls)

        -- 4. run_after_mode_exit defers via vim.schedule after :stopinsert in t/i/R, and runs synchronously in n/v
        local ran = 0
        cmd_calls = {}
        scheduled = {}
        fake_mode = "t"
        navigation.run_after_mode_exit(function()
          ran = ran + 1
        end)
        assert.same({ "stopinsert" }, cmd_calls)
        assert.equal(0, ran)
        assert.equal(1, #scheduled)
        scheduled[1]()
        assert.equal(1, ran)

        cmd_calls = {}
        scheduled = {}
        fake_mode = "n"
        navigation.run_after_mode_exit(function()
          ran = ran + 1
        end)
        assert.same({}, cmd_calls)
        assert.equal(0, #scheduled)
        assert.equal(2, ran)

        -- 5. Closing an already-visible NvimTree from Terminal mode does not exit Terminal mode
        local tree_closed = false
        package.loaded["nvim-tree.view"] = {
          is_visible = function()
            return true
          end,
        }
        package.loaded["nvim-tree.api"] = {
          tree = {
            close = function()
              tree_closed = true
            end,
          },
        }
        cmd_calls = {}
        feedkeys_calls = {}
        scheduled = {}
        fake_mode = "t"
        navigation.toggle_explorer()
        assert.is_true(tree_closed)
        assert.same({}, cmd_calls)
        assert.same({}, feedkeys_calls)
        assert.equal(0, #scheduled)
      end)

      vim.api.nvim_get_mode = orig_get_mode
      vim.api.nvim_feedkeys = orig_feedkeys
      vim.cmd = orig_cmd
      vim.schedule = orig_schedule
      package.loaded["nvim-tree.view"] = orig_nt_view
      package.loaded["nvim-tree.api"] = orig_nt_api
      assert.is_true(ok, tostring(err))
    end)

    it("keeps terminal input intact (no Y->y$ or Space hijack) when switching between terminals in live terminal_enter()", function()
      local repo_root = vim.fn.getcwd()
      local script_file = vim.fn.tempname() .. ".lua"
      local script = string.format(
        [[
package.path = %q .. "/lua/?.lua;" .. %q .. "/lua/?/init.lua;" .. package.path
local navigation = require "lvim.core.navigation"
navigation.setup_mru()

vim.g.mapleader = " "
local space_hit = 0
vim.keymap.set("n", "<Space>", function()
  space_hit = space_hit + 1
end, { noremap = true, silent = true })

-- Mirror user BufEnter auto-startinsert on terminal buffers
vim.api.nvim_create_autocmd("BufEnter", {
  callback = function()
    if vim.bo.buftype == "terminal" and vim.api.nvim_win_get_config(0).relative == "" then
      vim.schedule(function()
        if vim.api.nvim_buf_is_valid(0) and vim.bo.buftype == "terminal" and vim.api.nvim_win_get_config(0).relative == "" then
          vim.cmd "startinsert"
        end
      end)
    end
  end,
})

local failures = {}
local function check(cond, msg)
  if not cond then
    failures[#failures + 1] = msg
  end
end

local function spawn_cat_term()
  local buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_set_current_buf(buf)
  if vim.fn.has "nvim-0.11" == 1 then
    vim.fn.jobstart({ "cat" }, { term = true })
  else
    vim.fn.termopen { "cat" }
  end
  return buf
end

local b1 = spawn_cat_term()
local b2 = spawn_cat_term()
local f1 = vim.api.nvim_create_buf(true, false)
vim.api.nvim_buf_set_lines(f1, 0, -1, false, { "f1_l1", "f1_l2" })
local f2 = vim.api.nvim_create_buf(true, false)
vim.api.nvim_buf_set_lines(f2, 0, -1, false, { "f2_l1", "f2_l2" })

-- Mirror <M-1>/<M-2>/<M-3>/<M-4> (focus_main_window + bufferline.go_to -> nvim_set_current_buf)
for idx, tb in ipairs { b1, b2, f1, f2 } do
  vim.keymap.set({ "n", "i", "t", "v" }, "<M-" .. idx .. ">", function()
    navigation.focus_main_window()
    vim.api.nvim_set_current_buf(tb)
  end, { noremap = true, silent = true })
end
vim.keymap.set({ "n", "i", "t", "x" }, "<C-Tab>", navigation.switch_recent_buffer, { noremap = true, silent = true })
vim.keymap.set({ "n", "i", "t", "x" }, "<C-S-Tab>", function()
  navigation.cycle_buffer "next"
end, { noremap = true, silent = true })
vim.keymap.set({ "n", "t" }, "<F6>", navigation.toggle_terminal_normal_mode, { noremap = true, silent = true })
vim.keymap.set({ "n", "t" }, "<F7>", navigation.open_leader_menu, { noremap = true, silent = true })
local float_buf, float_win
vim.keymap.set("t", "<F8>", function()
  navigation.run_after_mode_exit(function()
    float_buf = vim.api.nvim_create_buf(false, true)
    float_win = vim.api.nvim_open_win(float_buf, true, {
      relative = "editor",
      width = 20,
      height = 3,
      row = 1,
      col = 1,
    })
    vim.cmd "startinsert"
  end)
end, { noremap = true, silent = true })

vim.api.nvim_set_current_buf(b1)
vim.cmd "startinsert"

local steps = {}
steps[1] = function()
  check(vim.api.nvim_get_mode().mode == "t", "expected initial mode t, got " .. vim.api.nvim_get_mode().mode)
  vim.api.nvim_input "<M-2>You are ok"
  vim.defer_fn(steps[2], 120)
end
steps[2] = function()
  local l2 = vim.api.nvim_buf_get_lines(b2, 0, 2, false)[1]
  check(vim.api.nvim_get_current_buf() == b2, "expected b2 after <M-2>")
  check(vim.api.nvim_get_mode().mode == "t", "expected mode t after <M-2>, got " .. vim.api.nvim_get_mode().mode)
  check(space_hit == 0, "normal <Space> was hijacked on <M-2>: " .. space_hit)
  check(l2 == "You are ok", "expected verbatim 'You are ok' in b2, got " .. vim.inspect(l2))

  -- Same-tab <M-1> twice and MRU <C-Tab> back to b2
  vim.api.nvim_input "<M-1><M-1>Yes space<C-Tab> Too"
  vim.defer_fn(steps[3], 140)
end
steps[3] = function()
  local l1 = vim.api.nvim_buf_get_lines(b1, 0, 2, false)[1]
  local l2 = vim.api.nvim_buf_get_lines(b2, 0, 2, false)[1]
  check(vim.api.nvim_get_current_buf() == b2, "expected b2 after <C-Tab>")
  check(vim.api.nvim_get_mode().mode == "t", "expected mode t after <C-Tab>, got " .. vim.api.nvim_get_mode().mode)
  check(space_hit == 0, "normal <Space> was hijacked after <C-Tab>: " .. space_hit)
  check(l1 == "Yes space", "expected 'Yes space' in b1, got " .. vim.inspect(l1))
  check(l2 == "You are ok Too", "expected 'You are ok Too' in b2, got " .. vim.inspect(l2))

  -- Terminal -> File automatically unwinds terminal_enter() to Normal mode
  vim.api.nvim_input "<M-3>j"
  vim.defer_fn(steps[4], 120)
end
steps[4] = function()
  check(vim.api.nvim_get_current_buf() == f1, "expected f1 after <M-3>")
  check(vim.api.nvim_get_mode().mode == "n", "expected mode n on f1, got " .. vim.api.nvim_get_mode().mode)
  check(vim.api.nvim_win_get_cursor(0)[1] == 2, "expected j to move cursor to line 2 in f1")

  -- Insert mode -> focus_main_window + buffer switch cleanly unwinds insert_enter()
  vim.cmd "startinsert"
  vim.defer_fn(function()
    vim.api.nvim_input "<M-4>"
    vim.defer_fn(function()
      check(vim.api.nvim_get_current_buf() == f2, "expected f2 after <M-4> from Insert mode")
      check(vim.api.nvim_get_mode().mode == "n", "expected mode n on f2, got " .. vim.api.nvim_get_mode().mode)
      vim.api.nvim_input "j"
      vim.defer_fn(steps[5], 100)
    end, 100)
  end, 80)
end
steps[5] = function()
  check(vim.api.nvim_win_get_cursor(0)[1] == 2, "expected j to move cursor in f2 instead of inserting")
  check(vim.api.nvim_buf_get_lines(f2, 0, 1, false)[1] == "f2_l1", "f2 line1 must remain unmodified")

  -- Replace mode -> focus_main_window + buffer switch cleanly unwinds insert_enter()
  vim.api.nvim_input "R"
  vim.defer_fn(function()
    vim.api.nvim_input "<M-3>"
    vim.defer_fn(function()
      check(vim.api.nvim_get_current_buf() == f1, "expected f1 after <M-3> from Replace mode")
      check(vim.api.nvim_get_mode().mode == "n", "expected mode n after Replace exit, got " .. vim.api.nvim_get_mode().mode)
      vim.api.nvim_input "<M-1>"
      vim.defer_fn(steps[6], 100)
    end, 100)
  end, 80)
end
steps[6] = function()
  -- toggle_terminal_normal_mode exits cleanly to real nt (Y must not leak y$ to PTY)
  check(vim.api.nvim_get_mode().mode == "t", "expected mode t back on b1, got " .. vim.api.nvim_get_mode().mode)
  vim.api.nvim_input "<F6>"
  vim.defer_fn(function()
    check(vim.api.nvim_get_mode().mode == "nt", "expected mode nt after toggle, got " .. vim.api.nvim_get_mode().mode)
    vim.api.nvim_input "Y"
    vim.defer_fn(function()
      local l1 = vim.api.nvim_buf_get_lines(b1, 0, 2, false)[1]
      check(l1 == "Yes space", "Y in real nt must not leak y$, got " .. vim.inspect(l1))
      -- Toggle back to t and test open_leader_menu (<F7>)
      vim.api.nvim_input "<F6>"
      vim.defer_fn(function()
        vim.api.nvim_input "<F7>"
        vim.defer_fn(steps[7], 120)
      end, 100)
    end, 100)
  end, 100)
end
steps[7] = function()
  check(vim.api.nvim_get_mode().mode == "nt", "expected mode nt after open_leader_menu, got " .. vim.api.nvim_get_mode().mode)
  vim.api.nvim_input "Y"
  vim.defer_fn(function()
    local l1 = vim.api.nvim_buf_get_lines(b1, 0, 2, false)[1]
    check(l1 == "Yes space", "Y after open_leader_menu must not leak y$, got " .. vim.inspect(l1))

    -- run_after_mode_exit from t mode opens a Telescope-like float cleanly in Insert mode
    vim.cmd "startinsert"
    vim.defer_fn(function()
      vim.api.nvim_input "<F8>"
      vim.defer_fn(function()
        local fm = vim.api.nvim_get_mode().mode
        check(fm == "i", "expected float to open in Insert mode i, got " .. fm)
        vim.api.nvim_input "abc"
        vim.defer_fn(function()
          local fl = float_buf and vim.api.nvim_buf_get_lines(float_buf, 0, 1, false)[1] or nil
          check(fl == "abc", "expected 'abc' typed into float prompt, got " .. vim.inspect(fl))
          if float_win and vim.api.nvim_win_is_valid(float_win) then
            pcall(vim.api.nvim_win_close, float_win, true)
          end
          if #failures > 0 then
            io.stderr:write(table.concat(failures, "\n") .. "\n")
            vim.cmd "cq!"
          else
            vim.cmd "qa!"
          end
        end, 100)
      end, 100)
    end, 80)
  end, 100)
end

vim.defer_fn(steps[1], 100)
]],
        repo_root,
        repo_root
      )

      vim.fn.writefile(vim.split(script, "\n", { plain = true }), script_file)
      local res
      local ok, err = pcall(function()
        res = vim
          .system({ vim.v.progpath, "--headless", "--clean", "-u", "NONE", "-S", script_file }, {
            text = true,
            timeout = 10000,
          })
          :wait()
      end)
      vim.fn.delete(script_file)
      assert.is_true(ok, tostring(err))
      assert.equal(0, res.code, "live terminal_enter() regression failed:\n" .. (res.stderr or "") .. (res.stdout or ""))
    end)
  end)

  describe("floating window libvterm guard and LazyGit transition stability", function()
    it("loads bufferline on VimEnter and uses exact dynamic full-screen float geometry for LazyGit", function()
      local plugins = require "lvim.plugins"
      local bufferline_spec = nil
      for _, spec in ipairs(plugins) do
        if type(spec) == "table" and spec[1] == "akinsho/bufferline.nvim" then
          bufferline_spec = spec
          break
        end
      end
      assert.is_not_nil(bufferline_spec)
      assert.equal("VimEnter", bufferline_spec.event)

      local orig_executable = vim.fn.executable
      local orig_toggleterm = package.loaded["toggleterm.terminal"]
      local captured_spec = nil
      local lg_buf = track_buf(vim.api.nvim_create_buf(false, true))

      local ok, err = pcall(function()
        vim.fn.executable = function(bin)
          if bin == "lazygit" then
            return 1
          end
          return orig_executable(bin)
        end

        package.loaded["toggleterm.terminal"] = {
          get = function()
            return nil
          end,
          Terminal = {
            new = function(_, spec)
              captured_spec = spec
              return {
                bufnr = lg_buf,
                window = nil,
                _open = false,
                on_exit = spec.on_exit,
                is_open = function(self)
                  return self._open
                end,
                toggle = function(self)
                  self._open = not self._open
                end,
                shutdown = function(self)
                  self._open = false
                end,
              }
            end,
          },
        }

        terminal.lazygit_toggle { use_root = true }
        assert.is_not_nil(captured_spec)
        assert.equal("none", captured_spec.float_opts.border)
        assert.equal(0, captured_spec.float_opts.row)
        assert.equal(0, captured_spec.float_opts.col)
        assert.is_function(captured_spec.float_opts.width)
        assert.is_function(captured_spec.float_opts.height)
        assert.equal(vim.o.columns, captured_spec.float_opts.width())
        assert.equal(vim.o.lines, captured_spec.float_opts.height())

        -- Clean up lazygit_state
        terminal.lazygit_toggle { use_root = true }
        if captured_spec.on_exit then
          captured_spec.on_exit()
        end
      end)

      vim.fn.executable = orig_executable
      package.loaded["toggleterm.terminal"] = orig_toggleterm
      assert.is_true(ok, tostring(err))
    end)

    it("prevents full-screen and wider floats from shifting underlying terminal libvterm cursor", function()
      compat.setup()
      local open_win_ref = vim.api.nvim_open_win
      compat.setup()
      assert.equal(open_win_ref, vim.api.nvim_open_win)

      if vim.fn.executable "python3" ~= 1 then
        return
      end

      local repo_root = vim.fn.getcwd()
      local py_script = string.format(
        [[
import os, pty, select, subprocess, tempfile, time, fcntl, termios, struct, shutil

tmp = tempfile.mkdtemp(prefix="lvim_compat_float_spec_")
tui = os.path.join(tmp, "tui.py")
with open(tui, "w") as f:
    f.write('''#!/usr/bin/env python3
import os, sys, fcntl, termios, struct
r, c, _, _ = struct.unpack("HHHH", fcntl.ioctl(1, termios.TIOCGWINSZ, b"\\x00"*8))
for i in range(1, 45):
    sys.stdout.write(f"  * output line {i}\\r\\n")
def draw(mode_str, text, status, first=False):
    if not first:
        sys.stdout.write("\\x1b[1A\\r")
    sys.stdout.write("─" * c + "\\r\\n")
    sys.stdout.write(f"> {text}\\x1b[K\\r\\n")
    sys.stdout.write("─" * c + "\\r\\n")
    sys.stdout.write(f"-- {mode_str} -- | {status}\\x1b[K")
    sys.stdout.write(f"\\x1b[2A\\r\\x1b[{2 + len(text)}C")
    sys.stdout.flush()
draw("NORMAL", "", "t=0", first=True)
old = termios.tcgetattr(0)
try:
    m = termios.tcgetattr(0)
    m[3] &= ~(termios.ECHO | termios.ICANON)
    termios.tcsetattr(0, termios.TCSANOW, m)
    while True:
        ch = os.read(0, 64)
        if not ch: break
        if ch == b"g":
            draw("INSERT", "Great now ", "t=285", first=False)
finally:
    termios.tcsetattr(0, termios.TCSANOW, old)
''')
os.chmod(tui, 0o755)

def run_case(name, extra_setup):
    master, slave = pty.openpty()
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 120, 0, 0))
    out_log = os.path.join(tmp, f"{name}.log")
    driver = os.path.join(tmp, f"{name}.lua")
    with open(driver, "w") as f:
        f.write(f'''
package.path = %q .. "/lua/?.lua;" .. %q .. "/lua/?/init.lua;" .. package.path
require("lvim.compat").setup()
vim.o.laststatus = 3
vim.o.showtabline = 2
vim.o.showmode = false
local out = io.open({out_log!r}, "w")
vim.defer_fn(function()
  {extra_setup}
  local b = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_set_current_buf(b)
  local w = vim.api.nvim_get_current_win()
  vim.fn.jobstart({{ {tui!r} }}, {{ term = true }})
  vim.cmd("startinsert")
  vim.defer_fn(function()
    local c0 = vim.api.nvim_win_get_cursor(w)
    vim.cmd("stopinsert")
    vim.defer_fn(function()
      local fb = vim.api.nvim_create_buf(false, true)
      local fw = vim.api.nvim_open_win(fb, true, {{
        relative = "editor", width = 120, height = 30, row = 0, col = 0, border = "none", zindex = 200
      }})
      vim.defer_fn(function()
        local fwh, fww = vim.api.nvim_win_get_height(fw), vim.api.nvim_win_get_width(fw)
        vim.api.nvim_win_close(fw, true)
        vim.defer_fn(function()
          vim.cmd("startinsert")
          vim.defer_fn(function()
            local c1 = vim.api.nvim_win_get_cursor(w)
            vim.api.nvim_input("g")
            vim.defer_fn(function()
              local bot = vim.api.nvim_buf_get_lines(b, -6, -1, false)
              out:write(string.format("fw=%%dx%%d|c0=%%d,%%d|c1=%%d,%%d|b1=%%s|b3=%%s|b5=%%s\\n",
                fwh, fww, c0[1], c0[2], c1[1], c1[2], bot[1] or "", bot[3] or "", bot[5] or ""))
              out:close()
              vim.cmd("qa!")
            end, 150)
          end, 120)
        end, 120)
      end, 120)
    end, 120)
  end, 300)
end, 120)
''')
    env = os.environ.copy()
    env["TERM"] = "xterm-256color"
    p = subprocess.Popen([%q, "--clean", "-S", driver], cwd=tmp, stdin=slave, stdout=slave, stderr=slave, env=env, close_fds=True)
    os.close(slave)
    t0 = time.time()
    while p.poll() is None and time.time() - t0 < 8:
        r, _, _ = select.select([master], [], [], 0.1)
        if r:
            try: os.read(master, 4096)
            except OSError: break
    if p.poll() is None: p.kill()
    os.close(master)
    res = open(out_log, errors="replace").read().strip() if os.path.exists(out_log) else ""
    expected = "fw=30x120|c0=46,2|c1=46,2|b1=  * output line 44|b3=> Great now |b5=-- INSERT -- | t=285"
    if res != expected:
        raise AssertionError(f"{name}: expected {expected!r}, got {res!r}")

try:
    run_case("single_fullscreen", "")
    run_case("vsplit_winbar_fullscreen", 'vim.cmd("vsplit"); vim.wo.winbar = " split "')
finally:
    shutil.rmtree(tmp, ignore_errors=True)
]],
        repo_root,
        repo_root,
        vim.v.progpath
      )

      local res = vim
        .system({ "python3", "-c", py_script }, {
          text = true,
          timeout = 15000,
        })
        :wait()
      assert.equal(0, res.code, "float libvterm guard PTY test failed:\n" .. (res.stderr or "") .. (res.stdout or ""))
    end)

    it("preserves Terminal-Normal view mode and scroll position across file, active-terminal, and float switches without SIGWINCH on 1000+ lines", function()
      local repo_root = vim.fn.getcwd()
      local script_file = vim.fn.tempname() .. ".lua"
      local script = string.format(
        [[
package.path = %q .. "/lua/?.lua;" .. %q .. "/lua/?/init.lua;" .. package.path
_G.lvim = { builtin = {} }
local terminal = require "lvim.core.terminal"
local navigation = require "lvim.core.navigation"
terminal.config()
navigation.setup_mru()

vim.o.number = true
vim.o.numberwidth = 4
vim.o.signcolumn = "yes"
vim.o.scrolloff = 8

local failures = {}
local function check(cond, msg)
  if not cond then
    failures[#failures + 1] = msg
  end
end

local winch_file = vim.fn.tempname()
local t1 = vim.api.nvim_create_buf(true, false)
vim.api.nvim_set_current_buf(t1)
terminal.apply_terminal_win_opts(0, t1, { force_terminal = true })
vim.fn.jobstart({
  "bash",
  "-c",
  string.format("trap 'echo WINCH >> %%s' WINCH; seq 1 1200; exec cat", winch_file),
}, { term = true })

local t2 = vim.api.nvim_create_buf(true, false)
vim.api.nvim_set_current_buf(t2)
terminal.apply_terminal_win_opts(0, t2, { force_terminal = true })
vim.fn.jobstart({ "cat" }, { term = true })

local f1 = vim.api.nvim_create_buf(true, false)
vim.api.nvim_buf_set_lines(f1, 0, -1, false, { "file line 1", "file line 2" })

for idx, tb in ipairs { t1, t2, f1 } do
  vim.keymap.set({ "n", "t" }, "<M-" .. idx .. ">", function()
    navigation.focus_main_window()
    vim.api.nvim_set_current_buf(tb)
  end, { noremap = true, silent = true })
end
vim.keymap.set("t", "<C-n>", "<C-\\><C-n>", { noremap = true, silent = true })
vim.keymap.set("n", "<C-n>", "<cmd>startinsert<CR>", { noremap = true, silent = true })

vim.api.nvim_set_current_buf(t1)

local steps = {}
steps[1] = function()
  check(vim.api.nvim_get_mode().mode == "t", "t1 should start in mode t, got " .. vim.api.nvim_get_mode().mode)
  check(vim.wo.number == true and vim.wo.numberwidth == 6 and vim.wo.relativenumber == false, "t1 must have fixed 6-col absolute numbers")
  check(vim.api.nvim_buf_line_count(t1) >= 1200, "t1 should accumulate 1200+ lines, got " .. vim.api.nvim_buf_line_count(t1))

  -- Enter view mode via <C-n> and scroll near the top
  vim.api.nvim_input "<C-n>"
  vim.defer_fn(steps[2], 120)
end
steps[2] = function()
  check(vim.api.nvim_get_mode().mode == "nt", "expected nt after <C-n>, got " .. vim.api.nvim_get_mode().mode)
  check(terminal.is_terminal_view_mode(t1), "t1 should be marked in view mode")
  vim.fn.winrestview { lnum = 25, col = 0, topline = 15 }

  -- 1. Switch t1 (nt) -> file -> t1: must stay in nt at lnum=25, topline=15
  vim.api.nvim_input "<M-3>"
  vim.defer_fn(function()
    check(vim.api.nvim_get_current_buf() == f1, "expected f1")
    check(vim.wo.numberwidth == 4 and vim.wo.signcolumn == "yes", "file window options should stay intact")
    vim.api.nvim_input "<M-1>"
    vim.defer_fn(steps[3], 120)
  end, 100)
end
steps[3] = function()
  local v = vim.fn.winsaveview()
  check(vim.api.nvim_get_mode().mode == "nt", "expected nt after file->t1, got " .. vim.api.nvim_get_mode().mode)
  check(v.lnum == 25 and v.topline == 15, string.format("expected lnum=25,top=15 after file->t1, got %%d,%%d", v.lnum, v.topline))

  -- 2. Switch t1 (nt) -> t2 (enters typing mode t!) -> type "You ok" -> switch BACK to t1!
  vim.api.nvim_input "<M-2>"
  vim.defer_fn(function()
    check(vim.api.nvim_get_current_buf() == t2, "expected t2")
    check(vim.api.nvim_get_mode().mode == "t", "expected t2 to enter t mode, got " .. vim.api.nvim_get_mode().mode)
    vim.api.nvim_input "You ok"
    vim.defer_fn(function()
      vim.api.nvim_input "<M-1>"
      vim.defer_fn(steps[4], 140)
    end, 100)
  end, 120)
end
steps[4] = function()
  local v = vim.fn.winsaveview()
  check(vim.api.nvim_get_current_buf() == t1, "expected t1 after t2->t1")
  check(vim.api.nvim_get_mode().mode == "nt", "expected clean nt after t2(t)->t1(view), got " .. vim.api.nvim_get_mode().mode)
  check(v.lnum == 25 and v.topline == 15, string.format("expected lnum=25,top=15 after t2(t)->t1, got %%d,%%d", v.lnum, v.topline))

  -- Verify clean nt (pressing Y must not leak y$ to t1!) and t2 got verbatim "You ok"
  vim.api.nvim_input "Y"
  vim.defer_fn(function()
    local t2_line = vim.api.nvim_buf_get_lines(t2, 0, 1, false)[1]
    local t1_tail = vim.api.nvim_buf_get_lines(t1, -2, -1, false)[1] or ""
    check(t2_line == "You ok", "expected verbatim 'You ok' in t2, got " .. vim.inspect(t2_line))
    check(not t1_tail:find("y$", 1, true), "Y in nt leaked y$ into t1: " .. vim.inspect(t1_tail))

    -- 3. Re-enter typing mode via <C-n> -> switch to file -> back to t1: must auto-resume t mode at bottom
    vim.api.nvim_input "<C-n>"
    vim.defer_fn(function()
      check(vim.api.nvim_get_mode().mode == "t", "expected t after re-entering via <C-n>")
      check(not terminal.is_terminal_view_mode(t1), "view mode should clear on TermEnter")
      vim.api.nvim_input "<M-3>"
      vim.defer_fn(function()
        vim.api.nvim_input "<M-1>"
        vim.defer_fn(steps[5], 120)
      end, 100)
    end, 100)
  end, 100)
end
steps[5] = function()
  check(vim.api.nvim_get_mode().mode == "t", "expected auto-resume t after leaving t1 in t mode, got " .. vim.api.nvim_get_mode().mode)
  check(vim.fn.line "." >= 1200, "expected cursor at bottom after resuming t mode, got " .. vim.fn.line ".")
  local winches = vim.fn.filereadable(winch_file) == 1 and vim.fn.readfile(winch_file) or {}
  vim.fn.delete(winch_file)
  check(#winches == 0, "expected zero SIGWINCH across 1200 lines & view-mode toggles, got " .. #winches)
  if #failures > 0 then
    io.stderr:write(table.concat(failures, "\n") .. "\n")
    vim.cmd "cq!"
  else
    vim.cmd "qa!"
  end
end

vim.defer_fn(steps[1], 300)
]],
        repo_root,
        repo_root
      )

      vim.fn.writefile(vim.split(script, "\n", { plain = true }), script_file)
      local res
      local ok, err = pcall(function()
        res = vim
          .system({ vim.v.progpath, "--headless", "--clean", "-u", "NONE", "-S", script_file }, {
            text = true,
            timeout = 10000,
          })
          :wait()
      end)
      vim.fn.delete(script_file)
      assert.is_true(ok, tostring(err))
      assert.equal(0, res.code, "terminal view-mode scroll regression failed:\n" .. (res.stderr or "") .. (res.stdout or ""))
    end)
  end)
end)
