local M = {}

M.defaults = {
  -- Thư mục chứa ghi chú
  dir = "~/notes/cornell",
  -- Tên hai phần chính trong file (heading cấp 2)
  sections = { notes = "Notes", summary = "Summary" },
  -- Khoảng cách giữa các lần ôn, tính bằng ngày
  intervals = { 1, 3, 7, 14, 30 },
  -- Tự mở layout Cornell khi tạo ghi chú mới
  auto_layout = false,
  -- Menu gợi ý từ (blink.cmp) trong ghi chú. Mặc định tắt vì nó chiếm phím Enter
  completion = false,
  -- cue_width, summary_height: số cột/dòng, hoặc tỉ lệ màn hình nếu nhỏ hơn 1 (0.25 = 25%)
  -- hide_info: tự ẩn title, date, tags... khi mở layout
  -- summary: luôn hiện ô Summary khi mở layout
  layout = { cue_width = 32, summary_height = 8, hide_info = true, summary = false },
  -- Đặt keys = false để tắt hết, hoặc đặt từng phím = false
  keys = {
    new = "<leader>kn",
    cue = "<leader>kc",
    edit = "<leader>ke",
    summary = "<leader>ks",
    toggle = "<leader>kk",
    info = "<leader>ki",
    find = "<leader>kf",
    grep = "<leader>kg",
    cues = "<leader>k/",
    review = "<leader>kr",
    due = "<leader>kd",
  },
}

M.options = vim.deepcopy(M.defaults)

function M.setup(opts)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
  -- tbl_deep_extend có thể trộn list cũ và mới, nên lấy nguyên list của người dùng
  if opts and opts.intervals and #opts.intervals > 0 then
    M.options.intervals = opts.intervals
  end
end

function M.dir()
  return vim.fs.normalize(M.options.dir)
end

return M
