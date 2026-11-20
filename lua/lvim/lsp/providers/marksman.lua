local util = require "lspconfig.util"

return {
  -- Avoid crawling massive monorepos (which blocks marksman initialization);
  -- only use folder mode when .marksman.toml is explicitly present, otherwise
  -- run in fast single-file mode so documentSymbol is available immediately.
  root_dir = function(fname)
    return util.root_pattern ".marksman.toml"(fname)
  end,
  single_file_support = true,
}
