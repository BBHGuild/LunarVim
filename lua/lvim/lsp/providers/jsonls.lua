local ok, schemastore = pcall(require, "schemastore")

local opts = {
  settings = {
    json = {
      schemas = ok and schemastore.json.schemas() or {},
      validate = { enable = true },
    },
  },
}

return opts
