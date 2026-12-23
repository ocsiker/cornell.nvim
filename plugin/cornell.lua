if vim.g.loaded_cornell then
  return
end
vim.g.loaded_cornell = true

vim.api.nvim_create_user_command("Cornell", function(cmd)
  require("cornell").command(cmd.args)
end, {
  nargs = "*",
  desc = "Ghi chú Cornell",
  complete = function(lead, line)
    -- Chỉ gợi ý cho tham số đầu tiên
    if line:match("^%s*%S*Cornell%s+%S+%s") then
      return {}
    end
    return vim.tbl_filter(function(name)
      return vim.startswith(name, lead)
    end, require("cornell").subcommands())
  end,
})
