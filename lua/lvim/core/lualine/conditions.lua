local window_width_limit = 100

local conditions = {
  hide_in_width = function()
    return vim.o.columns > window_width_limit
  end,
}

return conditions
