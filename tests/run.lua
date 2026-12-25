-- Chạy: nvim --clean --headless -u NONE -l tests/run.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.cmd("runtime plugin/cornell.lua")
local dir = vim.fn.tempname()
vim.g.mapleader = " "
require("cornell").setup({ dir = dir })
vim.o.swapfile = false
vim.cmd("filetype on")
vim.notify = function() end

local parser, util, review = require("cornell.parser"), require("cornell.util"), require("cornell.review")
local count, failed = 0, 0
local function eq(name, got, want)
  count = count + 1
  if not vim.deep_equal(got, want) then
    failed = failed + 1
    print(("LỖI %s\n  nhận: %s\n  cần:  %s"):format(name, vim.inspect(got), vim.inspect(want)))
  end
end
local function lines() return vim.api.nvim_buf_get_lines(0, 0, -1, false) end
local function at(text)
  for i, l in ipairs(lines()) do
    if l == text then return i end
  end
end
local function feed(keys)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "mx", false)
end
local function cursor_moved()
  vim.v.errmsg = ""
  vim.cmd("silent! doautocmd CursorMoved")
  return vim.v.errmsg
end
local function wait() vim.wait(30, function() return false end) end

-- slug
eq("slug", util.slug("Bộ nhớ SGA là gì? Đổi/Ý"), "bo-nho-sga-la-gi-doi-y")
eq("slug NFD", util.slug("a\204\129b"), "ab")
eq("slug rỗng", util.slug("???"), "note")

-- tạo ghi chú, trùng tên không ghi đè
vim.cmd('Cornell new Oracle "SGA" \\ PGA')
vim.cmd.stopinsert()
eq("title", parser.meta(lines()).title, 'Oracle "SGA" \\ PGA')
local first = vim.api.nvim_buf_get_name(0)
vim.cmd("write")
vim.cmd('Cornell new Oracle "SGA" \\ PGA')
vim.cmd("stopinsert")
eq("tên file không có ngày", vim.fs.basename(first), "oracle-sga-pga.md")
eq("trùng tên", vim.api.nvim_buf_get_name(0):match("%-2%.md$"), "-2.md")
vim.cmd("bwipeout!")
vim.cmd.edit(first)

eq("tắt gợi ý từ", vim.b.completion, false)

-- cue: heading trong khối code không phải cue
vim.api.nvim_buf_set_lines(0, at("## Notes"), at("## Summary") - 1, false, {
  "", "- a", "- b", "", "```sql", "### không phải cue", "", "select 1;", "```", "",
})
local function cue(row, text)
  vim.api.nvim_win_set_cursor(0, { row, 0 })
  require("cornell.note").cue(text)
end
cue(at("- b"), "Một")
eq("cue trên đoạn", at("### Một") + 1, at("- a"))
cue(at("select 1;"), "Hai")
eq("cue trên khối code", at("### Hai") + 1, at("```sql"))
vim.api.nvim_win_set_cursor(0, { at("- b"), 0 })
require("cornell.note").edit_cue("Một sửa")
eq("sửa cue", { at("### Một"), at("### Một sửa") ~= nil }, { nil, true })
eq("danh sách cue", vim.tbl_map(function(c) return c.text end, parser.buf(0).cues), { "Một sửa", "Hai" })
vim.cmd("write")
local saved = lines()
cue(at("- b"), "Mới")
eq("đoạn đã có cue thì mở mục mới", vim.list_slice(lines(), at("- b"), at("### Hai")), { "- b", "", "### Mới", "", "", "### Hai" })
wait()
vim.cmd("stopinsert")
eq("con trỏ dưới cue mới", vim.api.nvim_win_get_cursor(0)[1], at("### Mới") + 1)
vim.api.nvim_buf_set_lines(0, 0, -1, false, saved)
local function cues()
  return vim.tbl_map(function(c) return c.text end, parser.buf(0).cues)
end
for _, where in ipairs({ 1, at("## Summary"), vim.api.nvim_buf_line_count(0) }) do
  cue(where, "Cuối")
  wait()
  vim.cmd("stopinsert")
  eq("tạo cue từ dòng " .. where, { cues(), at("### Cuối") < at("## Summary") }, { { "Một sửa", "Hai", "Cuối" }, true })
  vim.api.nvim_buf_set_lines(0, 0, -1, false, saved)
end
-- từ ô Summary và từ cửa sổ khác, khi mở layout
local note_win = vim.api.nvim_get_current_win()
vim.cmd("Cornell toggle")
for _, go in ipairs({ "Cornell summary", "wincmd h", "botright new" }) do
  vim.api.nvim_win_set_cursor(note_win, { at("## Summary") - 1, 0 })
  vim.cmd(go)
  vim.cmd("Cornell cue Cuối")
  wait()
  vim.cmd("stopinsert")
  eq("tạo cue sau " .. go, { vim.api.nvim_get_current_win(), cues() }, { note_win, { "Một sửa", "Hai", "Cuối" } })
  vim.api.nvim_buf_set_lines(0, 0, -1, false, saved)
end
vim.cmd("Cornell toggle")
vim.cmd("only")

-- layout
local main = vim.api.nvim_get_current_win()
vim.cmd("Cornell toggle")
eq("chỉ có Cues và Notes", #vim.api.nvim_tabpage_list_wins(0), 2)
eq("giữ focus", vim.api.nvim_get_current_win(), main)
vim.cmd("wincmd h")
--- Mỗi cue phải cùng hàng màn hình với heading của nó
local function misaligned()
  local bad, info = {}, vim.fn.getwininfo(vim.fn.win_getid(1))[1]
  local text = vim.api.nvim_buf_get_lines(info.bufnr, 0, -1, false)
  for _, c in ipairs(parser.buf(vim.api.nvim_win_get_buf(main)).cues) do
    local row = vim.fn.screenpos(main, c.line, 1).row
    if row > 0 and not vim.startswith(text[row - info.winrow - info.winbar + 1] or "", "▸ " .. c.text:sub(1, 5)) then
      table.insert(bad, c.text)
    end
  end
  return bad
end
eq("cue thẳng hàng", misaligned(), {})
eq("đủ cue", #vim.tbl_filter(function(l) return l ~= "" end, lines()), 2)
feed("jj")
feed("<CR>")
eq("nhảy tới note", vim.api.nvim_get_current_line(), "### Hai")
vim.api.nvim_buf_set_lines(0, at("- a"), at("- a"), false, { ("chữ dài "):rep(80) })
vim.cmd("redraw")
cursor_moved()
eq("thẳng hàng khi dòng dài", misaligned(), {})
vim.api.nvim_buf_set_lines(0, at("- a"), at("- a") + 1, false, {})
-- plugin khác ẩn dòng mà không phát sự kiện (render-markdown ẩn rào ```)
wait()
local other = vim.api.nvim_create_namespace("other")
vim.wo[main].conceallevel = 2
vim.api.nvim_buf_set_extmark(0, other, at("- a") - 1, 0, { end_row = at("- a") - 1, conceal_lines = "" })
vim.cmd("redraw!")
wait()
eq("thẳng hàng khi plugin khác ẩn dòng", misaligned(), {})
vim.api.nvim_buf_clear_namespace(0, other, 0, -1)
eq("wrap", require("cornell.layout").wrap("một hai ba bốn năm", 7, 2), { "một hai", "ba bốn…" })
local function height(win)
  return vim.api.nvim_win_text_height(win, { start_row = at("## Summary") - 1, end_row = vim.api.nvim_buf_line_count(0) - 1 }).all
end
vim.api.nvim_set_current_win(main)
eq("ẩn Summary khi chưa mở ô", height(main), 0)
vim.wo[main].conceallevel = 0
cursor_moved()
eq("vẫn ẩn khi plugin khác hạ conceallevel", height(main), 0)
-- heading bị thụt vào vài dấu cách vẫn là heading
local plain_row = at("## Summary")
vim.api.nvim_buf_set_lines(0, plain_row - 1, plain_row, false, { "  ## Summary" })
cursor_moved()
eq("ẩn Summary bị thụt vào", vim.api.nvim_win_text_height(main, { start_row = plain_row - 1 }).all, 0)
vim.api.nvim_buf_set_lines(0, plain_row - 1, plain_row, false, { "## Summary" })
local indented = parser.parse({ "## Notes", " ### a", "x", "    ### code", "   ## Summary" })
eq("cue bị thụt vào", { #indented.cues, indented.cues[1].text, indented.summary }, { 1, "a", 5 })
-- khối code gõ dở không làm Summary hiện ra
local typing = parser.parse({ "## Notes", "### a", "```java", "x", "## Summary", "s" })
eq("khối code chưa đóng", { typing.notes_last, typing.summary, typing.summary_last }, { 4, 5, 6 })
local closed = parser.parse({ "## Notes", "```", "## Summary", "```", "## Summary", "s" })
eq("## Summary trong khối code đã đóng", closed.summary, 5)
local twice = parser.parse({ "## Notes", "x", "  ## Summary", "a", "## Summary", "b" })
eq("Summary bị lặp", { twice.summary, twice.summary_last }, { 3, 6 })
-- nối dòng ở cuối Notes không kéo Summary lên
local whole = lines()
vim.api.nvim_win_set_cursor(main, { at("## Summary") - 1, 0 })
feed("J")
feed("A<Del><Del><Esc>")
eq("J và Delete giữ nguyên Summary", lines(), whole)
vim.api.nvim_win_set_cursor(main, { at("### Hai"), 0 })
feed("J")
eq("J ở chỗ khác vẫn nối dòng", #lines(), #whole - 1)
vim.cmd("undo")
-- còn phần khác sau Summary: chỉ ẩn Summary, con trỏ đi qua được cả hai chiều
local total = vim.api.nvim_buf_line_count(0)
vim.api.nvim_buf_set_lines(0, -1, -1, false, { "## Khác", "x" })
vim.api.nvim_win_set_cursor(main, { at("## Summary") - 1, 0 })
cursor_moved()
vim.api.nvim_win_set_cursor(main, { at("## Summary"), 0 })
cursor_moved()
eq("đi xuống qua Summary", vim.api.nvim_get_current_line(), "## Khác")
vim.api.nvim_win_set_cursor(main, { at("## Khác") - 1, 0 })
cursor_moved()
eq("đi lên qua Summary", vim.api.nvim_win_get_cursor(main)[1], at("## Summary") - 1)
vim.api.nvim_buf_set_lines(0, total, -1, false, {})
vim.cmd("Cornell summary")
vim.cmd("stopinsert")
eq("ô Summary nằm dưới cả hai cột", { #vim.api.nvim_tabpage_list_wins(0), vim.api.nvim_win_get_width(0) }, { 3, vim.o.columns })
vim.cmd("Cornell summary")
wait()
eq("bấm lần nữa thì đóng ô Summary", { #vim.api.nvim_tabpage_list_wins(0), vim.api.nvim_get_current_win(), height(main) }, { 2, main, 0 })
vim.cmd("Cornell summary")
vim.cmd("stopinsert")
vim.cmd("quit")
wait()
eq(":q trong ô Summary không đóng layout", { #vim.api.nvim_tabpage_list_wins(0), require("cornell.layout").is_open() }, { 2, true })
vim.api.nvim_set_current_win(main)
vim.cmd("Cornell summary")
vim.cmd("stopinsert")
eq("ẩn Summary bên Notes", height(main), 0)
eq("ô Summary vẫn hiện", height(0) > 0, true)
vim.api.nvim_win_set_cursor(main, { vim.api.nvim_buf_line_count(0), 0 })
vim.api.nvim_set_current_win(main)
cursor_moved()
eq("con trỏ không vào phần ẩn", vim.api.nvim_win_get_cursor(main)[1], at("## Summary") - 1)
vim.cmd("Cornell summary")
vim.cmd("stopinsert")
vim.cmd("stopinsert")
-- thông tin đầu file
local function info_height()
  return vim.api.nvim_win_text_height(main, { start_row = 0, end_row = at("## Notes") - 2 }).all
end
vim.api.nvim_set_current_win(main)
eq("tự ẩn thông tin", info_height(), 0)
vim.api.nvim_win_set_cursor(main, { 1, 0 })
cursor_moved()
eq("gg dừng ở Notes", vim.api.nvim_get_current_line(), "## Notes")
vim.api.nvim_win_set_cursor(main, { at("- b"), 0 })
vim.cmd("Cornell info")
eq("hiện thông tin", { info_height() > 0, vim.api.nvim_win_get_cursor(main)[1], misaligned() }, { true, 1, {} })
vim.cmd("Cornell info")
eq("ẩn lại, về chỗ cũ", { info_height(), vim.api.nvim_get_current_line(), misaligned() }, { 0, "- b", {} })
vim.cmd("Cornell summary")
vim.cmd("stopinsert")
eq("vào ô Summary", vim.api.nvim_get_current_win() ~= main, true)
vim.api.nvim_set_current_win(main)
-- CursorMoved có thể chạy trước TextChanged, lúc cột Cues chưa có dòng mới
local summary = at("## Summary")
vim.api.nvim_buf_set_lines(0, summary - 1, summary - 1, false, { "### Ba", "- c", "" })
vim.api.nvim_win_set_cursor(0, { at("- c"), 0 })
eq("thêm cue khi mở layout", cursor_moved(), "")
vim.api.nvim_buf_set_lines(0, at("### Ba") - 1, at("- c") + 1, false, {})
eq("xóa cue khi mở layout", cursor_moved(), "")
vim.cmd("Cornell toggle")
eq("hiện lại Summary", { vim.fn.screenpos(main, at("## Summary"), 1).row > 0, vim.wo[main].conceallevel }, { true, 0 })
eq("tắt layout thì hiện lại thông tin", info_height() > 0, true)
eq("đóng layout", vim.api.nvim_tabpage_list_wins(0), { main })
vim.cmd("Cornell toggle")
vim.cmd("wincmd h")
vim.cmd("close")
wait()
vim.cmd("Cornell toggle")
vim.cmd("wincmd h")
feed("o")
vim.cmd("stopinsert")
eq("o trong cột Cues sang Notes", { vim.api.nvim_get_current_win(), vim.bo.modifiable }, { main, true })
vim.cmd("undo")
vim.cmd("Cornell toggle")
eq("đóng 1 ô thì đóng cả layout", vim.api.nvim_tabpage_list_wins(0), { main })
vim.cmd("write")
vim.cmd("Cornell toggle")
vim.cmd.edit(dir .. "/khac.txt")
wait()
eq("winbar file khác", vim.wo[main].winbar, "")
eq("mở file khác", vim.api.nvim_tabpage_list_wins(0), { main })
vim.cmd.edit(first)

-- ôn tập
vim.api.nvim_buf_set_lines(0, -1, -1, false, { "tóm tắt" })
vim.cmd("write")
local fdm = vim.wo.foldmethod
vim.cmd("Cornell toggle")
eq("winbar Notes", vim.wo[main].winbar, " Notes")
vim.cmd("Cornell review")
eq("trả lại winbar", vim.wo[main].winbar, "")
eq("ôn tập đóng layout", #vim.api.nvim_tabpage_list_wins(0), 1)
eq("che note", vim.fn.foldclosed(at("- a")) > 0, true)
eq("che code", vim.fn.foldclosed(at("select 1;")) > 0, true)
eq("che summary", vim.fn.foldclosed(at("tóm tắt")) > 0, true)
eq("cue vẫn hiện", vim.fn.foldclosed(at("### Hai")), -1)
vim.cmd("Cornell cue Không")
eq("không tạo cue khi đang ôn", #cues(), 2)
feed("<Tab>")
eq("mở đáp án", vim.fn.foldclosed(at("- a")), -1)
eq("cue khác vẫn che", vim.fn.foldclosed(at("select 1;")) > 0, true)
feed("<Tab>")
eq("che lại", vim.fn.foldclosed(at("- a")) > 0, true)
feed("]]")
eq("cue sau", vim.api.nvim_get_current_line(), "### Hai")
vim.ui.select = function(items, _, cb) cb(items[1], 1) end
feed("q")
eq("khôi phục", { vim.wo.foldmethod, vim.bo.modifiable, vim.fn.maparg("q", "n") }, { fdm, true, "" })
local meta = parser.meta(vim.fn.readfile(first))
eq("lịch ôn đã lưu", { meta.review_count, meta.next_review }, { "1", util.date(3) })
eq("chưa nhớ", { review.schedule(4, false) }, { 0, util.date(1) })
eq("tối đa", { review.schedule(20, true) }, { 21, util.date(30) })
vim.cmd("Cornell review")
vim.cmd.edit(dir .. "/khac.txt")
eq("rời file khi đang ôn", vim.bo.modifiable, true)
vim.cmd.edit(first)
eq("quay lại file", { vim.bo.modifiable, vim.wo.foldmethod }, { true, fdm })

-- đến hạn
eq("chưa đến hạn", #review.list_due(), 0)
require("cornell.note").set_meta(0, { { "next_review", util.date(-2) } })
vim.cmd("write")
eq("đến hạn", vim.tbl_map(function(d) return d.path end, review.list_due()), { first })
vim.cmd("enew")
vim.cmd("Cornell due")
wait()
eq("due mở và ôn", { vim.api.nvim_buf_get_name(0), review.active(vim.api.nvim_get_current_buf()) }, { first, true })

-- tìm cue
vim.cmd("silent! only | %bwipeout!")
vim.fn.writefile({ "---", 'title: "Khác"', "---", "## Notes", "### Bộ nhớ đệm", "x", "## Summary" }, dir .. "/khac-nua.md")
vim.cmd.edit(first)
vim.api.nvim_buf_set_lines(0, at("### Hai") - 1, at("### Hai"), false, { "### Hai chưa lưu" })
local found = vim.tbl_map(function(i) return i.cue end, require("cornell.picker").list_cues())
eq("cue ghi chú đang mở đứng đầu", { found[1], found[2], vim.tbl_contains(found, "Bộ nhớ đệm") }, { "Một sửa", "Hai chưa lưu", true })
eq("không lặp", #vim.tbl_filter(function(t) return t == "Một sửa" end, found), 1)
eq("bỏ dấu", util.plain("Bộ nhớ Đệm"), "bo nho dem")
vim.cmd("write | Cornell toggle | wincmd h")
vim.ui.select = function(items, _, cb)
  for i, item in ipairs(items) do
    if item.cue == "Bộ nhớ đệm" then return cb(item, i) end
  end
end
vim.cmd("Cornell cues")
wait()
wait()
eq("nhảy sang ghi chú khác, giữ layout", { vim.api.nvim_get_current_line(), #vim.api.nvim_tabpage_list_wins(0) }, { "### Bộ nhớ đệm", 2 })

-- ô nhập dùng được với vietnamese.nvim
vim.cmd("silent! only | %bwipeout!")
wait()
vim.ui.input = function()
  vim.cmd("botright 1new")
  vim.bo.buftype = "prompt"
end
local function kind()
  util.input({}, function() end)
  local got = vim.bo.buftype
  vim.cmd("bwipeout!")
  return got
end
eq("không có vietnamese.nvim thì giữ nguyên", kind(), "prompt")
package.loaded["vietnamese"] = {}
eq("có vietnamese.nvim", kind(), "nofile")
package.loaded["vietnamese"] = nil
vim.cmd.edit(dir .. "/khac-nua.md")
vim.cmd("Cornell toggle")

-- độ rộng cột Cues
local function cue_width()
  vim.cmd("redraw")
  vim.api.nvim_exec_autocmds("WinResized", {})
  wait()
  return vim.fn.winwidth(vim.fn.win_getid(vim.fn.winnr("$") - 1))
end
eq("độ rộng mặc định", cue_width(), 32)
for _ = 1, 2 do
  vim.cmd("topleft 30vnew")
  wait()
  vim.cmd("close")
end
eq("giữ độ rộng khi đóng cửa sổ bên trái", cue_width(), 32)
vim.cmd("Cornell width 0.25")
eq("tỉ lệ", cue_width(), math.floor(vim.o.columns / 4))
vim.cmd("Cornell width 20")
vim.cmd("Cornell width abc")
eq("số cột", cue_width(), 20)
vim.wait(350, function() return false end)
vim.api.nvim_win_set_width(vim.fn.win_getid(vim.fn.winnr("$") - 1), 26)
cue_width()
vim.cmd("topleft 30vnew")
wait()
vim.cmd("close")
eq("nhớ độ rộng tự kéo", cue_width(), 26)

-- layout.summary = true: luôn có ô Summary
vim.cmd("Cornell toggle")
require("cornell.config").options.layout.summary = true
vim.cmd("Cornell toggle")
eq("tùy chọn luôn hiện Summary", #vim.api.nvim_tabpage_list_wins(0), 3)

vim.fn.delete(dir, "rf")
print(("%d kiểm tra, %d lỗi"):format(count, failed))
os.exit(failed == 0 and 0 or 1)
