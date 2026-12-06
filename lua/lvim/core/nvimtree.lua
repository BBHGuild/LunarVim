local M = {}
local Log = require "lvim.core.log"
local uv = vim.uv or vim.loop

local function normalize_dir(path)
  if type(path) ~= "string" or path == "" then
    return nil
  end
  local clean = path
  if clean ~= "/" and not clean:match "^%a:[/\\]$" then
    clean = clean:gsub("[/\\]+$", "")
  end
  return clean
end

local function raw_is_strict_subpath(child, parent)
  if child == parent then
    return false
  end
  if parent == "/" or parent:match "^%a:[/\\]$" then
    return child:sub(1, #parent) == parent
  end
  return child:sub(1, #parent + 1) == parent .. "/"
end

local function resolve_pair_realpath(a, b)
  if not (uv and uv.fs_realpath) then
    return nil, nil
  end
  local ra = normalize_dir(uv.fs_realpath(a))
  local rb = normalize_dir(uv.fs_realpath(b))
  if ra and rb then
    return ra, rb
  end
  return nil, nil
end

local function is_strict_subpath(child, parent)
  local c = normalize_dir(child)
  local p = normalize_dir(parent)
  if not c or not p then
    return false
  end
  if raw_is_strict_subpath(c, p) then
    return true
  end
  local rc, rp = resolve_pair_realpath(c, p)
  return rc ~= nil and raw_is_strict_subpath(rc, rp)
end

local function is_same_or_subpath(child, parent)
  local c = normalize_dir(child)
  local p = normalize_dir(parent)
  if not c or not p then
    return false
  end
  if c == p or raw_is_strict_subpath(c, p) then
    return true
  end
  local rc, rp = resolve_pair_realpath(c, p)
  return rc ~= nil and (rc == rp or raw_is_strict_subpath(rc, rp))
end

---Resolve the desired explorer root when update_focused_file updates root for `path`.
---Never widens an explorer root that already contains the focused file (e.g. a 0x
---workspace directory, submodule, or manually focused subdirectory inside a larger cwd).
---@param path string
---@param current_root string
---@param bufnr? integer
---@param vim_cwd? string
---@return string?
function M.resolve_focused_root(path, current_root, bufnr, vim_cwd)
  if type(path) ~= "string" or path == "" then
    return nil
  end
  local abs_path = normalize_dir(vim.fn.fnamemodify(path, ":p"))
  local norm_root = normalize_dir(current_root)
  if not abs_path or not norm_root then
    return nil
  end
  if is_same_or_subpath(abs_path, norm_root) then
    return norm_root
  end

  local terminal = require "lvim.core.terminal"
  local resolved = nil
  if type(bufnr) == "number" and vim.api.nvim_buf_is_valid(bufnr) then
    local buf_path = normalize_dir(vim.fn.fnamemodify(vim.api.nvim_buf_get_name(bufnr), ":p"))
    if buf_path == abs_path then
      resolved = normalize_dir(terminal.resolve_project_root(bufnr))
    end
  end
  if not resolved then
    local file_dir = normalize_dir(vim.fn.fnamemodify(abs_path, ":h"))
    if file_dir then
      resolved = normalize_dir(terminal.resolve_project_root_for_dir(file_dir))
    end
  end
  if resolved and is_same_or_subpath(abs_path, resolved) and vim.fn.isdirectory(resolved) == 1 then
    return resolved
  end

  local norm_vim_cwd = normalize_dir(vim_cwd or vim.fn.getcwd())
  if norm_vim_cwd and is_same_or_subpath(abs_path, norm_vim_cwd) then
    return norm_vim_cwd
  end
  return nil
end

---Resolve the desired explorer root when Neovim's global/tab cwd changes.
---Preserves a narrower active explorer root when cwd widens to an enclosing ancestor
---while the current buffer stays inside that subtree (e.g. project.nvim -> repo root).
---@param new_cwd string
---@param current_root? string
---@param bufnr? integer
---@return string?
function M.resolve_sync_root(new_cwd, current_root, bufnr)
  local norm_cwd = normalize_dir(new_cwd)
  if not norm_cwd then
    return nil
  end
  local norm_root = normalize_dir(current_root)
  local terminal = require "lvim.core.terminal"
  local resolved = normalize_dir(terminal.resolve_project_root(bufnr))

  if norm_root and is_strict_subpath(norm_root, norm_cwd) then
    local ctx_dir = normalize_dir(terminal.resolve_context_dir(bufnr))
    if
      (ctx_dir and is_same_or_subpath(ctx_dir, norm_root))
      or (resolved and is_same_or_subpath(resolved, norm_root))
    then
      return norm_root
    end
  end

  if resolved and is_strict_subpath(resolved, norm_cwd) and vim.fn.isdirectory(resolved) == 1 then
    return resolved
  end

  return norm_cwd
end

function M.config()
  lvim.builtin.nvimtree = {
    active = true,
    on_config_done = nil,
    setup = {
      experimental = {},
      auto_reload_on_write = false,
      disable_netrw = false,
      hijack_cursor = false,
      hijack_netrw = true,
      hijack_unnamed_buffer_when_opening = false,
      sort = {
        sorter = "name",
        folders_first = true,
        files_first = false,
      },
      root_dirs = {},
      prefer_startup_root = false,
      sync_root_with_cwd = true,
      reload_on_bufenter = false,
      respect_buf_cwd = false,
      on_attach = "default",
      select_prompts = false,
      view = {
        centralize_selection = true,
        width = 30,
        height = 15,
        cursorline = true,
        debounce_delay = 15,
        side = "bottom",
        preserve_window_proportions = true,
        number = false,
        relativenumber = false,
        signcolumn = "yes",
        float = {
          enable = false,
          quit_on_focus_loss = true,
          open_win_config = {
            relative = "editor",
            border = "rounded",
            width = 30,
            height = 30,
            row = 1,
            col = 1,
          },
        },
      },
      renderer = {
        add_trailing = false,
        group_empty = false,
        highlight_git = "name",
        highlight_opened_files = "none",
        root_folder_label = ":t",
        full_name = false,
        indent_width = 2,
        special_files = { "Cargo.toml", "Makefile", "README.md", "readme.md" },
        symlink_destination = true,
        highlight_diagnostics = "none",
        highlight_modified = "none",
        highlight_bookmarks = "none",
        highlight_clipboard = "name",
        indent_markers = {
          enable = false,
          inline_arrows = true,
          icons = {
            corner = "└",
            edge = "│",
            item = "│",
            bottom = "─",
            none = " ",
          },
        },
        icons = {
          web_devicons = {
            file = {
              enable = lvim.use_icons,
              color = lvim.use_icons,
            },
            folder = {
              enable = false,
              color = lvim.use_icons,
            },
          },
          git_placement = "before",
          padding = " ",
          symlink_arrow = " ➛ ",
          modified_placement = "after",
          diagnostics_placement = "signcolumn",
          bookmarks_placement = "signcolumn",
          show = {
            file = lvim.use_icons,
            folder = lvim.use_icons,
            folder_arrow = lvim.use_icons,
            git = lvim.use_icons,
            modified = lvim.use_icons,
            diagnostics = lvim.use_icons,
            bookmarks = lvim.use_icons,
          },
          glyphs = {
            default = lvim.icons.ui.Text,
            symlink = lvim.icons.ui.FileSymlink,
            bookmark = lvim.icons.ui.BookMark,
            modified = lvim.icons.ui.Circle,
            folder = {
              arrow_closed = lvim.icons.ui.TriangleShortArrowRight,
              arrow_open = lvim.icons.ui.TriangleShortArrowDown,
              default = lvim.icons.ui.Folder,
              open = lvim.icons.ui.FolderOpen,
              empty = lvim.icons.ui.EmptyFolder,
              empty_open = lvim.icons.ui.EmptyFolderOpen,
              symlink = lvim.icons.ui.FolderSymlink,
              symlink_open = lvim.icons.ui.FolderOpen,
            },
            git = {
              unstaged = lvim.icons.git.FileUnstaged,
              staged = lvim.icons.git.FileStaged,
              unmerged = lvim.icons.git.FileUnmerged,
              renamed = lvim.icons.git.FileRenamed,
              untracked = lvim.icons.git.FileUntracked,
              deleted = lvim.icons.git.FileDeleted,
              ignored = lvim.icons.git.FileIgnored,
            },
          },
        },
      },
      hijack_directories = {
        enable = false,
        auto_open = true,
      },
      update_focused_file = {
        enable = true,
        update_root = {
          enable = true,
          ignore_list = {},
        },
        exclude = false,
      },
      diagnostics = {
        enable = lvim.use_icons,
        show_on_dirs = false,
        show_on_open_dirs = true,
        debounce_delay = 50,
        severity = {
          min = vim.diagnostic.severity.HINT,
          max = vim.diagnostic.severity.ERROR,
        },
        icons = {
          hint = lvim.icons.diagnostics.BoldHint,
          info = lvim.icons.diagnostics.BoldInformation,
          warning = lvim.icons.diagnostics.BoldWarning,
          error = lvim.icons.diagnostics.BoldError,
        },
      },
      filters = {
        enable = true,
        dotfiles = false,
        git_clean = false,
        git_ignored = false,
        no_bookmark = false,
        no_buffer = false,
        custom = { "node_modules", "\\.cache" },
        exclude = {},
      },
      filesystem_watchers = {
        enable = true,
        debounce_delay = 50,
        ignore_dirs = {},
      },
      git = {
        enable = true,
        show_on_dirs = true,
        show_on_open_dirs = true,
        disable_for_dirs = {},
        timeout = 2000,
        cygwin_support = false,
      },
      actions = {
        use_system_clipboard = true,
        change_dir = {
          enable = true,
          global = false,
          restrict_above_cwd = false,
        },
        expand_all = {
          max_folder_discovery = 300,
          exclude = {},
        },
        file_popup = {
          open_win_config = {
            col = 1,
            row = 1,
            relative = "cursor",
            border = "shadow",
            style = "minimal",
          },
        },
        open_file = {
          quit_on_open = false,
          eject = true,
          resize_window = false,
          window_picker = {
            enable = true,
            picker = "default",
            chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890",
            exclude = {
              filetype = { "notify", "lazy", "qf", "diff", "fugitive", "fugitiveblame" },
              buftype = { "nofile", "terminal", "help" },
            },
          },
        },
        remove_file = {
          close_window = true,
        },
      },
      trash = {
        cmd = "gio trash",
      },
      live_filter = {
        prefix = "[FILTER]: ",
        always_show_folders = true,
      },
      tab = {
        sync = {
          open = false,
          close = false,
          ignore = {},
        },
      },
      notify = {
        threshold = vim.log.levels.INFO,
        absolute_path = true,
      },
      ui = {
        confirm = {
          remove = true,
          trash = true,
          default_yes = false,
        },
      },
      modified = {
        enable = false,
        show_on_dirs = true,
        show_on_open_dirs = true,
      },
      help = {
        sort_by = "key",
      },
      log = {
        enable = false,
        truncate = false,
        types = {
          all = false,
          config = false,
          copy_paste = false,
          dev = false,
          diagnostics = false,
          git = false,
          profile = false,
          watcher = false,
        },
      },
      system_open = {
        cmd = nil,
        args = {},
      },
    },
  }
end

function M.start_telescope(telescope_mode)
  local ok_api, api = pcall(require, "nvim-tree.api")
  if not ok_api then
    return
  end
  local node = api.tree.get_node_under_cursor()
  if not node then
    return
  end
  local abspath = node.link_to or node.absolute_path
  if not abspath or abspath == "" then
    return
  end
  local is_folder = node.type == "directory" or node.open ~= nil
  local basedir = is_folder and abspath or vim.fn.fnamemodify(abspath, ":h")
  local ok_tel, builtin = pcall(require, "telescope.builtin")
  if ok_tel and builtin[telescope_mode] then
    builtin[telescope_mode] {
      cwd = basedir,
    }
  end
end

local function on_attach(bufnr)
  local api = require "nvim-tree.api"

  local function telescope_find_files(_)
    M.start_telescope "find_files"
  end

  local function telescope_live_grep(_)
    M.start_telescope "live_grep"
  end

  local function opts(desc)
    return { desc = "nvim-tree: " .. desc, buffer = bufnr, noremap = true, silent = true, nowait = true }
  end

  api.config.mappings.default_on_attach(bufnr)
  pcall(vim.keymap.del, "n", "<C-e>", { buffer = bufnr })
  pcall(vim.keymap.del, "n", "<C-t>", { buffer = bufnr })

  local useful_keys = {
    ["l"] = { api.node.open.edit, opts "Open" },
    ["o"] = { api.node.open.edit, opts "Open" },
    ["<CR>"] = { api.node.open.edit, opts "Open" },
    ["v"] = { api.node.open.vertical, opts "Open: Vertical Split" },
    ["h"] = { api.node.navigate.parent_close, opts "Close Directory" },
    ["C"] = { api.tree.change_root_to_node, opts "CD" },
    ["gtg"] = { telescope_live_grep, opts "Telescope Live Grep" },
    ["gtf"] = { telescope_find_files, opts "Telescope Find File" },
  }

  require("lvim.keymappings").load_mode("n", useful_keys)
end

local function resolve_height(size, fallback)
  if type(size) == "number" then
    return size
  elseif type(size) == "function" then
    return size()
  elseif type(size) == "string" then
    local trimmed = vim.trim(size)
    local first_char = trimmed:sub(1, 1)
    if trimmed:sub(-1) == "%" then
      local pct = tonumber(trimmed:sub(1, -2))
      if pct then
        return math.floor(vim.o.lines * (pct / 100))
      end
    end
    local num = tonumber(trimmed)
    if num then
      if first_char == "+" or first_char == "-" then
        return fallback + num
      end
      return num
    end
  end
  return fallback
end

local function clamp_height(height)
  local max_height = math.max(3, vim.o.lines - vim.o.cmdheight - 4)
  return math.max(3, math.min(math.floor(height), max_height))
end

local function is_bottom_window(win)
  if not win or not vim.api.nvim_win_is_valid(win) then
    return false
  end
  if vim.api.nvim_win_get_config(win).relative ~= "" then
    return false
  end
  local width = vim.api.nvim_win_get_width(win)
  local row = vim.api.nvim_win_get_position(win)[1]
  return width >= vim.o.columns - 2 and row >= 2
end

local function close_bottom_trouble()
  local bottom_wins = {}
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if is_bottom_window(win) then
      local buf = vim.api.nvim_win_get_buf(win)
      if vim.bo[buf].filetype == "trouble" then
        bottom_wins[#bottom_wins + 1] = win
      end
    end
  end
  if #bottom_wins == 0 then
    return
  end
  local ok_trouble, trouble = pcall(require, "trouble")
  for _, win in ipairs(bottom_wins) do
    if vim.api.nvim_win_is_valid(win) then
      if ok_trouble and trouble.close then
        pcall(vim.api.nvim_win_call, win, function()
          trouble.close()
        end)
      end
      if vim.api.nvim_win_is_valid(win) and #vim.api.nvim_tabpage_list_wins(0) > 1 then
        pcall(vim.api.nvim_win_close, win, true)
      end
    end
  end
end

function M.setup()
  local status_ok, nvim_tree = pcall(require, "nvim-tree")

  if not status_ok then
    Log:error "Failed to load nvim-tree"
    return
  end

  -- Apply project-integration defaults without overriding explicit user settings
  if lvim.builtin.project.active then
    local nt_setup = lvim.builtin.nvimtree.setup
    if nt_setup.respect_buf_cwd == nil then
      nt_setup.respect_buf_cwd = false
    end
    if nt_setup.sync_root_with_cwd == nil then
      nt_setup.sync_root_with_cwd = true
    end
    nt_setup.update_focused_file = nt_setup.update_focused_file or {}
    if nt_setup.update_focused_file.enable == nil then
      nt_setup.update_focused_file.enable = true
    end
    if type(nt_setup.update_focused_file.update_root) ~= "table" then
      local prev = nt_setup.update_focused_file.update_root
      nt_setup.update_focused_file.update_root = {
        enable = prev == nil and true or prev,
        ignore_list = {},
      }
    elseif nt_setup.update_focused_file.update_root.enable == nil then
      nt_setup.update_focused_file.update_root.enable = true
    end
  end

  -- Add useful keymaps
  if lvim.builtin.nvimtree.setup.on_attach == "default" then
    lvim.builtin.nvimtree.setup.on_attach = on_attach
  end

  local configured_side = lvim.builtin.nvimtree.setup.view and lvim.builtin.nvimtree.setup.view.side or "left"
  local is_bottom = configured_side == "bottom"
  local configured_height = lvim.builtin.nvimtree.setup.view and lvim.builtin.nvimtree.setup.view.height or 15

  local setup_opts = vim.deepcopy(lvim.builtin.nvimtree.setup)
  if setup_opts.view then
    if is_bottom then
      setup_opts.view.side = "left"
    end
    setup_opts.view.height = nil
  end

  nvim_tree.setup(setup_opts)

  local ok_root_patch, root_patch_err = pcall(function()
    local core = require "nvim-tree.core"
    local actions = require "nvim-tree.actions"
    local ok_utils, nt_utils = pcall(require, "nvim-tree.utils")

    nvim_tree._lvim_orig = nvim_tree._lvim_orig
      or {
        change_root = nvim_tree.change_root,
      }
    local orig_change_root = nvim_tree._lvim_orig.change_root
    if type(orig_change_root) == "function" then
      nvim_tree.change_root = function(path, bufnr)
        if type(path) ~= "string" or path == "" or vim.fn.filereadable(path) == 0 then
          return
        end
        local nt_cfg = type(nvim_tree.get_config) == "function" and nvim_tree.get_config() or setup_opts
        local ignore_list = nt_cfg
          and nt_cfg.update_focused_file
          and type(nt_cfg.update_focused_file.update_root) == "table"
          and nt_cfg.update_focused_file.update_root.ignore_list
          or {}
        if type(bufnr) == "number" and vim.api.nvim_buf_is_valid(bufnr) then
          local ft = vim.bo[bufnr].filetype or ""
          local str_find = (ok_utils and nt_utils and nt_utils.str_find)
            or function(haystack, needle)
              return string.find(haystack, needle, 1, true) ~= nil
            end
          for _, value in pairs(ignore_list) do
            if str_find(path, value) or str_find(ft, value) then
              return
            end
          end
        end

        local current_root = normalize_dir(core.get_cwd and core.get_cwd() or nil)
        if not current_root then
          return
        end
        local target_root = M.resolve_focused_root(path, current_root, bufnr)
        if target_root then
          if target_root ~= current_root and actions and actions.root and actions.root.change_dir then
            actions.root.change_dir.fn(target_root)
          end
          return
        end
        return orig_change_root(path, bufnr)
      end
    end

    pcall(vim.api.nvim_clear_autocmds, { group = "NvimTree", event = "DirChanged" })
    local dir_sync_group = vim.api.nvim_create_augroup("LvimNvimTreeDirSync", { clear = true })
    local effective_cfg = type(nvim_tree.get_config) == "function" and nvim_tree.get_config() or nil
    local sync_enabled = effective_cfg and effective_cfg.sync_root_with_cwd
    if sync_enabled == nil then
      sync_enabled = setup_opts.sync_root_with_cwd
    end
    if sync_enabled then
      vim.api.nvim_create_autocmd("DirChanged", {
        group = dir_sync_group,
        callback = function()
          local event = vim.v.event or {}
          if event.scope == "window" or event.changed_window then
            return
          end
          local new_cwd = normalize_dir(event.cwd or (uv and uv.cwd and uv.cwd()) or vim.fn.getcwd())
          if not new_cwd then
            return
          end
          local current_root = normalize_dir(core.get_cwd and core.get_cwd() or nil)
          if not current_root then
            return
          end
          local target = M.resolve_sync_root(new_cwd, current_root, vim.api.nvim_get_current_buf())
          if target and target ~= current_root and type(nvim_tree.change_dir) == "function" then
            nvim_tree.change_dir(target)
          end
        end,
      })
    end
  end)

  if not ok_root_patch then
    Log:warn("Failed to configure nvim-tree root preservation: " .. tostring(root_patch_err))
  end

  local ok_patch, patch_err = pcall(function()
    local events = require "nvim-tree.events"
    local view = require "nvim-tree.view"

    view._lvim_orig = view._lvim_orig
      or {
        open = view.open,
        reposition_window = view.reposition_window,
        resize = view.resize,
        winfixwidth = view.View.winopts.winfixwidth,
        winfixheight = view.View.winopts.winfixheight,
      }
    local orig = view._lvim_orig

    local group = vim.api.nvim_create_augroup("LvimNvimTreeBottomResize", { clear = true })

    if is_bottom then
      view.View.height = configured_height
      view.View.winopts.winfixwidth = false
      view.View.winopts.winfixheight = true

      view.open = function(options)
        close_bottom_trouble()
        return orig.open(options)
      end

      view.reposition_window = function()
        vim.cmd "wincmd J"
        if view.is_visible() then
          view.resize()
        end
      end

      view.resize = function(size)
        if view.View.float.enable and not view.View.adaptive_size then
          return
        end

        local current_height = resolve_height(view.View.height, 15)
        if size ~= nil then
          local parsed = resolve_height(size, current_height)
          if type(parsed) ~= "number" or parsed <= 0 then
            return
          end
          view.View.height = parsed
          lvim.builtin.nvimtree.setup.view.height = parsed
          current_height = parsed
        end

        if not view.is_visible() then
          return
        end

        local win = view.get_winnr()
        if win and vim.api.nvim_win_is_valid(win) then
          vim.api.nvim_win_set_height(win, clamp_height(current_height))
        end

        if not view.View.preserve_window_proportions then
          vim.cmd "wincmd ="
        end
      end

      local in_vim_resized = false
      vim.api.nvim_create_autocmd("VimResized", {
        group = group,
        callback = function()
          in_vim_resized = true
          vim.schedule(function()
            in_vim_resized = false
          end)
        end,
      })

      vim.api.nvim_create_autocmd("FileType", {
        group = group,
        pattern = "trouble",
        callback = function()
          if view.is_visible() and is_bottom_window(vim.api.nvim_get_current_win()) then
            pcall(function()
              require("nvim-tree.api").tree.close()
            end)
          end
        end,
      })

      vim.api.nvim_create_autocmd("WinResized", {
        group = group,
        callback = function()
          if in_vim_resized or not view.is_visible() then
            return
          end
          local win = view.get_winnr()
          if not win or not vim.api.nvim_win_is_valid(win) then
            return
          end
          local wins = vim.v.event and vim.v.event.windows or {}
          if vim.tbl_contains(wins, win) then
            local new_height = vim.api.nvim_win_get_height(win)
            if type(new_height) == "number" and new_height > 3 then
              view.View.height = new_height
              lvim.builtin.nvimtree.setup.view.height = new_height
            end
          end
        end,
      })
    else
      view.open = orig.open
      view.reposition_window = orig.reposition_window
      view.resize = orig.resize
      view.View.winopts.winfixwidth = orig.winfixwidth
      view.View.winopts.winfixheight = orig.winfixheight

      if not view._lvim_resize_subscribed then
        view._lvim_resize_subscribed = true
        events.subscribe(events.Event.Resize, function(new_size)
          local cur_side = lvim.builtin.nvimtree.setup.view and lvim.builtin.nvimtree.setup.view.side or "left"
          if cur_side ~= "bottom" and type(new_size) == "number" and new_size > 5 then
            view.View.width = new_size
            lvim.builtin.nvimtree.setup.view.width = new_size
          end
        end)
      end
    end
  end)

  if not ok_patch then
    Log:warn("Failed to configure nvim-tree view behavior: " .. tostring(patch_err))
  end

  if lvim.builtin.nvimtree.on_config_done then
    lvim.builtin.nvimtree.on_config_done(nvim_tree)
  end
end

return M
