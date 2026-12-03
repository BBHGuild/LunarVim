# Keybindings

LunarVim configures ergonomic default keybindings organized around the `<leader>` key (`Space`), cross-mode IDE shortcuts, and interactive menus via `which-key.nvim`.

To search through all active keybindings at runtime, press:
```text
<leader>sk
```
or open the Which-Key menu by pressing `<leader>` in Normal mode (or `<M-Space>` in Insert or Terminal mode).

---

## Essential Navigation & Operations

| Key | Mode | Description |
| :--- | :--- | :--- |
| `jj` | Insert | Fast escape to Normal mode |
| `<leader>r` / `<leader>R` | Normal | Reload LunarVim configuration (`:LvimReload`) |
| `<leader>e` / `<C-e>` | Normal (`<C-e>` also Insert / Visual / Term) | Toggle file explorer (`NvimTree`) |
| `<leader>ww` | Normal | Save current buffer (`:w!`) |
| `<leader>q` | Normal | Confirm and quit current window (`:confirm q`) |
| `<leader>c` / `<leader>bc` | Normal | Close current buffer (`:BufferKill`) |
| `<leader>h` | Normal | Clear search highlighting (`:nohlsearch`) |
| `<leader>/` | Normal / Visual | Toggle comment on current line or selection |
| `<A-j>` | Normal / Insert / Visual | Move current line or selection down |
| `<A-k>` | Normal / Insert / Visual | Move current line or selection up |
| `<M-Space>` | Insert / Term | Open `<leader>` menu (Which-Key) |
| `<C-q>` | Normal / Term | Toggle QuickFix window (`]q` / `[q` cycle next/previous item in Normal mode) |
| `<` / `>` | Visual | Indent selection left / right while preserving selection |

---

## Cross-Mode IDE Shortcuts

These shortcuts work consistently across Normal, Insert, Visual, and Terminal modes without requiring you to manually exit Insert or Terminal mode first:

| Key | Mode | Description |
| :--- | :--- | :--- |
| `<C-Tab>` | Normal / Insert / Visual / Term | Instantly toggle between the two most recently used buffers |
| `<C-S-Tab>` | Normal / Insert / Visual / Term | Open Telescope buffer picker ordered by most recent usage (MRU) |
| `<C-e>` | Normal / Insert / Visual / Term | Toggle file explorer (`NvimTree`) |
| `<C-p>` | Normal / Insert / Visual / Term | Find files in project |
| `<M-f>` | Normal / Insert / Visual / Term | Search recent files (`oldfiles`) |
| `<C-s>` | Normal / Insert / Visual / Term | Live grep text in project |
| `<C-g>` | Normal / Insert / Visual / Term | Toggle Lazygit |
| `<C-t>` | Normal / Insert / Visual / Term | Open new terminal buffer in current project/submodule root |
| `<M-H>` / `<M-L>` | Normal / Insert / Visual / Term | Reorder current buffer left / right in Bufferline |
| `<M-Space>` | Insert / Term | Open `<leader>` menu (Which-Key) |

---

## Buffer Navigation (Top Bar)

| Key | Mode | Description |
| :--- | :--- | :--- |
| `<S-l>` / `L` | Normal | Switch to next buffer (`BufferLineCycleNext`) |
| `<S-h>` / `H` | Normal | Switch to previous buffer (`BufferLineCyclePrev`) |
| `]b` / `[b` | Normal | Jump to next / previous buffer (`:bnext` / `:bprevious`) |
| `<M-H>` / `<M-L>` | Normal / Insert / Visual / Term | Move (reorder) current buffer left / right (`BufferLineMovePrev` / `BufferLineMoveNext`) |
| `<C-Tab>` | Normal / Insert / Visual / Term | Instantly switch between the two most recently used buffers |
| `<C-S-Tab>` | Normal / Insert / Visual / Term | Open Telescope buffer picker sorted by most recent usage (MRU) |
| `<leader>b` | Normal | Open Buffers menu in Which-Key (`j` pick, `f` find, `b`/`n` prev/next, `c` close, `e` pick close, `h`/`l` close left/right, `D`/`L` sort) |
| `<leader>br` | Normal | Rename current terminal buffer tab (`:TerminalRename`) |

---

## Window Management & Navigation

Window navigation avoids `<C-j>`, `<C-k>`, and `<C-l>` in Normal mode so it stays conflict-free with host IDE shortcuts (such as Antigravity 2.0).

| Key | Mode | Description |
| :--- | :--- | :--- |
| `]w` / `[w` | Normal | Cycle to next / previous window |
| `<leader>w` | Normal | Open Window menu in Which-Key (`w` save, `h`, `j`, `k`, `l`, `n`, `p`, `s`, `v`, `c`, `o`, `=`) |
| `<C-w>h` / `j` / `k` / `l` | Normal / Term | Move cursor to left / lower / upper / right window |
| `<C-w>w` / `p` / `c` | Normal / Term | Cycle next window / jump to previous window / close window |
| `<C-Up>` / `<C-Down>` | Normal / Term | Resize split height (-2 / +2) |
| `<C-Left>` / `<C-Right>` | Normal / Term | Resize split width (-2 / +2) (on macOS, `<A-Left>` / `<A-Right>` also resize width in Normal mode) |

---

## Fuzzy Finding (Telescope)

| Key | Mode | Action |
| :--- | :--- | :--- |
| `<leader>f` / `<C-p>` | Normal (`<C-p>` cross-mode) | Find files in project root |
| `<leader>sf` | Normal | Find files (`Telescope find_files`) |
| `<leader>st` / `<C-s>` | Normal (`<C-s>` cross-mode) | Live grep text in project |
| `<leader>bf` / `<C-S-Tab>` | Normal (`<C-S-Tab>` cross-mode) | Search open buffers (MRU order) |
| `<leader>sr` / `<M-f>` | Normal (`<M-f>` cross-mode) | Search recent files (`oldfiles`) |
| `<leader>sb` | Normal | Checkout git branches (`Telescope git_branches`) |
| `<leader>sk` | Normal | Search keymaps |
| `<leader>sc` | Normal | Search colorschemes (with live preview) |
| `<leader>sh` | Normal | Search Neovim `:help` tags |
| `<leader>sH` | Normal | Search highlight groups |
| `<leader>sC` | Normal | Search commands |
| `<leader>sR` | Normal | Search registers |
| `<leader>sM` | Normal | Search man pages |
| `<leader>sl` | Normal | Resume last Telescope search |

---

## Language Server Protocol (LSP)

Buffer-local bindings are activated whenever an LSP client attaches to the current buffer:

| Key | Mode | Action |
| :--- | :--- | :--- |
| `K` | Normal | Show hover documentation in rounded popup (press twice to enter popup) |
| `gd` | Normal | Go to definition (`vim.lsp.buf.definition()`) |
| `gD` | Normal | Go to declaration (`vim.lsp.buf.declaration()`) |
| `gr` | Normal | Find references (`vim.lsp.buf.references()`) |
| `gI` | Normal | Go to implementation (`vim.lsp.buf.implementation()`) |
| `gs` | Normal | Show signature help (`vim.lsp.buf.signature_help()`) |
| `gl` | Normal | Show line diagnostics floating window |
| `[d` / `]d` | Normal | Jump to previous / next diagnostic (Neovim built-in) |
| `<leader>la` | Normal / Visual | Code actions |
| `<leader>ld` / `<leader>lw` | Normal | Buffer diagnostics / workspace diagnostics (Telescope) |
| `<leader>lf` | Normal | Format document |
| `<leader>li` / `<leader>lI` | Normal | LSP server info (`:LspInfo`) / Mason UI (`:Mason`) |
| `<leader>lj` / `<leader>lk` | Normal | Next / previous diagnostic |
| `<leader>ll` | Normal | Run CodeLens action |
| `<leader>lq` | Normal | Send diagnostics to location list |
| `<leader>lr` | Normal | Rename symbol under cursor |
| `<leader>ls` / `<leader>lS` | Normal | Document symbols / workspace symbols (Telescope) |
| `<leader>le` | Normal | Search Quickfix list (Telescope) |

---

## Autocompletion (`nvim-cmp`)

| Key | Mode | Action |
| :--- | :--- | :--- |
| `<C-Space>` | Insert | Manually trigger autocompletion popup |
| `<CR>` | Insert | Confirm selected completion item |
| `<C-y>` | Insert / Cmdline | Confirm selected completion item |
| `<C-e>` | Insert | Abort / dismiss completion menu |
| `<C-j>` / `<Down>` | Insert (`<C-j>` also Cmdline) | Select next item |
| `<C-k>` / `<Up>` | Insert (`<C-k>` also Cmdline) | Select previous item |
| `<Tab>` | Insert / Select | Next completion item or expand/jump to next snippet placeholder |
| `<S-Tab>` | Insert / Select | Previous completion item or jump to previous snippet placeholder |
| `<C-d>` | Insert | Scroll documentation window up (`scroll_docs(-4)`) |
| `<C-f>` | Insert | Scroll documentation window down (`scroll_docs(4)`) |

---

## Git Operations (`gitsigns.nvim`, Lazygit & Telescope)

| Key | Mode | Action |
| :--- | :--- | :--- |
| `<leader>gg` / `<C-g>` | Normal (`<C-g>` cross-mode) | Toggle Lazygit |
| `<leader>gj` / `<leader>gk` | Normal | Jump to next / previous git hunk |
| `<leader>gl` / `<leader>gL` | Normal | Blame current line / full line blame |
| `<leader>gp` | Normal | Preview git hunk inline |
| `<leader>gr` | Normal / Visual | Reset current hunk |
| `<leader>gR` | Normal | Reset entire buffer |
| `<leader>gs` | Normal / Visual | Stage current hunk |
| `<leader>gu` | Normal | Undo last stage hunk |
| `<leader>gd` | Normal | Toggle git diff split against `HEAD` |
| `<leader>go` | Normal | Open changed files (`Telescope git_status`) |
| `<leader>gb` | Normal | Checkout git branch (`Telescope git_branches`) |
| `<leader>gc` | Normal | Browse/checkout git commits (`Telescope git_commits`) |
| `<leader>gC` | Normal | Browse/checkout git commits for current file (`Telescope git_bcommits`) |

---

## Terminal (`toggleterm.nvim`)

| Key | Mode | Action |
| :--- | :--- | :--- |
| `<C-\>` | Normal / Insert / Term | Toggle floating terminal |
| `<M-1>` | Normal / Term | Toggle horizontal terminal |
| `<M-2>` | Normal / Term | Toggle vertical terminal |
| `<M-3>` | Normal / Term | Toggle floating terminal |
| `<C-\><C-n>`, `<S-Esc>`, `<C-Esc>`, `<M-Esc>` | Term | Exit Terminal mode to Normal mode |
| `<leader>br` | Normal | Rename current terminal tab (`:TerminalRename`) |
