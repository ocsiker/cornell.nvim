local config = require("cornell.config")
local parser = require("cornell.parser")
local util = require("cornell.util")

local M = {}

local function get(buf, from, to)
  return vim.api.nvim_buf_get_lines(buf, from, to, false)
end

--- Bảo đảm đang đứng ở buffer ghi chú, trả về buffer và nội dung đã phân tích
function M.current()
  require("cornell.layout").focus_main()
  local buf = vim.api.nvim_get_current_buf()
  if not parser.is_note(buf) then
    util.warn(("Đây không phải ghi chú Cornell (cần heading '## %s')"):format(config.options.sections.notes))
    return
  end
  return buf, parser.buf(buf)
end

local function template(title)
  local sections = config.options.sections
  return {
    "---",
    'title: "' .. title:gsub('[\\"]', "\\%0") .. '"',
    "date: " .. util.date(),
    "tags: []",
    "review_count: 0",
    "next_review: " .. util.date(config.options.intervals[1]),
    "---",
    "",
    "## " .. sections.notes,
    "",
    "",
    "",
    "## " .. sections.summary,
    "",
    "",
  }
end

local function create(title)
  local dir = config.dir()
  vim.fn.mkdir(dir, "p")
  local base = ("%s/%s-%s"):format(dir, util.date(), util.slug(title))
  local path, n = base .. ".md", 1
  while vim.uv.fs_stat(path) or vim.fn.bufexists(path) == 1 do
    n = n + 1
    path = ("%s-%d.md"):format(base, n)
  end

  require("cornell.layout").focus_main()
  vim.cmd.edit(vim.fn.fnameescape(path))
  vim.api.nvim_buf_set_lines(0, 0, -1, false, template(title))
  vim.bo.filetype = "markdown"
  if config.options.auto_layout then
    require("cornell.layout").open()
  end
  vim.api.nvim_win_set_cursor(0, { parser.buf(0).notes + 2, 0 })
  vim.cmd.startinsert()
end

function M.new(title)
  if title and vim.trim(title) ~= "" then
    return create(vim.trim(title))
  end
  vim.ui.input({ prompt = "Tiêu đề ghi chú: " }, function(input)
    if input and vim.trim(input) ~= "" then
      vim.schedule(function()
        create(vim.trim(input))
      end)
    end
  end)
end

--- Vị trí đặt cue cho đoạn ở dòng `row`: trả về dòng đầu đoạn và cue có sẵn ngay trên nó
function M.target(lines, doc, row)
  local cue = parser.cue_at(doc, row)
  if cue and cue.line == row then
    return row, cue
  end
  local top = doc.fence[row] or row
  while top - 1 > doc.notes and not lines[top - 1]:match("^%s*$") do
    if not doc.fence[top - 1] and lines[top - 1]:match("^#+%s") then
      break
    end
    top = doc.fence[top - 1] or (top - 1)
  end
  local above = top - 1
  while above > doc.notes and lines[above]:match("^%s*$") do
    above = above - 1
  end
  if cue and cue.line == above then
    return top, cue
  end
  return top
end

function M.cue(text)
  local buf, doc = M.current()
  if not buf then
    return
  end
  local row = vim.api.nvim_win_get_cursor(0)[1]
  if row <= doc.notes or row > doc.notes_last then
    return util.warn("Hãy đặt con trỏ trong phần " .. config.options.sections.notes)
  end
  local top, existing = M.target(get(buf, 0, -1), doc, row)

  local function apply(input)
    input = input and vim.trim(input)
    if not input or input == "" or not vim.api.nvim_buf_is_valid(buf) then
      return
    end
    local heading = "### " .. input
    if existing then
      vim.api.nvim_buf_set_lines(buf, existing.line - 1, existing.line, false, { heading })
      return
    end
    local new = { heading }
    if not get(buf, top - 2, top - 1)[1]:match("^%s*$") then
      table.insert(new, 1, "")
    end
    vim.api.nvim_buf_set_lines(buf, top - 1, top - 1, false, new)
  end

  if text and vim.trim(text) ~= "" then
    return apply(text)
  end
  vim.ui.input({ prompt = existing and "Sửa cue: " or "Cue: ", default = existing and existing.text or nil }, apply)
end

function M.summary()
  local buf, doc = M.current()
  if not buf then
    return
  end
  if not doc.summary then
    local lines = get(buf, -2, -1)
    local add = { "## " .. config.options.sections.summary, "", "" }
    if lines[1] ~= "" then
      table.insert(add, 1, "")
    end
    vim.api.nvim_buf_set_lines(buf, -1, -1, false, add)
    doc = parser.buf(buf)
  end
  local lines = get(buf, 0, -1)
  local row = doc.summary_last
  while row > doc.summary and lines[row]:match("^%s*$") do
    row = row - 1
  end
  if row == doc.summary then
    -- Chưa có nội dung: đứng ở dòng trống thứ hai sau heading
    while doc.summary_last < doc.summary + 2 do
      vim.api.nvim_buf_set_lines(buf, doc.summary_last, doc.summary_last, false, { "" })
      doc.summary_last = doc.summary_last + 1
    end
    row = doc.summary + 2
  end
  vim.cmd("normal! m'")
  local win = require("cornell.layout").summary_win() or 0
  if win ~= 0 then
    vim.api.nvim_set_current_win(win)
  end
  vim.api.nvim_win_set_cursor(win, { row, 0 })
  vim.cmd("startinsert!")
end

--- Ghi các trường vào frontmatter của buffer
function M.set_meta(buf, fields)
  local lines = get(buf, 0, -1)
  local close = parser.parse(lines).frontmatter
  if not close then
    vim.api.nvim_buf_set_lines(buf, 0, 0, false, { "---", "---", "" })
    lines, close = get(buf, 0, -1), 2
  end
  for _, field in ipairs(fields) do
    local new, done = ("%s: %s"):format(field[1], field[2]), false
    for i = 2, close - 1 do
      if lines[i]:match("^([%w_]+):") == field[1] then
        vim.api.nvim_buf_set_lines(buf, i - 1, i, false, { new })
        done = true
        break
      end
    end
    if not done then
      vim.api.nvim_buf_set_lines(buf, close - 1, close - 1, false, { new })
      lines, close = get(buf, 0, -1), close + 1
    end
  end
end

return M
