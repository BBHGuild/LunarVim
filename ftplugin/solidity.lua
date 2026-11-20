if vim.bo.buftype ~= "" or vim.api.nvim_buf_get_name(0) == "" then
  return
end
require("lvim.lsp.manager").setup "forge_lsp"
