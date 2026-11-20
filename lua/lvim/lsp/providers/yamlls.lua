local ok, schemastore = pcall(require, "schemastore")

local opts = {
  settings = {
    yaml = {
      hover = true,
      completion = true,
      validate = true,
      schemaStore = {
        enable = not ok,
        url = ok and "" or "https://www.schemastore.org/api/json/catalog.json",
      },
      schemas = ok and schemastore.yaml.schemas() or {},
    },
  },
}

return opts
