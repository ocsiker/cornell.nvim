local config = require("cornell.config")
local note = require("cornell.note")
local parser = require("cornell.parser")
local util = require("cornell.util")

local M = {}

---@type table<integer, {win:integer, saved:table, modifiable:boolean, group:integer}>
local sessions = {}
local keys = { "<Tab>", "]]", "[[", "q" }
local fold_opts = { "foldmethod", "foldenable", "foldminlines", "foldtext", "foldlevel" }

function M.active(buf)
  return sessions[buf] ~= nil
end

function M.foldtext()
  return "    ··· <Tab> để xem đáp án ···"
end

local function stop(buf)
  local s = sessions[buf]
  if not s then
    return
  end
  sessions[buf] = nil
  pcall(vim.api.nvim_del_augroup_by_id, s.group)
  if vim.api.nvim_buf_is_valid(buf) then
    vim.bo[buf].modifiable = s.modifiable
    for _, key in ipairs(keys) do
      pcall(vim.keymap.del, "n", key, { buffer = buf })
    end
  end
  if vim.api.nvim_win_is_valid(s.win) and vim.api.nvim_win_get_buf(s.win) == buf then
    vim.api.nvim_win_call(s.win, function()
      vim.cmd("normal! zE")
    end)
    for name, value in pairs(s.saved) do
      vim.api.nvim_set_option_value(name, value, { win = s.win, scope = "local" })
    end
  end
end

--- Tính lần ôn kế tiếp
function M.schedule(count, remembered)
  local intervals = config.options.intervals
  count = remembered and count + 1 or 0
  return count, util.date(intervals[math.min(count + 1, #intervals)])
end

function M.rate(buf, remembered)
  local modified = vim.bo[buf].modified
  local meta = parser.meta(vim.api.nvim_buf_get_lines(buf, 0, -1, false))
  local count, next_review = M.schedule(tonumber(meta.review_count) or 0, remembered)
  note.set_meta(buf, { { "review_count", count }, { "next_review", next_review } })
  if modified then
    util.info("Ôn lại ngày " .. next_review .. ". File còn thay đổi chưa lưu, nhớ :w")
  else
    vim.api.nvim_buf_call(buf, function()
      vim.cmd("silent update")
    end)
    util.info("Ôn lại ngày " .. next_review)
  end
end

function M.finish(buf)
  stop(buf)
  vim.ui.select({ "Nhớ tốt", "Chưa nhớ", "Bỏ qua (không đổi lịch)" }, { prompt = "Kết quả ôn tập" }, function(_, index)
    if (index == 1 or index == 2) and vim.api.nvim_buf_is_valid(buf) then
      M.rate(buf, index == 1)
    end
  end)
end

function M.start()
  local buf, doc = note.current()
  if not buf then
    return
  end
  if sessions[buf] then
    return M.finish(buf)
  end
  if #doc.cues == 0 then
    return util.warn("Ghi chú chưa có cue nào để ôn")
  end
  -- Ô Summary sẽ làm lộ đáp án
  require("cornell.layout").close()

  local win = vim.api.nvim_get_current_win()
  local s = { win = win, saved = {}, modifiable = vim.bo[buf].modifiable }
  for _, name in ipairs(fold_opts) do
    s.saved[name] = vim.wo[win][name]
  end
  local function set(name, value)
    vim.api.nvim_set_option_value(name, value, { win = win, scope = "local" })
  end
  set("foldmethod", "manual")
  set("foldenable", true)
  set("foldminlines", 0)
  set("foldlevel", 0)
  set("foldtext", "v:lua.require'cornell.review'.foldtext()")
  vim.cmd("normal! zE")

  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local function hide(first, last)
    while last >= first and lines[last]:match("^%s*$") do
      last = last - 1
    end
    if last >= first then
      vim.cmd(("%d,%dfold"):format(first, last))
      return true
    end
  end
  for _, cue in ipairs(doc.cues) do
    hide(cue.line + 1, cue.last)
  end
  if doc.summary then
    hide(doc.summary + 1, doc.summary_last)
  end
  vim.cmd("normal! zM")
  vim.bo[buf].modifiable = false
  sessions[buf] = s

  -- Các mốc có thể mở đáp án: từng cue, rồi tới Summary
  local stops = {}
  for _, cue in ipairs(doc.cues) do
    table.insert(stops, { line = cue.line, last = cue.last })
  end
  if doc.summary then
    table.insert(stops, { line = doc.summary, last = doc.summary_last })
  end

  local function map(key, fn, desc)
    vim.keymap.set("n", key, fn, { buffer = buf, nowait = true, desc = desc })
  end
  map("<Tab>", function()
    local row = vim.api.nvim_win_get_cursor(0)[1]
    for _, item in ipairs(stops) do
      if row >= item.line and row <= item.last then
        if item.last > item.line and vim.fn.foldlevel(item.line + 1) > 0 then
          vim.cmd(("%dfold%s"):format(item.line + 1, vim.fn.foldclosed(item.line + 1) > 0 and "open" or "close"))
          vim.api.nvim_win_set_cursor(0, { item.line, 0 })
        end
        return
      end
    end
  end, "Mở/che đáp án")
  map("]]", function()
    local row = vim.api.nvim_win_get_cursor(0)[1]
    for _, item in ipairs(stops) do
      if item.line > row then
        return vim.api.nvim_win_set_cursor(0, { item.line, 0 })
      end
    end
  end, "Cue sau")
  map("[[", function()
    local row = vim.api.nvim_win_get_cursor(0)[1]
    for i = #stops, 1, -1 do
      if stops[i].line < row then
        return vim.api.nvim_win_set_cursor(0, { stops[i].line, 0 })
      end
    end
  end, "Cue trước")
  map("q", function()
    M.finish(buf)
  end, "Kết thúc ôn tập")

  s.group = vim.api.nvim_create_augroup("cornell_review_" .. buf, { clear = true })
  vim.api.nvim_create_autocmd("BufWinLeave", {
    group = s.group,
    buffer = buf,
    callback = function()
      stop(buf)
    end,
  })

  vim.api.nvim_win_set_cursor(win, { doc.cues[1].line, 0 })
  util.info("Ôn tập: <Tab> mở/che, ]] và [[ chuyển cue, q kết thúc")
end

--- Danh sách ghi chú đến hạn, quá hạn lâu nhất lên đầu
function M.list_due()
  local today, due = util.date(), {}
  for _, path in ipairs(require("cornell.picker").files()) do
    local ok, lines = pcall(vim.fn.readfile, path, "", 60)
    local meta = ok and parser.meta(lines) or {}
    if meta.next_review and meta.next_review:match("^%d%d%d%d%-%d%d%-%d%d$") and meta.next_review <= today then
      table.insert(due, { path = path, date = meta.next_review, title = meta.title or vim.fs.basename(path) })
    end
  end
  table.sort(due, function(a, b)
    return a.date == b.date and a.path < b.path or a.date < b.date
  end)
  return due
end

function M.due()
  local due = M.list_due()
  if #due == 0 then
    return util.info("Không có ghi chú nào đến hạn ôn")
  end
  vim.ui.select(due, {
    prompt = ("Đến hạn ôn (%d)"):format(#due),
    format_item = function(item)
      return item.date .. "  " .. item.title
    end,
  }, function(item)
    if item then
      vim.schedule(function()
        require("cornell.layout").focus_main()
        vim.cmd.edit(vim.fn.fnameescape(item.path))
        if not M.active(vim.api.nvim_get_current_buf()) then
          M.start()
        end
      end)
    end
  end)
end

return M
