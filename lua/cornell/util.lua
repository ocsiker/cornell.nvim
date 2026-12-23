local M = {}

function M.info(msg)
  vim.notify(msg, vim.log.levels.INFO, { title = "Cornell" })
end

function M.warn(msg)
  vim.notify(msg, vim.log.levels.WARN, { title = "Cornell" })
end

local function has_vietnamese()
  if package.loaded["vietnamese"] then
    return true
  end
  -- Đã khai báo trong lazy.nvim nhưng chưa nạp (thường chờ InsertEnter)
  local ok, lazy = pcall(require, "lazy.core.config")
  return ok and lazy.plugins ~= nil and lazy.plugins["vietnamese.nvim"] ~= nil
end

--- vim.ui.input dùng được với vietnamese.nvim. Plugin đó bỏ qua buffer loại "prompt",
--- nên đổi loại của riêng ô nhập này; các ô tìm kiếm khác không bị ảnh hưởng.
function M.input(opts, fn)
  local vietnamese = has_vietnamese()
  if vietnamese then
    -- snacks.input đặt lại loại buffer sau mỗi phím, nên phải khai báo từ lúc mở
    opts = vim.tbl_extend("force", opts, { win = { bo = { buftype = "nofile" } } })
  end
  local before = vim.api.nvim_get_current_buf()
  vim.ui.input(opts, fn)
  -- Các ô nhập khác (dressing...)
  local buf = vim.api.nvim_get_current_buf()
  if vietnamese and buf ~= before and vim.bo[buf].buftype == "prompt" then
    vim.bo[buf].buftype = "nofile"
  end
end

local groups = {
  a = "àáảãạăằắẳẵặâầấẩẫậ",
  e = "èéẻẽẹêềếểễệ",
  i = "ìíỉĩị",
  o = "òóỏõọôồốổỗộơờớởỡợ",
  u = "ùúủũụưừứửữự",
  y = "ỳýỷỹỵ",
  d = "đ",
}
local plain = {}
for ascii, chars in pairs(groups) do
  for char in chars:gmatch("[\194-\244][\128-\191]*") do
    plain[char] = ascii
  end
end

--- Chữ thường, bỏ dấu: "Bộ nhớ SGA" -> "bo nho sga"
function M.plain(text)
  text = vim.fn.tolower(text)
  text = text:gsub("[\194-\244][\128-\191]*", plain)
  -- Dấu tổ hợp (chữ Việt dạng NFD)
  text = text:gsub("\204[\128-\191]", ""):gsub("\205[\128-\175]", "")
  return text
end

--- "Bộ nhớ SGA là gì?" -> "bo-nho-sga-la-gi"
function M.slug(text)
  text = M.plain(text)
  text = text:gsub("[%s%p]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")
  return text ~= "" and text or "note"
end

--- Ngày dạng YYYY-MM-DD, cộng thêm `days` ngày
function M.date(days)
  local now = os.date("*t")
  -- 12 giờ trưa để tránh lệch ngày khi đổi giờ mùa hè
  return os.date("%Y-%m-%d", os.time({ year = now.year, month = now.month, day = now.day + (days or 0), hour = 12 }))
end

return M
