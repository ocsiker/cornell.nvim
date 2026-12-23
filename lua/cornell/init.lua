local M = {}

local actions = {
  new = { "Tạo ghi chú", function(arg) require("cornell.note").new(arg) end },
  cue = { "Thêm/sửa cue", function(arg) require("cornell.note").cue(arg) end },
  summary = { "Tới Summary", function() require("cornell.note").summary() end },
  toggle = { "Bật/tắt layout", function() require("cornell.layout").toggle() end },
  find = { "Tìm ghi chú", function() require("cornell.picker").find() end },
  grep = { "Tìm nội dung", function() require("cornell.picker").grep() end },
  review = { "Ôn tập", function() require("cornell.review").start() end },
  due = { "Đến hạn ôn", function() require("cornell.review").due() end },
}

function M.subcommands()
  local names = vim.tbl_keys(actions)
  table.sort(names)
  return names
end

function M.command(args)
  local name, rest = vim.trim(args or ""):match("^(%S*)%s*(.*)$")
  name = name ~= "" and name or "toggle"
  local action = actions[name]
  if not action then
    return require("cornell.util").warn("Lệnh không có: " .. name .. ". Dùng: " .. table.concat(M.subcommands(), ", "))
  end
  action[2](rest)
end

function M.setup(opts)
  if vim.fn.has("nvim-0.10") == 0 then
    return require("cornell.util").warn("cornell.nvim cần Neovim 0.10 trở lên")
  end
  local config = require("cornell.config")
  config.setup(opts)
  for name, key in pairs(config.options.keys or {}) do
    if key and actions[name] then
      vim.keymap.set("n", key, function()
        actions[name][2]()
      end, { desc = "Cornell: " .. actions[name][1] })
    end
  end
end

return M
