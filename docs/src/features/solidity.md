# Solidity & EVM Development

LunarVim features first-class, high-performance tooling for Ethereum and EVM smart contract engineering.

---

## Native Foundry LSP (`forge lsp`)

Instead of relying on fragile external npm packages (such as `solidity-ls` or `nomad-lsp`), this branch of LunarVim integrates directly with [Foundry's](https://github.com/foundry-rs/foundry) native language server (`forge lsp --stdio`).

### Key Benefits
- **Zero NPM Dependencies**: Eliminates `spawn solc ENOENT` errors and heavy NodeJS runtime dependencies.
- **Accurate Project Context**: Reads `foundry.toml` and `remappings.txt` natively, providing instant resolution of OpenZeppelin, Solmate, and other dependencies.
- **Large-Workspace Memory Guard**: Automatically switches `forge lsp` (`solar-lsp`) to on-demand open-file indexing (`indexing.exclude = { "**" }`, `flychecks = {}`) in repositories with more than 100 `.sol` files outside excluded/dependency folders (such as multi-hundred-PoC collections like `DeFiHackLabs`), preventing multi-gigabyte eager indexing OOM kills while preserving `foundry.toml`, remappings, and transitive import resolution for open files.
- **Position Encoding**: Fully compatible with Neovim 0.10+ and 0.11+ UTF-8/UTF-16 position encodings without telescope deprecation warnings.

### How It Works
When opening any `.sol` file inside a Foundry (or Hardhat) repository, LunarVim automatically detects the project root and starts `forge lsp`:

```lua
-- Handled automatically via ftplugin/solidity.lua
require("lvim.lsp.manager").setup "forge_lsp"
```

LunarVim looks for `forge` on your `PATH`, with fallbacks to `~/.foundry/bin/forge` and `~/.cargo/bin/forge`. If `forge` is not installed yet, install Foundry with:
```bash
curl -L https://foundry.paradigm.xyz | bash
foundryup
```

---

## EVM Trace LSP & Syntax Highlighting

LunarVim includes built-in support for inspecting EVM execution traces (`.trace`, `.traces`, and `*.sol.trace` files):

- **Automatic Filetype Detection**: Files matching `*.trace`, `*.traces`, and `*.sol.trace` are automatically detected as filetype `evm_trace`.
- **Built-in `trace_lsp` Provider**: Opening an `evm_trace` buffer automatically triggers `ftplugin/evm_trace.lua` (`require("lvim.lsp.manager").setup "trace_lsp"`), launching `trace-lsp --stdio` (checking `PATH` and `~/.cargo/bin/trace-lsp`) using `.git` or `foundry.toml` as the project root.
- **Tree-sitter Highlighting**: Built-in Tree-sitter queries (`queries/evm_trace/highlights.scm`) colorize call depth, gas usage, opcodes, revert reasons, addresses, and event logs when the `evm_trace` parser is installed.

### Rounded Hover & Signature Help Popups (`K` / `gs`)

LSP hover (`K`) and signature help (`gs`) popups are configured with rounded borders (`border = "rounded"`) and inherit floating window colors from the active colorscheme (such as emerald accent borders and elevated float backgrounds in `xy-zed` dark and light themes).

---

## Syntax Highlighting (Treesitter)

Ensure Treesitter's Solidity parser is compiled and up to date:
```vim
:TSInstallSync solidity
```

If Treesitter queries ever encounter grammar version mismatches after updating Neovim:
```vim
:TSUpdateSync solidity
```

---

## Formatting & Linting

### Foundry Formatter (`forge fmt`)
To use `forge fmt` as your default formatter, add it to `lvim.lsp.null-ls.formatters`:

```lua
local formatters = require("lvim.lsp.null-ls.formatters")
formatters.setup({
  {
    name = "forge_fmt",
    command = "forge",
    args = { "fmt", "--raw", "-" },
    filetypes = { "solidity" },
  },
})
```

### Solhint Linter
Install `solhint` via Mason (`:Mason`) and register in `config.lua`:

```lua
local linters = require("lvim.lsp.null-ls.linters")
linters.setup({
  { name = "solhint", filetypes = { "solidity" } },
})
```
