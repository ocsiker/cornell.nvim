local M = {}

local actions = {
  new = { "Tạo ghi chú", function(arg) require("cornell.note").new(arg) end },
  cue = { "Tạo cue mới", function(arg) require("cornell.note").cue(arg) end },
  edit = { "Sửa cue", function(arg) require("cornell.note").edit_cue(arg) end },
  summary = { "Tới/thêm Summary", function() require("cornell.note").summary() end },
  toggle = { "Bật/tắt layout", function() require("cornell.layout").toggle() end },
  info = { "Hiện/ẩn thông tin đầu file", function() require("cornell.layout").toggle_info() end },
  width = { "Đổi độ rộng cột Cues", function(arg) require("cornell.layout").set_width(arg) end },
  find = { "Tìm ghi chú", function() require("cornell.picker").find() end },
  grep = { "Tìm nội dung", function() require("cornell.picker").grep() end },
  cues = { "Tìm cue", function() require("cornell.picker").cues() end },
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
  if not config.options.completion then
    local function disable(buf)
      local name = vim.fs.normalize(vim.api.nvim_buf_get_name(buf))
      if vim.startswith(name, config.dir() .. "/") then
        vim.b[buf].completion = false
      end
    end
    vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile" }, {
      group = vim.api.nvim_create_augroup("cornell_completion", { clear = true }),
      pattern = "*.md",
      callback = function(ev)
        disable(ev.buf)
      end,
    })
    -- File đã mở trước khi plugin được nạp
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      disable(buf)
    end
  end
  for name, key in pairs(config.options.keys or {}) do
    if key and actions[name] then
      vim.keymap.set("n", key, function()
        actions[name][2]()
      end, { desc = "Cornell: " .. actions[name][1] })
    end
  end
end

return M
