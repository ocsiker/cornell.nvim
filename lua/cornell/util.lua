local M = {}

function M.info(msg)
  vim.notify(msg, vim.log.levels.INFO, { title = "Cornell" })
end

function M.warn(msg)
  vim.notify(msg, vim.log.levels.WARN, { title = "Cornell" })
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
