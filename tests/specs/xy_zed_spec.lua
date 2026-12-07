local palette = require "xy-zed.palette"

local function hex_to_int(hex)
  return tonumber(hex:sub(2), 16)
end

local function luminance(rgb)
  local r = math.floor(rgb / 0x10000) % 256 / 255
  local g = math.floor(rgb / 0x100) % 256 / 255
  local b = (rgb % 256) / 255
  local function linear(c)
    return c <= 0.03928 and (c / 12.92) or ((c + 0.055) / 1.055) ^ 2.4
  end
  return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
end

local function contrast_ratio(c1, c2)
  local l1, l2 = luminance(c1), luminance(c2)
  return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05)
end

local function get_hl(name)
  return vim.api.nvim_get_hl(0, { name = name, link = false })
end

describe("xy-zed colorscheme", function()
  local saved_bg, saved_colors

  before_each(function()
    saved_bg = vim.o.background
    saved_colors = vim.g.colors_name
    require("xy-zed").config.variant = nil
  end)

  after_each(function()
    vim.o.background = saved_bg
    if saved_colors and saved_colors ~= "" then
      pcall(vim.cmd.colorscheme, saved_colors)
    end
  end)

  it("keeps dark and light palettes symmetric with valid hex colors", function()
    local function check_hex_table(tbl, other, prefix)
      for k, v in pairs(tbl) do
        local key = prefix .. k
        assert.is_not_nil(other[k], "missing symmetric palette key: " .. key)
        if type(v) == "table" then
          assert.is_table(other[k])
          check_hex_table(v, other[k], key .. ".")
        else
          assert.is_truthy(type(v) == "string" and v:match "^#%x%x%x%x%x%x$", "invalid hex at " .. key)
        end
      end
    end

    check_hex_table(palette.dark, palette.light, "")
    check_hex_table(palette.light, palette.dark, "")
  end)

  it("supports live dark/light switching via xy-zed auto-detect and explicit variants", function()
    vim.o.background = "dark"
    vim.cmd.colorscheme "xy-zed"
    assert.equal("xy-zed", vim.g.colors_name)
    assert.equal("dark", vim.o.background)
    assert.equal(hex_to_int(palette.dark.bg), get_hl("Normal").bg)
    assert.equal(palette.dark.terminal.red, vim.g.terminal_color_1)

    -- Live :set background=light should re-apply xy-zed light automatically
    vim.o.background = "light"
    assert.equal("xy-zed", vim.g.colors_name)
    assert.equal("light", vim.o.background)
    assert.equal(hex_to_int(palette.light.bg), get_hl("Normal").bg)
    assert.equal(palette.light.terminal.red, vim.g.terminal_color_1)

    -- Explicit variants set matching colors_name and background
    vim.cmd.colorscheme "xy-zed-dark"
    assert.equal("xy-zed-dark", vim.g.colors_name)
    assert.equal("dark", vim.o.background)
    assert.equal(hex_to_int(palette.dark.accent), get_hl("CursorLineNr").fg)

    vim.cmd.colorscheme "xy-zed-light"
    assert.equal("xy-zed-light", vim.g.colors_name)
    assert.equal("light", vim.o.background)
    assert.equal(hex_to_int(palette.light.accent), get_hl("CursorLineNr").fg)

    -- setup() only stores options and must not clobber active colors_name
    require("xy-zed").setup {}
    assert.equal("xy-zed-light", vim.g.colors_name)
  end)

  it("enforces highlight invariants, contrast, and Neovim 0.10/0.11 groups in both variants", function()
    for _, case in ipairs {
      { scheme = "xy-zed-dark", pal = palette.dark, is_light = false },
      { scheme = "xy-zed-light", pal = palette.light, is_light = true },
    } do
      vim.cmd.colorscheme(case.scheme)
      local c = case.pal

      local normal = get_hl "Normal"
      assert.is_not_nil(normal.fg)
      assert.is_not_nil(normal.bg)
      if case.is_light then
        assert.is_true(luminance(normal.bg) > 0.8)
      else
        assert.is_true(luminance(normal.bg) < 0.1)
      end
      assert.is_true(contrast_ratio(normal.fg, normal.bg) >= 7.0)

      -- StatusLine and inactive chrome meet WCAG readability floors
      local sl = get_hl "StatusLine"
      local sl_nc = get_hl "StatusLineNC"
      local tl_fill = get_hl "TabLineFill"
      assert.is_true(contrast_ratio(sl.fg, sl.bg) >= 4.5)
      assert.is_true(contrast_ratio(sl_nc.fg, sl_nc.bg) >= 3.0)
      assert.is_true(contrast_ratio(tl_fill.fg, tl_fill.bg) >= 3.0)

      -- TabLineFill, PanelHeading, and BufferLine share unified chrome surfaces
      local panel_heading = get_hl "PanelHeading"
      assert.equal(hex_to_int(c.bg_dark), tl_fill.bg)
      assert.equal(tl_fill.bg, panel_heading.bg)
      assert.is_true(panel_heading.bold)

      local bl_ind = get_hl "BufferLineIndicatorSelected"
      local bl_sel = get_hl "BufferLineBufferSelected"
      local bl_bg = get_hl "BufferLineBackground"
      assert.equal(hex_to_int(c.bg_tab_selected), bl_ind.bg)
      assert.equal(hex_to_int(c.accent), bl_ind.fg)
      assert.equal(hex_to_int(c.bg_tab_selected), bl_sel.bg)
      assert.are_not.equal(tl_fill.bg, bl_sel.bg)
      assert.are_not.equal(normal.bg, bl_sel.bg)
      assert.is_true(bl_sel.bold)
      assert.is_true(bl_sel.underline)
      assert.equal(hex_to_int(c.accent), bl_sel.sp)
      assert.is_true(contrast_ratio(bl_sel.fg, bl_sel.bg) >= 7.0)
      assert.equal(tl_fill.bg, bl_bg.bg)
      assert.is_true(contrast_ratio(bl_bg.fg, bl_bg.bg) >= 3.5)
      assert.equal(tl_fill.bg, get_hl("BufferLineCloseButton").bg)
      assert.equal(tl_fill.bg, get_hl("BufferLineSeparator").bg)

      -- Surface contrast for ColorColumn and modern Treesitter inline markdown
      assert.equal(hex_to_int(c.bg_surface), get_hl("ColorColumn").bg)
      assert.equal(hex_to_int(c.bg_surface), get_hl("@markup.raw.markdown_inline").bg)

      -- Regression guards for Neovim 0.10/0.11 groups and fixed bugs
      assert.equal(hex_to_int(c.gitsigns_add), get_hl("Added").fg)
      assert.equal(hex_to_int(c.gitsigns_change), get_hl("Changed").fg)
      assert.equal(hex_to_int(c.gitsigns_delete), get_hl("Removed").fg)
      assert.equal(hex_to_int(c.green), get_hl("DiagnosticOk").fg)
      assert.equal(hex_to_int(c.string), get_hl("@string.regexp").fg)
      assert.equal(hex_to_int(c.fg_dark), get_hl("CmpItemKind").fg)
      assert.is_not_nil(get_hl("CmpItemKindDefault").fg)
      assert.is_true(vim.tbl_isempty(get_hl "CmpItemKindDefaultc"))
      assert.are_not.equal(get_hl("CursorLine").bg, get_hl("LspReferenceText").bg)
      assert.are_not.equal(get_hl("TermCursor").bg, get_hl("TermCursorNC").bg)

      -- Semantic NvimTree Git & Modified highlight groups (legacy, Icon, File*HL, Folder*HL)
      local nt_expected = {
        New = { fg = hex_to_int(c.gitsigns_add) },
        Staged = { fg = hex_to_int(c.gitsigns_add), bold = true },
        Dirty = { fg = hex_to_int(c.gitsigns_change) },
        Deleted = { fg = hex_to_int(c.gitsigns_delete) },
        Renamed = { fg = hex_to_int(c.cyan) },
        Merge = { fg = hex_to_int(c.gitsigns_delete), bold = true },
        Ignored = { fg = hex_to_int(c.fg_gutter), italic = true },
      }
      for name, exp in pairs(nt_expected) do
        for _, suffix in ipairs { "", "Icon" } do
          local hl_def = get_hl("NvimTreeGit" .. name .. suffix)
          assert.equal(exp.fg, hl_def.fg, "NvimTreeGit" .. name .. suffix)
          assert.equal(exp.bold, hl_def.bold, "NvimTreeGit" .. name .. suffix .. " bold")
          assert.equal(exp.italic, hl_def.italic, "NvimTreeGit" .. name .. suffix .. " italic")
        end
        for _, kind in ipairs { "File", "Folder" } do
          local gname = "NvimTreeGit" .. kind .. name .. "HL"
          local hl_def = get_hl(gname)
          assert.equal(exp.fg, hl_def.fg, gname)
          assert.equal(exp.bold, hl_def.bold, gname .. " bold")
          assert.equal(exp.italic, hl_def.italic, gname .. " italic")
        end
      end
      for _, mod_group in ipairs {
        "NvimTreeModifiedFile",
        "NvimTreeModifiedIcon",
        "NvimTreeModifiedFileHL",
        "NvimTreeModifiedFolderHL",
      } do
        assert.equal(hex_to_int(c.gitsigns_change), get_hl(mod_group).fg, mod_group)
      end
      local special_hl = get_hl "NvimTreeSpecialFile"
      assert.equal(hex_to_int(c.fg), special_hl.fg)
      assert.is_true(special_hl.bold)

      local ok_nt_app, nt_appearance = pcall(require, "nvim-tree.appearance")
      if ok_nt_app and type(nt_appearance.setup) == "function" then
        nt_appearance.setup()
        assert.equal(hex_to_int(c.gitsigns_add), get_hl("NvimTreeGitNewIcon").fg)
        assert.equal(hex_to_int(c.gitsigns_delete), get_hl("NvimTreeGitDeletedIcon").fg)
      end
    end
  end)

  it("refreshes lualine xy-zed themes across dark/light switches", function()
    vim.cmd.colorscheme "xy-zed-dark"
    local dark_theme = require "lualine.themes.xy-zed"
    assert.equal(palette.dark.accent, dark_theme.normal.a.bg)
    assert.is_table(dark_theme.terminal)

    -- Switching to light invalidates the cached auto-detect lualine module even without lualine loaded
    vim.cmd.colorscheme "xy-zed-light"
    local light_theme = require "lualine.themes.xy-zed"
    assert.equal(palette.light.accent, light_theme.normal.a.bg)
    assert.are_not.equal(dark_theme.normal.a.bg, light_theme.normal.a.bg)

    assert.equal(palette.dark.accent, require("lualine.themes.xy-zed-dark").normal.a.bg)
    assert.equal(palette.light.accent, require("lualine.themes.xy-zed-light").normal.a.bg)
  end)
end)

describe("lvim lualine integration", function()
  local lualine_mod = require "lvim.core.lualine"
  local components = require "lvim.core.lualine.components"
  local styles = require "lvim.core.lualine.styles"

  before_each(function()
    lualine_mod.config()
    styles._last_auto_theme = nil
  end)

  it("updates diff and treesitter colors dynamically on dark/light switch", function()
    vim.cmd.colorscheme "xy-zed-dark"
    components.refresh_highlights()
    local dark_add = get_hl "SLDiffAdd"
    local dark_ts_fg = components.treesitter.color().fg

    vim.cmd.colorscheme "xy-zed-light"
    components.refresh_highlights()
    local light_add = get_hl "SLDiffAdd"
    local light_ts_fg = components.treesitter.color().fg

    assert.equal(hex_to_int(palette.dark.gitsigns_add), dark_add.fg)
    assert.equal(hex_to_int(palette.dark.bg_statusline), dark_add.bg)
    assert.equal(hex_to_int(palette.light.gitsigns_add), light_add.fg)
    assert.equal(hex_to_int(palette.light.bg_statusline), light_add.bg)
    assert.are_not.equal(dark_add.fg, light_add.fg)
    assert.are_not.equal(dark_ts_fg, light_ts_fg)

    -- Direct require("xy-zed").load() (e.g. OptionSet background) must preserve SLDiff* highlights
    vim.o.background = "dark"
    require("xy-zed").load()
    local direct_dark_add = get_hl "SLDiffAdd"
    assert.is_not_nil(direct_dark_add.fg)
    assert.is_not_nil(direct_dark_add.bg)
  end)

  it("resolves and syncs themes without overwriting explicit pins or corrupting disabled_filetypes", function()
    vim.cmd.colorscheme "xy-zed-dark"
    styles.update()
    assert.equal("xy-zed-dark", lvim.builtin.lualine.options.theme)
    assert.is_nil(lvim.builtin.lualine.options.disabled_filetypes[1])
    assert.same({ "alpha" }, lvim.builtin.lualine.options.disabled_filetypes.statusline)

    vim.cmd.colorscheme "xy-zed-light"
    assert.equal("xy-zed-light", styles.sync_theme())
    assert.equal("xy-zed-light", lvim.builtin.lualine.options.theme)

    -- Explicit user pin must be preserved
    lualine_mod.config()
    lvim.builtin.lualine.options.theme = "xy-zed"
    styles.update()
    assert.equal("xy-zed", lvim.builtin.lualine.options.theme)
    vim.cmd.colorscheme "xy-zed-dark"
    assert.is_nil(styles.sync_theme())
    assert.equal("xy-zed", lvim.builtin.lualine.options.theme)
  end)

  it("deduplicates lsp clients and avoids empty brackets or devicon crashes", function()
    local orig_get_clients = vim.lsp.get_clients
    local orig_use_icons = lvim.use_icons
    local ok, err = pcall(function()
      vim.lsp.get_clients = function()
        return { { name = "lua_ls" }, { name = "lua_ls" }, { name = "null-ls" } }
      end
      assert.equal("[lua_ls]", components.lsp[1]())

      vim.lsp.get_clients = function()
        return { { name = "null-ls" } }
      end
      assert.equal("LSP Inactive", components.lsp[1]())

      vim.lsp.get_clients = function()
        return { { name = "copilot" } }
      end
      local copilot_only = components.lsp[1]()
      assert.is_nil(copilot_only:find "%[%]")
      assert.is_truthy(copilot_only:find "SLCopilot")

      lvim.use_icons = false
      assert.is_string(components.python_env[1]())
    end)
    vim.lsp.get_clients = orig_get_clients
    lvim.use_icons = orig_use_icons
    assert.is_true(ok, tostring(err))
  end)
end)
