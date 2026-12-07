local palette = require "xy-zed.palette"

local hl = vim.api.nvim_set_hl
local theme = {}

theme.set_highlights = function(variant)
  local c = palette.get(variant)

  -- =========================================================================
  -- Editor
  -- =========================================================================
  hl(0, "Normal", { fg = c.fg, bg = c.bg })
  hl(0, "NormalNC", { fg = c.fg, bg = c.bg })
  hl(0, "NormalSB", { fg = c.fg, bg = c.bg_dark })
  hl(0, "Cursor", { fg = c.bg, bg = c.fg })
  hl(0, "lCursor", { fg = c.bg, bg = c.fg })
  hl(0, "CursorIM", { fg = c.bg, bg = c.fg })
  hl(0, "CursorLine", { bg = c.bg_highlight })
  hl(0, "CursorColumn", { bg = c.bg_highlight })
  hl(0, "TermCursor", { fg = c.bg, bg = c.fg })
  hl(0, "TermCursorNC", { fg = c.bg, bg = c.fg_inactive })
  hl(0, "LineNr", { fg = c.fg_gutter })
  hl(0, "CursorLineNr", { fg = c.accent, bold = true })
  hl(0, "Added", { fg = c.gitsigns_add })
  hl(0, "Changed", { fg = c.gitsigns_change })
  hl(0, "Removed", { fg = c.gitsigns_delete })
  hl(0, "DiffText", { bg = c.diff_text })
  hl(0, "DiffAdd", { bg = c.diff_add })
  hl(0, "DiffChange", { bg = c.diff_change })
  hl(0, "DiffDelete", { bg = c.diff_delete })
  hl(0, "Pmenu", { fg = c.fg, bg = c.bg_popup })
  hl(0, "PmenuSel", { bg = c.bg_visual })
  hl(0, "PmenuMatch", { fg = c.accent, bold = true })
  hl(0, "PmenuMatchSel", { fg = c.accent, bg = c.bg_visual, bold = true })
  hl(0, "PmenuSbar", { bg = c.bg_popup })
  hl(0, "PmenuThumb", { bg = c.fg_gutter })
  hl(0, "WildMenu", { bg = c.bg_visual, bold = true })
  hl(0, "MsgArea", { fg = c.fg_dark })
  hl(0, "ModeMsg", { fg = c.fg_dark, bold = true })
  hl(0, "MsgSeparator", { fg = c.fg, bg = c.bg })
  hl(0, "MoreMsg", { fg = c.blue })
  hl(0, "WarningMsg", { fg = c.warning })
  hl(0, "ErrorMsg", { fg = c.error, bg = c.bg, bold = true })
  hl(0, "MatchParen", { fg = c.orange, bg = c.bg_visual, bold = true })
  hl(0, "TabLine", { fg = c.fg_dark, bg = c.bg_surface })
  hl(0, "TabLineSel", { fg = c.bg, bg = c.accent, bold = true })
  hl(0, "TabLineFill", { fg = c.fg_inactive, bg = c.bg_dark })
  hl(0, "PanelHeading", { fg = c.fg_dark, bg = c.bg_dark, bold = true })
  hl(0, "WinBar", { fg = c.fg_dark, bg = c.bg })
  hl(0, "WinBarNC", { fg = c.fg_inactive, bg = c.bg })
  hl(0, "WinBarActive", { fg = c.fg, bg = c.bg_surface, bold = true })
  hl(0, "WinBarActiveIndicator", { fg = c.accent, bg = c.bg_surface, bold = true })
  hl(0, "WinBarActiveModified", { fg = c.accent, bg = c.bg_surface })
  hl(0, "WinBarInactive", { fg = c.fg_dark, bg = c.bg_dark })
  hl(0, "WinBarInactiveIndicator", { fg = c.border, bg = c.bg_dark })
  hl(0, "WinBarInactiveModified", { fg = c.yellow, bg = c.bg_dark })
  hl(0, "Search", { fg = c.fg, bg = c.bg_search })
  hl(0, "IncSearch", { fg = c.bg, bg = c.yellow, bold = true })
  hl(0, "CurSearch", { link = "IncSearch" })
  hl(0, "Visual", { bg = c.bg_visual })
  hl(0, "VisualNOS", { bg = c.bg_visual })
  hl(0, "Folded", { fg = c.fg_dark, bg = c.bg_surface })
  hl(0, "FoldColumn", { fg = c.comment, bg = c.bg })
  hl(0, "ColorColumn", { bg = c.bg_surface })
  hl(0, "SignColumn", { fg = c.fg_gutter, bg = c.bg })
  hl(0, "SignColumnSB", { fg = c.fg_gutter, bg = c.bg_dark })
  hl(0, "VertSplit", { fg = c.border })
  hl(0, "WinSeparator", { fg = c.border, bold = true })
  hl(0, "NormalFloat", { fg = c.fg, bg = c.float_bg })
  hl(0, "FloatBorder", { fg = c.border_highlight, bg = c.float_bg, bold = true })
  hl(0, "FloatTitle", { fg = c.accent, bg = c.float_bg, bold = true })
  hl(0, "SpellBad", { sp = c.red, undercurl = true })
  hl(0, "SpellCap", { sp = c.yellow, undercurl = true })
  hl(0, "SpellLocal", { sp = c.teal, undercurl = true })
  hl(0, "SpellRare", { sp = c.blue2, undercurl = true })
  hl(0, "QuickFixLine", { bg = c.bg_visual, bold = true })
  hl(0, "Directory", { fg = c.blue1, bold = true })
  hl(0, "Question", { fg = c.blue })
  hl(0, "Conceal", { fg = c.accent })
  hl(0, "SpecialKey", { fg = c.indent_guide, bold = true })
  hl(0, "Whitespace", { fg = c.fg_gutter })
  hl(0, "Substitute", { fg = c.bg, bg = c.red, bold = true })
  hl(0, "EndOfBuffer", { fg = c.bg })
  hl(0, "NonText", { fg = c.fg_inactive })

  -- =========================================================================
  -- Code & Standard Syntax
  -- =========================================================================
  hl(0, "Comment", { fg = c.comment, italic = true })
  hl(0, "Variable", { fg = c.variable })
  hl(0, "Identifier", { fg = c.variable })
  hl(0, "String", { fg = c.string })
  hl(0, "Character", { fg = c.string })
  hl(0, "Number", { fg = c.number })
  hl(0, "Float", { fg = c.number })
  hl(0, "Boolean", { fg = c.boolean })
  hl(0, "Constant", { fg = c.constant })
  hl(0, "Function", { fg = c["function"] })
  hl(0, "Statement", { fg = c.keyword })
  hl(0, "Conditional", { fg = c.keyword })
  hl(0, "Repeat", { fg = c.keyword })
  hl(0, "Label", { fg = c.keyword })
  hl(0, "Operator", { fg = c.operator })
  hl(0, "Keyword", { fg = c.keyword })
  hl(0, "Exception", { fg = c.keyword })
  hl(0, "PreProc", { fg = c.keyword })
  hl(0, "Define", { fg = c.keyword })
  hl(0, "Macro", { fg = c.keyword })
  hl(0, "Include", { fg = c.keyword })
  hl(0, "PreCondit", { fg = c.keyword })
  hl(0, "Type", { fg = c.type })
  hl(0, "StorageClass", { fg = c.keyword })
  hl(0, "Structure", { fg = c.type })
  hl(0, "Typedef", { fg = c.type })
  hl(0, "Special", { fg = c.type })
  hl(0, "SpecialChar", { fg = c.type })
  hl(0, "Tag", { fg = c.tag })
  hl(0, "Delimiter", { fg = c.punctuation })
  hl(0, "SpecialComment", { fg = c.comment, italic = true })
  hl(0, "Debug", { fg = c.constant })
  hl(0, "Title", { fg = c.title, bold = true })
  hl(0, "Todo", { fg = c.bg, bg = c.yellow, bold = true })
  hl(0, "Error", { fg = c.error, bold = true })
  hl(0, "Bold", { bold = true })
  hl(0, "Italic", { italic = true })
  hl(0, "Underlined", { underline = true })

  -- =========================================================================
  -- Treesitter (Neovim 0.10/0.11+)
  -- =========================================================================
  hl(0, "@comment", { link = "Comment" })
  hl(0, "@none", {})
  hl(0, "@operator", { fg = c.operator })
  hl(0, "@punctuation.delimiter", { fg = c.punctuation })
  hl(0, "@punctuation.bracket", { fg = c.punctuation })
  hl(0, "@punctuation.special", { fg = c.punctuation })
  hl(0, "@string", { link = "String" })
  hl(0, "@string.regexp", { fg = c.string })
  hl(0, "@string.escape", { fg = c.type })
  hl(0, "@string.special", { fg = c.type })
  hl(0, "@character", { link = "Character" })
  hl(0, "@character.special", { fg = c.type })
  hl(0, "@boolean", { link = "Boolean" })
  hl(0, "@number", { link = "Number" })
  hl(0, "@number.float", { link = "Float" })
  hl(0, "@function", { link = "Function" })
  hl(0, "@function.builtin", { fg = c["function"] })
  hl(0, "@function.call", { link = "Function" })
  hl(0, "@function.macro", { fg = c["function"] })
  hl(0, "@function.method", { link = "Function" })
  hl(0, "@function.method.call", { link = "Function" })
  hl(0, "@constructor", { fg = c.constructor })
  hl(0, "@keyword", { link = "Keyword" })
  hl(0, "@label", { link = "Label" })
  hl(0, "@type", { link = "Type" })
  hl(0, "@type.builtin", { link = "Type" })
  hl(0, "@type.definition", { link = "Typedef" })
  hl(0, "@type.qualifier", { link = "Type" })
  hl(0, "@attribute", { fg = c.attribute })
  hl(0, "@property", { fg = c.property })
  hl(0, "@variable", { link = "Variable" })
  hl(0, "@variable.builtin", { fg = c.constant })
  hl(0, "@variable.parameter", { fg = c.variable })
  hl(0, "@variable.member", { fg = c.property })
  hl(0, "@constant", { link = "Constant" })
  hl(0, "@constant.builtin", { link = "Constant" })
  hl(0, "@constant.macro", { link = "Constant" })
  hl(0, "@module", { fg = c.type })
  hl(0, "@symbol", { link = "Identifier" })
  hl(0, "@tag", { link = "Tag" })
  hl(0, "@tag.attribute", { fg = c.attribute })
  hl(0, "@tag.delimiter", { fg = c.accent })

  -- Modern LSP Semantic Highlights
  hl(0, "@lsp.type.class", { link = "Type" })
  hl(0, "@lsp.type.decorator", { fg = c.attribute })
  hl(0, "@lsp.type.enum", { link = "Type" })
  hl(0, "@lsp.type.enumMember", { link = "Constant" })
  hl(0, "@lsp.type.function", { link = "Function" })
  hl(0, "@lsp.type.interface", { link = "Type" })
  hl(0, "@lsp.type.macro", { link = "Macro" })
  hl(0, "@lsp.type.method", { link = "Function" })
  hl(0, "@lsp.type.namespace", { link = "@module" })
  hl(0, "@lsp.type.parameter", { link = "@variable.parameter" })
  hl(0, "@lsp.type.property", { link = "@property" })
  hl(0, "@lsp.type.struct", { link = "Type" })
  hl(0, "@lsp.type.type", { link = "Type" })
  hl(0, "@lsp.type.typeParameter", { link = "Type" })
  hl(0, "@lsp.type.variable", { link = "@variable" })
  hl(0, "@lsp.type.comment", { link = "Comment" })
  hl(0, "@lsp.type.keyword", { link = "Keyword" })
  hl(0, "@lsp.typemod.method.defaultLibrary", { link = "@function.builtin" })
  hl(0, "@lsp.typemod.function.defaultLibrary", { link = "@function.builtin" })
  hl(0, "@lsp.typemod.variable.defaultLibrary", { link = "@variable.builtin" })
  hl(0, "@lsp.typemod.variable.readonly", { link = "Constant" })
  hl(0, "@lsp.typemod.keyword.async", { link = "Keyword" })
  hl(0, "@lsp.typemod.operator.injected", { link = "@operator" })
  hl(0, "@lsp.typemod.string.injected", { link = "@string" })
  hl(0, "@lsp.typemod.variable.injected", { link = "@variable" })

  -- =========================================================================
  -- Markdown & Markup
  -- =========================================================================
  hl(0, "markdownBlockquote", { fg = c.orange })
  hl(0, "markdownCode", { fg = c.teal })
  hl(0, "markdownCodeBlock", { fg = c.teal })
  hl(0, "markdownCodeDelimiter", { fg = c.teal })
  for i = 1, 6 do
    hl(0, "markdownH" .. i, { link = "Title" })
  end
  hl(0, "markdownHeadingDelimiter", { fg = c.orange, bold = true })
  hl(0, "markdownHeadingRule", { link = "PreProc" })
  hl(0, "markdownId", { link = "Type" })
  hl(0, "markdownIdDeclaration", { link = "Typedef" })
  hl(0, "markdownIdDelimiter", { link = "Delimiter" })
  hl(0, "markdownLinkDelimiter", { link = "Delimiter" })
  hl(0, "markdownBold", { link = "Bold" })
  hl(0, "markdownItalic", { link = "Italic" })
  hl(0, "markdownBoldItalic", { fg = c.yellow, bold = true, italic = true })
  hl(0, "markdownListMarker", { fg = c.orange, bold = true })
  hl(0, "markdownOrderedListMarker", { fg = c.orange, bold = true })
  hl(0, "markdownRule", { link = "PreProc" })
  hl(0, "markdownUrl", { fg = c.link, underline = true })
  hl(0, "markdownLinkText", { fg = c.link, underline = true })
  hl(0, "markdownFootnote", { link = "Typedef" })
  hl(0, "markdownFootnoteDefinition", { link = "Typedef" })
  hl(0, "markdownEscape", { link = "Special" })

  hl(0, "@punctuation.special.markdown", { fg = c.orange, bold = true })
  hl(0, "@markup.heading", { link = "Title" })
  hl(0, "@markup.strong", { link = "Bold" })
  hl(0, "@markup.italic", { link = "Italic" })
  hl(0, "@markup.strikethrough", { strikethrough = true })
  hl(0, "@markup.quote", { fg = c.orange, italic = true })
  hl(0, "@markup.math", { link = "Special" })
  hl(0, "@markup.raw", { fg = c.teal })
  hl(0, "@markup.raw.markdown_inline", { fg = c.blue, bg = c.bg_surface })
  hl(0, "@markup.link", { fg = c.link })
  hl(0, "@markup.link.label", { fg = c.link, underline = true })
  hl(0, "@markup.link.url", { fg = c.link, underline = true })
  hl(0, "@markup.list", { fg = c.orange, bold = true })
  hl(0, "@markup.list.checked", { fg = c.accent, bold = true })
  hl(0, "@markup.list.unchecked", { fg = c.fg_gutter })

  -- =========================================================================
  -- WhichKey
  -- =========================================================================
  hl(0, "WhichKey", { fg = c.accent, bold = true })
  hl(0, "WhichKeySeparator", { link = "Comment" })
  hl(0, "WhichKeyGroup", { fg = c.blue })
  hl(0, "WhichKeyDesc", { fg = c.magenta })
  hl(0, "WhichKeyFloat", { bg = c.bg_dark })
  hl(0, "WhichKeyValue", { fg = c.accent })
  hl(0, "WhichKeyBorder", { fg = c.border_highlight, bg = c.bg_dark })

  -- =========================================================================
  -- Git & GitSigns
  -- =========================================================================
  hl(0, "GitSignsAdd", { fg = c.gitsigns_add })
  hl(0, "GitSignsChange", { fg = c.gitsigns_change })
  hl(0, "GitSignsDelete", { fg = c.gitsigns_delete })
  hl(0, "GitSignsAddNr", { fg = c.gitsigns_add, bold = true })
  hl(0, "GitSignsChangeNr", { fg = c.gitsigns_change, bold = true })
  hl(0, "GitSignsDeleteNr", { fg = c.gitsigns_delete, bold = true })
  hl(0, "GitSignsAddLn", { bg = c.diff_add })
  hl(0, "GitSignsChangeLn", { bg = c.diff_change })
  hl(0, "GitSignsDeleteLn", { bg = c.diff_delete })
  hl(0, "GitSignsCurrentLineBlame", { fg = c.fg_gutter, italic = true })

  -- =========================================================================
  -- Diagnostics, LSP & Illuminate
  -- =========================================================================
  hl(0, "DiagnosticHint", { fg = c.hint })
  hl(0, "DiagnosticInfo", { fg = c.info })
  hl(0, "DiagnosticWarn", { fg = c.warning })
  hl(0, "DiagnosticError", { fg = c.error })
  hl(0, "DiagnosticOk", { fg = c.green })
  hl(0, "DiagnosticDeprecated", { sp = c.warning, strikethrough = true })
  hl(0, "DiagnosticUnnecessary", { fg = c.fg_inactive })

  for _, sev in ipairs { "Hint", "Info", "Warn", "Error", "Ok" } do
    hl(0, "DiagnosticSign" .. sev, { link = "Diagnostic" .. sev })
    hl(0, "DiagnosticFloating" .. sev, { link = "Diagnostic" .. sev })
  end

  hl(0, "DiagnosticUnderlineHint", { sp = c.hint, undercurl = true })
  hl(0, "DiagnosticUnderlineInfo", { sp = c.info, undercurl = true })
  hl(0, "DiagnosticUnderlineWarn", { sp = c.warning, undercurl = true })
  hl(0, "DiagnosticUnderlineError", { sp = c.error, undercurl = true })
  hl(0, "DiagnosticUnderlineOk", { sp = c.green, undercurl = true })

  hl(0, "DiagnosticVirtualTextHint", { fg = c.hint, bg = c.bg_vtext_hint })
  hl(0, "DiagnosticVirtualTextInfo", { fg = c.info, bg = c.bg_vtext_info })
  hl(0, "DiagnosticVirtualTextWarn", { fg = c.warning, bg = c.bg_vtext_warn })
  hl(0, "DiagnosticVirtualTextError", { fg = c.error, bg = c.bg_vtext_error })

  hl(0, "LspReferenceText", { bg = c.bg_visual })
  hl(0, "LspReferenceRead", { bg = c.bg_visual })
  hl(0, "LspReferenceWrite", { bg = c.bg_visual, underline = true })
  hl(0, "LspSignatureActiveParameter", { fg = c.accent, bold = true, underline = true })
  hl(0, "LspInlayHint", { fg = c.fg_inactive, bg = c.bg_surface, italic = true })
  hl(0, "LspCodeLens", { fg = c.fg_inactive, italic = true })

  hl(0, "IlluminatedWordText", { bg = c.bg_visual })
  hl(0, "IlluminatedWordRead", { bg = c.bg_visual })
  hl(0, "IlluminatedWordWrite", { bg = c.bg_visual, underline = true })

  -- =========================================================================
  -- Telescope
  -- =========================================================================
  hl(0, "TelescopeNormal", { fg = c.fg, bg = c.bg_popup })
  hl(0, "TelescopeBorder", { fg = c.border, bg = c.bg_popup })
  hl(0, "TelescopeSelection", { bg = c.bg_visual })
  hl(0, "TelescopeSelectionCaret", { fg = c.accent, bg = c.bg_visual })
  hl(0, "TelescopeMultiSelection", { fg = c.accent, bg = c.bg_visual })
  hl(0, "TelescopeMatching", { fg = c.accent, bold = true })
  hl(0, "TelescopePromptPrefix", { fg = c.accent, bg = c.bg_surface })
  hl(0, "TelescopePromptNormal", { fg = c.fg, bg = c.bg_surface })
  hl(0, "TelescopePromptBorder", { fg = c.border_highlight, bg = c.bg_surface })
  hl(0, "TelescopePromptTitle", { fg = c.bg, bg = c.accent, bold = true })
  hl(0, "TelescopeResultsNormal", { fg = c.fg, bg = c.bg_popup })
  hl(0, "TelescopeResultsBorder", { fg = c.border, bg = c.bg_popup })
  hl(0, "TelescopeResultsTitle", { fg = c.fg_dark, bg = c.bg_popup, bold = true })
  hl(0, "TelescopePreviewNormal", { fg = c.fg, bg = c.bg_popup })
  hl(0, "TelescopePreviewBorder", { fg = c.border, bg = c.bg_popup })
  hl(0, "TelescopePreviewTitle", { fg = c.bg, bg = c.blue1, bold = true })
  hl(0, "TelescopePreviewLine", { bg = c.bg_highlight })
  hl(0, "TelescopePreviewMatch", { fg = c.fg, bg = c.bg_search })
  hl(0, "TelescopePreviewPipe", { fg = c.yellow })
  hl(0, "TelescopePreviewCharDev", { fg = c.yellow })
  hl(0, "TelescopePreviewDirectory", { fg = c.blue })
  hl(0, "TelescopePreviewBlock", { fg = c.yellow })
  hl(0, "TelescopePreviewLink", { fg = c.cyan })
  hl(0, "TelescopePreviewSocket", { fg = c.magenta })
  hl(0, "TelescopePreviewExecute", { fg = c.green })
  hl(0, "TelescopePreviewRead", { fg = c.yellow })
  hl(0, "TelescopePreviewWrite", { fg = c.magenta })
  hl(0, "TelescopePreviewHyphen", { fg = c.red })

  -- =========================================================================
  -- NvimTree
  -- =========================================================================
  hl(0, "NvimTreeFolderIcon", { link = "Directory" })
  hl(0, "NvimTreeFolderArrowClosed", { fg = c.fg_gutter })
  hl(0, "NvimTreeFolderArrowOpen", { fg = c.fg_gutter })
  hl(0, "NvimTreeIndentMarker", { fg = c.fg_gutter })
  hl(0, "NvimTreeNormal", { fg = c.fg_dark, bg = c.bg_dark })
  hl(0, "NvimTreeNormalNC", { fg = c.fg_dark, bg = c.bg_dark })
  hl(0, "NvimTreeVertSplit", { fg = c.bg_dark, bg = c.bg_dark })
  hl(0, "NvimTreeWinSeparator", { fg = c.border, bg = c.bg_dark })
  hl(0, "NvimTreeFolderName", { fg = c.fg })
  hl(0, "NvimTreeOpenedFolderName", { fg = c.fg, bold = true })
  hl(0, "NvimTreeEmptyFolderName", { link = "Comment" })
  hl(0, "NvimTreeOpenedFile", { bg = c.bg_highlight })
  hl(0, "NvimTreeOpenedHL", { bg = c.bg_highlight })
  hl(0, "NvimTreeModifiedFile", { fg = c.gitsigns_change })
  hl(0, "NvimTreeModifiedIcon", { fg = c.gitsigns_change })
  hl(0, "NvimTreeModifiedFileHL", { fg = c.gitsigns_change })
  hl(0, "NvimTreeModifiedFolderHL", { fg = c.gitsigns_change })
  hl(0, "NvimTreeImageFile", { fg = c.fg_dark })
  hl(0, "NvimTreeSpecialFile", { fg = c.fg, bold = true })
  hl(0, "NvimTreeEndOfBuffer", { fg = c.bg_dark })
  hl(0, "NvimTreeCursorLine", { link = "CursorLine" })

  local nt_git = {
    New = { fg = c.gitsigns_add },
    Staged = { fg = c.gitsigns_add, bold = true },
    Dirty = { fg = c.gitsigns_change },
    Deleted = { fg = c.gitsigns_delete },
    Renamed = { fg = c.cyan },
    Merge = { fg = c.gitsigns_delete, bold = true },
    Ignored = { fg = c.fg_gutter, italic = true },
  }
  for name, spec in pairs(nt_git) do
    hl(0, "NvimTreeGit" .. name, spec)
    hl(0, "NvimTreeGit" .. name .. "Icon", spec)
    hl(0, "NvimTreeGitFile" .. name .. "HL", spec)
    hl(0, "NvimTreeGitFolder" .. name .. "HL", spec)
  end

  hl(0, "NvimTreeSymlink", { fg = c.cyan })
  hl(0, "NvimTreeRootFolder", { fg = c.accent, bold = true })
  hl(0, "NvimTreeExecFile", { fg = c.green, italic = true })

  -- =========================================================================
  -- Lir
  -- =========================================================================
  hl(0, "LirFloatNormal", { fg = c.fg_dark, bg = c.bg_dark })
  hl(0, "LirDir", { fg = c.blue })
  hl(0, "LirSymLink", { fg = c.cyan })
  hl(0, "LirEmptyDirText", { link = "Comment" })

  -- =========================================================================
  -- BufferLine
  -- =========================================================================
  hl(0, "BufferLineFill", { fg = c.fg_inactive, bg = c.bg_dark })
  hl(0, "BufferLineBackground", { fg = c.fg_inactive, bg = c.bg_dark })
  hl(0, "BufferLineOffsetSeparator", { fg = c.border, bg = c.bg_dark })
  hl(0, "BufferLineTruncMarker", { fg = c.fg_dark, bg = c.bg_dark })
  hl(0, "BufferLineTabClose", { fg = c.fg_inactive, bg = c.bg_dark })

  local bl_states = {
    { suffix = "", bg = c.bg_dark, fg = c.fg_inactive, muted = c.fg_inactive, bold = nil, underline = nil, sp = nil },
    { suffix = "Visible", bg = c.bg_surface, fg = c.fg_dark, muted = c.fg_inactive, bold = nil, underline = nil, sp = nil },
    {
      suffix = "Selected",
      bg = c.bg_tab_selected,
      fg = c.fg,
      muted = c.fg_dark,
      bold = true,
      underline = true,
      sp = c.accent,
    },
  }
  local bl_diags = {
    { "Error", c.error },
    { "Warning", c.warning },
    { "Info", c.info },
    { "Hint", c.hint },
  }
  for _, s in ipairs(bl_states) do
    local suf, bg, bold, ul, sp = s.suffix, s.bg, s.bold, s.underline, s.sp
    local is_sel = suf == "Selected"
    local ind_fg = is_sel and c.accent or (suf == "Visible" and c.teal or c.border)
    local sep_fg = is_sel and c.accent or c.border
    local mod_fg = is_sel and c.gitsigns_change or c.yellow
    hl(0, "BufferLineBuffer" .. suf, { fg = s.fg, bg = bg, bold = bold, underline = ul, sp = sp })
    hl(0, "BufferLineCloseButton" .. suf, { fg = s.muted, bg = bg, underline = ul, sp = sp })
    hl(0, "BufferLineSeparator" .. suf, { fg = sep_fg, bg = bg, underline = ul, sp = sp })
    hl(
      0,
      "BufferLineIndicator" .. suf,
      { fg = ind_fg, bg = bg, bold = is_sel or nil, underline = ul, sp = sp }
    )
    hl(0, "BufferLineModified" .. suf, { fg = mod_fg, bg = bg, underline = ul, sp = sp })
    hl(
      0,
      "BufferLineDuplicate" .. suf,
      { fg = s.muted, bg = bg, italic = not is_sel or nil, underline = ul, sp = sp }
    )
    hl(
      0,
      "BufferLineNumbers" .. suf,
      { fg = suf == "" and s.muted or s.fg, bg = bg, bold = bold, underline = ul, sp = sp }
    )
    hl(0, "BufferLinePick" .. suf, { fg = c.red, bg = bg, bold = true, underline = ul, sp = sp })
    hl(
      0,
      "BufferLineDiagnostic" .. suf,
      { fg = suf == "" and s.muted or s.fg, bg = bg, bold = bold, underline = ul, sp = sp }
    )
    if suf ~= "Visible" then
      hl(0, "BufferLineTab" .. suf, { fg = s.fg, bg = bg, bold = bold, underline = ul, sp = sp })
      hl(0, "BufferLineTabSeparator" .. suf, { fg = sep_fg, bg = bg, underline = ul, sp = sp })
    end
    for _, diag in ipairs(bl_diags) do
      hl(0, "BufferLine" .. diag[1] .. suf, { fg = diag[2], bg = bg, bold = bold, underline = ul, sp = sp })
      hl(
        0,
        "BufferLine" .. diag[1] .. "Diagnostic" .. suf,
        { fg = diag[2], bg = bg, bold = bold, underline = ul, sp = sp }
      )
    end
  end

  -- =========================================================================
  -- StatusLine
  -- =========================================================================
  hl(0, "StatusLine", { fg = c.fg_sidebar, bg = c.bg_statusline })
  hl(0, "StatusLineNC", { fg = c.fg_gutter, bg = c.bg_statusline })

  -- =========================================================================
  -- IndentBlankline (v2 pinned + v3 Ibl*)
  -- =========================================================================
  hl(0, "IndentBlanklineContextChar", { fg = c.accent })
  hl(0, "IndentBlanklineContextStart", { underline = true })
  hl(0, "IndentBlanklineChar", { fg = c.indent_guide })
  hl(0, "IblIndent", { fg = c.indent_guide })
  hl(0, "IblWhitespace", { fg = c.indent_guide })
  hl(0, "IblScope", { fg = c.accent })

  -- =========================================================================
  -- Bookmarks & Bqf
  -- =========================================================================
  hl(0, "BookmarkSign", { fg = c.accent })
  hl(0, "BookmarkAnnotationSign", { fg = c.yellow })
  hl(0, "BookmarkLine", { link = "Visual" })
  hl(0, "BookmarkAnnotationLine", { link = "Visual" })

  hl(0, "BqfPreviewBorder", { link = "FloatBorder" })
  hl(0, "BqfPreviewRange", { link = "Visual" })

  -- =========================================================================
  -- Cmp (Auto-completion)
  -- =========================================================================
  hl(0, "CmpItemAbbrDeprecated", { fg = c.fg_gutter, strikethrough = true })
  hl(0, "CmpItemAbbrMatch", { fg = c.accent, bold = true })
  hl(0, "CmpItemAbbrMatchFuzzy", { fg = c.teal })
  hl(0, "CmpDocumentation", { fg = c.fg, bg = c.bg_popup })
  hl(0, "CmpDocumentationBorder", { fg = c.border, bg = c.bg_popup })
  hl(0, "CmpItemAbbr", { fg = c.fg })
  hl(0, "CmpItemMenu", { fg = c.comment })
  hl(0, "CmpItemKind", { fg = c.fg_dark })
  hl(0, "CmpItemKindDefault", { fg = c.fg_dark })
  hl(0, "CmpItemKindFunction", { fg = c["function"] })
  hl(0, "CmpItemKindMethod", { fg = c["function"] })
  hl(0, "CmpItemKindConstructor", { fg = c.constructor })
  hl(0, "CmpItemKindClass", { fg = c.type })
  hl(0, "CmpItemKindEnum", { fg = c.type })
  hl(0, "CmpItemKindEvent", { fg = c.orange })
  hl(0, "CmpItemKindInterface", { fg = c.type })
  hl(0, "CmpItemKindStruct", { fg = c.type })
  hl(0, "CmpItemKindVariable", { fg = c.variable })
  hl(0, "CmpItemKindField", { fg = c.property })
  hl(0, "CmpItemKindProperty", { fg = c.property })
  hl(0, "CmpItemKindEnumMember", { fg = c.constant })
  hl(0, "CmpItemKindConstant", { fg = c.constant })
  hl(0, "CmpItemKindKeyword", { fg = c.keyword })
  hl(0, "CmpItemKindModule", { fg = c.yellow })
  hl(0, "CmpItemKindValue", { fg = c.magenta })
  hl(0, "CmpItemKindUnit", { fg = c.orange })
  hl(0, "CmpItemKindText", { fg = c.fg })
  hl(0, "CmpItemKindSnippet", { fg = c.accent })
  hl(0, "CmpItemKindFile", { fg = c.fg })
  hl(0, "CmpItemKindFolder", { fg = c.blue1 })
  hl(0, "CmpItemKindColor", { fg = c.fg })
  hl(0, "CmpItemKindReference", { fg = c.magenta })
  hl(0, "CmpItemKindOperator", { fg = c.operator })
  hl(0, "CmpItemKindTypeParameter", { fg = c.type })

  -- =========================================================================
  -- Navic (Breadcrumbs)
  -- =========================================================================
  hl(0, "NavicIconsFile", { fg = c.fg })
  hl(0, "NavicIconsModule", { fg = c.yellow })
  hl(0, "NavicIconsNamespace", { fg = c.type })
  hl(0, "NavicIconsPackage", { fg = c.fg })
  hl(0, "NavicIconsClass", { fg = c.type })
  hl(0, "NavicIconsMethod", { fg = c["function"] })
  hl(0, "NavicIconsProperty", { fg = c.property })
  hl(0, "NavicIconsField", { fg = c.property })
  hl(0, "NavicIconsConstructor", { fg = c.constructor })
  hl(0, "NavicIconsEnum", { fg = c.type })
  hl(0, "NavicIconsInterface", { fg = c.type })
  hl(0, "NavicIconsFunction", { fg = c["function"] })
  hl(0, "NavicIconsVariable", { fg = c.variable })
  hl(0, "NavicIconsConstant", { fg = c.constant })
  hl(0, "NavicIconsString", { fg = c.string })
  hl(0, "NavicIconsNumber", { fg = c.number })
  hl(0, "NavicIconsBoolean", { fg = c.boolean })
  hl(0, "NavicIconsArray", { fg = c.orange })
  hl(0, "NavicIconsObject", { fg = c.orange })
  hl(0, "NavicIconsKey", { fg = c.keyword })
  hl(0, "NavicIconsKeyword", { fg = c.keyword })
  hl(0, "NavicIconsNull", { fg = c.constant })
  hl(0, "NavicIconsEnumMember", { fg = c.constant })
  hl(0, "NavicIconsStruct", { fg = c.type })
  hl(0, "NavicIconsEvent", { fg = c.orange })
  hl(0, "NavicIconsOperator", { fg = c.operator })
  hl(0, "NavicIconsTypeParameter", { fg = c.type })
  hl(0, "NavicText", { fg = c.fg_dark })
  hl(0, "NavicSeparator", { fg = c.fg_gutter })

  -- =========================================================================
  -- Lazy.nvim
  -- =========================================================================
  hl(0, "LazyH1", { fg = c.bg, bg = c.accent, bold = true })
  hl(0, "LazyButton", { fg = c.fg, bg = c.bg_surface })
  hl(0, "LazyButtonActive", { fg = c.bg, bg = c.accent, bold = true })
  hl(0, "LazySpecial", { fg = c.accent })

  -- =========================================================================
  -- SymbolOutline
  -- =========================================================================
  hl(0, "SymbolsOutlineConnector", { fg = c.accent })

  -- =========================================================================
  -- nvim-notify
  -- =========================================================================
  for _, level in ipairs {
    { "ERROR", c.error },
    { "WARN", c.warning },
    { "INFO", c.info },
    { "DEBUG", c.comment },
    { "TRACE", c.purple },
  } do
    local name, fg = level[1], level[2]
    hl(0, "Notify" .. name .. "Border", { fg = fg })
    hl(0, "Notify" .. name .. "Icon", { fg = fg })
    hl(0, "Notify" .. name .. "Title", { fg = fg, bold = true })
    hl(0, "Notify" .. name .. "Body", { fg = c.fg, bg = c.bg })
  end

  -- =========================================================================
  -- TreesitterContext
  -- =========================================================================
  hl(0, "TreesitterContext", { bg = c.bg_surface })
  hl(0, "TreesitterContextLineNumber", { fg = c.accent, bg = c.bg_surface })

  -- =========================================================================
  -- Hop & Flash (Motion Plugins)
  -- =========================================================================
  hl(0, "HopNextKey", { fg = c.accent, bold = true })
  hl(0, "HopNextKey1", { fg = c.blue2, bold = true })
  hl(0, "HopNextKey2", { fg = c.teal })
  hl(0, "HopUnmatched", { fg = c.fg_inactive })
  hl(0, "HopPreview", { fg = c.yellow })

  hl(0, "FlashMatch", { fg = c.fg, bg = c.bg_search })
  hl(0, "FlashCurrent", { fg = c.bg, bg = c.yellow, bold = true })
  hl(0, "FlashLabel", { fg = c.bg, bg = c.accent, bold = true })
  hl(0, "FlashBackdrop", { fg = c.fg_inactive })
  hl(0, "FlashPrompt", { fg = c.accent, bg = c.bg_dark, bold = true })

  -- =========================================================================
  -- Crates
  -- =========================================================================
  hl(0, "CratesNvimLoading", { fg = c.info })
  hl(0, "CratesNvimVersion", { fg = c.info })
end

return theme
