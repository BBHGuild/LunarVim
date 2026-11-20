local M = {}

local function load_telescope(mod)
  local ok, result = pcall(require, mod)
  if not ok then
    vim.notify("Telescope is not available", vim.log.levels.WARN)
    return nil
  end
  return result
end

function M.find_lunarvim_files(opts)
  local builtin = load_telescope "telescope.builtin"
  local themes = load_telescope "telescope.themes"
  if not builtin or not themes then
    return
  end
  opts = opts or {}
  local theme_opts = themes.get_ivy {
    sorting_strategy = "ascending",
    layout_strategy = "bottom_pane",
    prompt_prefix = ">> ",
    prompt_title = "~ LunarVim files ~",
    cwd = get_runtime_dir(),
    search_dirs = { get_lvim_base_dir(), lvim.lsp.templates_dir },
  }
  opts = vim.tbl_deep_extend("force", theme_opts, opts)
  builtin.find_files(opts)
end

function M.grep_lunarvim_files(opts)
  local builtin = load_telescope "telescope.builtin"
  local themes = load_telescope "telescope.themes"
  if not builtin or not themes then
    return
  end
  opts = opts or {}
  local theme_opts = themes.get_ivy {
    sorting_strategy = "ascending",
    layout_strategy = "bottom_pane",
    prompt_prefix = ">> ",
    prompt_title = "~ search LunarVim ~",
    cwd = get_runtime_dir(),
    search_dirs = { get_lvim_base_dir(), lvim.lsp.templates_dir },
  }
  opts = vim.tbl_deep_extend("force", theme_opts, opts)
  builtin.live_grep(opts)
end

local function copy_to_clipboard_action(prompt_bufnr)
  local action_state = load_telescope "telescope.actions.state"
  local actions = load_telescope "telescope.actions"
  if not action_state or not actions then
    return
  end
  local entry = action_state.get_selected_entry()
  if not entry or not entry.value then
    return
  end
  local version = entry.value
  vim.fn.setreg("+", version)
  vim.fn.setreg('"', version)
  vim.notify("Copied " .. version .. " to clipboard", vim.log.levels.INFO)
  actions.close(prompt_bufnr)
end

function M.view_lunarvim_changelog()
  local finders = load_telescope "telescope.finders"
  local pickers = load_telescope "telescope.pickers"
  local themes = load_telescope "telescope.themes"
  local actions = load_telescope "telescope.actions"
  local previewers = load_telescope "telescope.previewers"
  local make_entry = load_telescope "telescope.make_entry"
  local conf = load_telescope "telescope.config"
  if not (finders and pickers and themes and actions and previewers and make_entry and conf) then
    return
  end

  local opts = themes.get_ivy {
    cwd = get_lvim_base_dir(),
  }
  opts.entry_maker = make_entry.gen_from_git_commits(opts)

  pickers
    .new(opts, {
      prompt_title = "~ LunarVim Changelog ~",
      finder = finders.new_oneshot_job({
        "git",
        "log",
        "--pretty=oneline",
        "--abbrev-commit",
      }, opts),
      previewer = {
        previewers.git_commit_diff_as_was.new(opts),
      },
      attach_mappings = function(_, map)
        map("i", "<enter>", copy_to_clipboard_action)
        map("n", "<enter>", copy_to_clipboard_action)
        map("i", "<esc>", actions.close)
        map("n", "<esc>", actions.close)
        map("n", "q", actions.close)
        return true
      end,
      sorter = conf.values.generic_sorter(opts),
    })
    :find()
end

-- Smartly opens either git_files or find_files, depending on whether the working directory is
-- contained in a Git repo.
function M.find_project_files(opts)
  local builtin = load_telescope "telescope.builtin"
  if not builtin then
    return
  end
  local clean_opts = opts and vim.tbl_extend("force", {}, opts) or {}
  local uv = vim.uv or vim.loop
  local cwd = clean_opts.cwd or uv.cwd()
  local is_git = cwd and #vim.fs.find(".git", { upward = true, path = cwd }) > 0
  if is_git then
    local ok = pcall(builtin.git_files, vim.tbl_extend("force", {}, clean_opts))
    if ok then
      return
    end
  end
  builtin.find_files(clean_opts)
end

return M
