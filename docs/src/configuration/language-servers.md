# Language Servers (LSP)

LunarVim configures Neovim's native LSP client through `nvim-lspconfig` and manages binaries through `mason.nvim`.

---

## Automatic Server Installation

By default, LunarVim automatically triggers installation and configuration of the default LSP server when you first open a recognized filetype (e.g., opening a `.py` file automatically installs and attaches `pyright`).

To disable automatic installation and manage servers manually:
```lua
lvim.lsp.installer.setup.automatic_installation = false
```

Manage installed servers interactively using Mason:
```vim
:Mason
```

---

## Overriding Default Language Servers

LunarVim maintains a list of default servers. If multiple servers exist for a language (such as `pyright` vs `pylsp` vs `jedi_language_server`), you can switch by modifying `lvim.lsp.automatic_configuration.skipped_servers`:

```lua
-- Disable default pyright
vim.list_extend(lvim.lsp.automatic_configuration.skipped_servers, { "pyright" })

-- Enable jedi_language_server
lvim.lsp.automatic_configuration.skipped_servers = vim.tbl_filter(function(server)
  return server ~= "jedi_language_server"
end, lvim.lsp.automatic_configuration.skipped_servers)
```

> **Important:** Any modification to `skipped_servers` requires running `:LvimCacheReset` (or restarting with `lvim +LvimCacheReset`) to regenerate the filetype cache templates.

---

## Customizing LSP Server Options

To pass custom initialization options, capabilities, or settings to a specific LSP server, use LunarVim's LSP manager inside `~/.config/lvim/ftplugin/<filetype>.lua`:

```lua
-- ~/.config/lvim/ftplugin/lua.lua
local opts = {
  settings = {
    Lua = {
      diagnostics = {
        globals = { "vim", "lvim" },
      },
      workspace = {
        checkThirdParty = false,
      },
    },
  },
}

require("lvim.lsp.manager").setup("lua_ls", opts)
```

---

## Custom LSP Providers (e.g., Foundry `forge lsp`)

When a language tool provides its own built-in LSP (such as Foundry's `forge lsp` for Solidity), you can register a provider under `lua/lvim/lsp/providers/` (or start it directly using `vim.lsp.start` in a custom `ftplugin`):

```lua
-- Example custom ftplugin using vim.lsp.start directly
local root_dir = vim.fs.root(0, { "foundry.toml", "remappings.txt", ".git" })
if root_dir then
  vim.lsp.start({
    name = "forge-lsp",
    cmd = { "forge", "lsp", "--stdio" },
    root_dir = root_dir,
    capabilities = require("lvim.lsp").common_capabilities(),
  })
end
```

---

## Markdown (`marksman`) Single-File Mode

`markdown` is included in `lvim.lsp.automatic_configuration.skipped_filetypes` to prevent auto-generated templates from attaching competing markdown servers. Instead, LunarVim ships `ftplugin/markdown.lua` paired with `lua/lvim/lsp/providers/marksman.lua`, which starts `marksman` in fast single-file mode by default and only enters workspace/folder mode when a `.marksman.toml` file is present. This avoids crawling large monorepos while keeping outline/document symbols responsive.

---

## Diagnostics & Inspection

- `:LspInfo` — Displays attached LSP clients for the current buffer, root directory, and capabilities.
- `:LspLog` — Opens the active LSP log file (`~/.local/state/lvim/lsp.log`, or `vim.lsp.get_log_path()`).
- `:checkhealth vim.lsp` — Runs Neovim's automated health checks for the LSP subsystem.
- `<leader>la` — Show available code actions.
- `<leader>lf` — Format current document.
- `gl` — Show line diagnostics in a floating window.
