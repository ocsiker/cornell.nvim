local config = require("cornell.config")
local parser = require("cornell.parser")
local util = require("cornell.util")

local M = {}

local ns = vim.api.nvim_create_namespace("cornell_layout")
local hide_ns = vim.api.nvim_create_namespace("cornell_hide")
local back_ns = vim.api.nvim_create_namespace("cornell_back")
---@type table<integer, {main:integer, cues:integer, summary:integer?, buf:integer, cue_buf:integer, group:integer}>
local states = {}

local function valid(win)
  return win and vim.api.nvim_win_is_valid(win)
end

local function state()
  return states[vim.api.nvim_get_current_tabpage()]
end

function M.is_open()
  return state() ~= nil
end

--- Đứng ở cửa sổ không phải ghi chú (cây thư mục, file code...) thì về cửa sổ Notes
function M.focus_note()
  local s = state()
  if s and valid(s.main) and not parser.is_note(vim.api.nvim_get_current_buf()) then
    vim.api.nvim_set_current_win(s.main)
  end
end

function M.summary_win()
  local s = state()
  return s and valid(s.summary) and s.summary or nil
end

--- Nếu đang đứng ở cột Cues hoặc ô Summary thì về cửa sổ Notes
function M.focus_main()
  local s = state()
  local win = vim.api.nvim_get_current_win()
  if s and valid(s.main) and (win == s.cues or win == s.summary) then
    vim.api.nvim_set_current_win(s.main)
  end
end

--- Ẩn bớt trong cửa sổ Notes (cần Neovim 0.11): thông tin đầu file và phần Summary
local function hide_parts(s, doc)
  if not s.can_hide then
    return
  end
  local count = vim.api.nvim_buf_line_count(s.buf)
  local ranges = {} -- { dòng đầu, dòng cuối }, tính từ 0

  if not s.show_info and doc.frontmatter and doc.frontmatter < count then
    local last = doc.frontmatter
    -- Ẩn luôn các dòng trống ngay sau frontmatter
    local after = vim.api.nvim_buf_get_lines(s.buf, last, count, false)
    for i, line in ipairs(after) do
      if line:match("%S") then
        last = last + i - 1
        break
      end
    end
    table.insert(ranges, { 0, last - 1 })
  end
  if doc.summary then
    table.insert(ranges, { doc.summary - 1, doc.summary_last - 1 })
  end

  -- Plugin khác có thể hạ conceallevel khi đổi chế độ, làm phần đã ẩn hiện lại
  if #ranges > 0 and vim.wo[s.main].conceallevel < 2 then
    vim.api.nvim_set_option_value("conceallevel", 2, { win = s.main, scope = "local" })
  end

  local current = vim.tbl_map(function(mark)
    return { mark[2], mark[4].end_row }
  end, vim.api.nvim_buf_get_extmarks(s.buf, hide_ns, 0, -1, { details = true }))
  -- Chỉ đặt lại khi vị trí đổi, để không gây vẽ lại liên tục
  if not vim.deep_equal(current, ranges) then
    vim.api.nvim_buf_clear_namespace(s.buf, hide_ns, 0, -1)
    for _, range in ipairs(ranges) do
      vim.api.nvim_buf_set_extmark(s.buf, hide_ns, range[1], 0, { end_row = range[2], conceal_lines = "" })
    end
  end
  -- Không để con trỏ đứng trong phần đang ẩn: đi tiếp theo hướng đang đi, hết chỗ thì quay lại
  local cursor = vim.api.nvim_win_get_cursor(s.main)[1]
  local function skip(row, step)
    local moved = true
    while moved do
      moved = false
      for _, range in ipairs(ranges) do
        if row > range[1] and row <= range[2] + 1 then
          row = step > 0 and range[2] + 2 or range[1]
          moved = true
        end
      end
    end
    return row >= 1 and row <= count and row or nil
  end
  local step = cursor >= (s.last_row or 1) and 1 or -1
  local row = skip(cursor, step) or skip(cursor, -step) or cursor
  if row ~= cursor then
    vim.api.nvim_win_set_cursor(s.main, { row, 0 })
  end
  s.last_row = row
end

--- Cắt chữ theo bề rộng hiển thị, tối đa `max` dòng
function M.wrap(text, width, max)
  local out, line = {}, ""
  local function push(value)
    table.insert(out, value)
  end
  for word in text:gmatch("%S+") do
    local joined = line == "" and word or (line .. " " .. word)
    if vim.fn.strdisplaywidth(joined) <= width then
      line = joined
    else
      if line ~= "" then
        push(line)
      end
      -- Từ dài hơn cả cột
      while vim.fn.strdisplaywidth(word) > width do
        local n = vim.fn.strchars(word)
        while n > 1 and vim.fn.strdisplaywidth(vim.fn.strcharpart(word, 0, n)) > width do
          n = n - 1
        end
        push(vim.fn.strcharpart(word, 0, n))
        word = vim.fn.strcharpart(word, n)
        if n < 1 or word == "" then
          break
        end
      end
      line = word
    end
  end
  if line ~= "" then
    push(line)
  end
  if #out > max then
    out = vim.list_slice(out, 1, max)
    local last = out[max]
    while last ~= "" and vim.fn.strdisplaywidth(last .. "…") > width do
      last = vim.fn.strcharpart(last, 0, vim.fn.strchars(last) - 1)
    end
    out[max] = last .. "…"
  end
  return out
end

--- Vẽ cột Cues sao cho mỗi cue nằm cùng hàng màn hình với heading của nó bên Notes
local function render(s)
  if not (valid(s.main) and valid(s.cues) and vim.api.nvim_win_get_buf(s.main) == s.buf) then
    return
  end
  local doc = parser.buf(s.buf)
  hide_parts(s, doc)
  local info = vim.fn.getwininfo(s.cues)[1]
  local top_row = info.winrow + info.winbar -- hàng màn hình của dòng đầu cột Cues
  local topline = vim.api.nvim_win_call(s.main, function()
    return vim.fn.line("w0")
  end)

  -- Cue đang nhìn thấy, và cue có heading đã trôi lên trên nhưng note vẫn còn hiện
  local shown = {}
  for i, cue in ipairs(doc.cues) do
    local row = vim.fn.screenpos(s.main, cue.line, 1).row
    if row > 0 then
      row = row - top_row + 1
    elseif cue.line < topline and cue.last >= topline then
      row = 1
    end
    if row >= 1 and row <= info.height then
      table.insert(shown, { index = i, row = row, text = cue.text ~= "" and cue.text or "(trống)" })
    end
  end

  local lines, rows = {}, {}
  for i = 1, info.height do
    lines[i] = ""
  end
  local _, active = parser.cue_at(doc, vim.api.nvim_win_get_cursor(s.main)[1])
  local marked = {}
  for i, item in ipairs(shown) do
    local stop = shown[i + 1] and shown[i + 1].row - 1 or info.height
    for row = item.row, stop do
      rows[row] = item.index
    end
    if stop >= item.row then
      for n, text in ipairs(M.wrap(item.text, math.max(info.width - 3, 5), stop - item.row + 1)) do
        lines[item.row + n - 1] = (n == 1 and "▸ " or "  ") .. text
        if item.index == active then
          table.insert(marked, item.row + n - 1)
        end
      end
    end
  end
  if #doc.cues == 0 then
    lines[1] = "(chưa có cue)"
  end
  s.rows = rows
  local drawn = { lines, marked }
  if vim.deep_equal(s.drawn, drawn) then
    return
  end
  s.drawn = drawn

  vim.bo[s.cue_buf].modifiable = true
  vim.api.nvim_buf_set_lines(s.cue_buf, 0, -1, false, lines)
  vim.bo[s.cue_buf].modifiable = false
  vim.api.nvim_buf_clear_namespace(s.cue_buf, ns, 0, -1)
  for _, row in ipairs(marked) do
    vim.api.nvim_buf_set_extmark(s.cue_buf, ns, row - 1, 0, { line_hl_group = "Visual" })
  end
  vim.api.nvim_win_call(s.cues, function()
    vim.fn.winrestview({ topline = 1, lnum = marked[1] or 1, col = 0 })
  end)
end

-- Plugin khác (như render-markdown) có thể ẩn/hiện dòng bên Notes mà không phát sự kiện nào,
-- nên kiểm tra lại vị trí sau mỗi lần Neovim vẽ cửa sổ Notes.
vim.api.nvim_set_decoration_provider(vim.api.nvim_create_namespace("cornell_watch"), {
  on_win = function(_, win)
    for _, s in pairs(states) do
      if s.main == win and not s.pending then
        s.pending = true
        vim.schedule(function()
          s.pending = false
          if states[s.tab] == s and vim.api.nvim_get_current_tabpage() == s.tab then
            render(s)
          end
        end)
      end
    end
    return false
  end,
})

--- Dòng ngay sau con trỏ là phần Summary đang ẩn
local function before_summary(s)
  local doc = parser.buf(s.buf)
  return s.can_hide
    and vim.api.nvim_get_current_win() == s.main
    and doc.summary ~= nil
    and vim.api.nvim_win_get_cursor(s.main)[1] + 1 == doc.summary
end

--- Các phím nối dòng sẽ kéo heading Summary đang ẩn lên cuối Notes, nên chặn lại ở đó.
--- Không đụng tới phím người dùng đã tự gán.
local function guard_join(s)
  s.guards = {}
  local function guard(mode, key, blocked)
    if vim.fn.maparg(key, mode) == "" then
      vim.keymap.set(mode, key, function()
        return blocked() and "" or key
      end, { buffer = s.buf, expr = true, desc = "Cornell: giữ nguyên phần Summary" })
      table.insert(s.guards, { mode, key })
    end
  end
  guard("n", "J", function()
    return before_summary(s)
  end)
  guard("i", "<Del>", function()
    return before_summary(s) and vim.fn.col(".") > #vim.api.nvim_get_current_line()
  end)
end

function M.close(tab)
  tab = tab or vim.api.nvim_get_current_tabpage()
  local s = states[tab]
  if not s then
    return
  end
  states[tab] = nil
  pcall(vim.api.nvim_del_augroup_by_id, s.group)
  if vim.api.nvim_buf_is_valid(s.buf) then
    for _, map in ipairs(s.guards) do
      pcall(vim.keymap.del, map[1], map[2], { buffer = s.buf })
    end
    vim.api.nvim_buf_clear_namespace(s.buf, hide_ns, 0, -1)
    vim.api.nvim_buf_clear_namespace(s.buf, back_ns, 0, -1)
  end
  if s.own_conceal and valid(s.main) then
    vim.api.nvim_set_option_value("conceallevel", s.own_conceal, { win = s.main, scope = "local" })
  end
  if s.own_winbar and valid(s.main) then
    vim.api.nvim_set_option_value("winbar", "", { win = s.main, scope = "local" })
  end
  for _, win in ipairs({ s.cues, s.summary }) do
    if valid(win) then
      -- pcall: không đóng được cửa sổ cuối cùng
      pcall(vim.api.nvim_win_close, win, true)
    end
  end
end

local function set(win, opts)
  for name, value in pairs(opts) do
    vim.api.nvim_set_option_value(name, value, { win = win, scope = "local" })
  end
end

local function cue_under_cursor(s)
  local index = (s.rows or {})[vim.api.nvim_win_get_cursor(s.cues)[1]]
  return parser.buf(s.buf).cues[index or 0], index
end

local function jump(s)
  local cue = cue_under_cursor(s)
  if cue and valid(s.main) then
    vim.api.nvim_set_current_win(s.main)
    vim.cmd("normal! m'")
    vim.api.nvim_win_set_cursor(s.main, { cue.line, 0 })
    vim.cmd("normal! zv")
  end
end

--- j/k trong cột Cues: đi từng cue, cửa sổ Notes cuộn theo
local function move(s, step)
  local cues = parser.buf(s.buf).cues
  local _, index = parser.cue_at({ cues = cues }, vim.api.nvim_win_get_cursor(s.main)[1])
  local cue = cues[math.max(1, math.min(#cues, index and index + step or 1))]
  if cue then
    vim.api.nvim_win_set_cursor(s.main, { cue.line, 0 })
    vim.api.nvim_win_call(s.main, function()
      vim.cmd("normal! zv")
    end)
    vim.cmd.redraw()
    render(s)
  end
end

--- Gõ i/a/o trong cột Cues: sang Notes, thêm dòng mới vào cuối note của cue đó
local function write_note(s)
  local cue = cue_under_cursor(s)
  local doc = parser.buf(s.buf)
  local first = cue and cue.line or doc.notes
  local last = cue and cue.last or doc.notes_last
  if not first then
    return
  end
  local lines = vim.api.nvim_buf_get_lines(s.buf, 0, -1, false)
  while last > first and lines[last]:match("^%s*$") do
    last = last - 1
  end
  local bullet = last > first and lines[last]:match("^%s*[-*+] ") or ""
  vim.api.nvim_buf_set_lines(s.buf, last, last, false, { bullet })
  vim.api.nvim_set_current_win(s.main)
  vim.api.nvim_win_set_cursor(s.main, { last + 1, #bullet })
  vim.cmd("startinsert!")
end

--- Kích thước theo cấu hình: số nguyên là số cột/dòng, số nhỏ hơn 1 là tỉ lệ màn hình
local function size(value, total)
  return math.max(1, math.floor(value < 1 and value * total or value))
end

--- Giữ kích thước cột Cues và ô Summary khi cửa sổ khác mở hoặc đóng (cây thư mục, terminal...).
--- Khi chính người dùng kéo cửa sổ thì nhớ kích thước mới.
local function keep_size(s)
  local parts = { vim.o.columns, vim.o.lines }
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(s.tab)) do
    if vim.api.nvim_win_get_config(win).relative == "" then
      table.insert(parts, win)
    end
  end
  local signature, now = table.concat(parts, " "), vim.uv.now()
  if signature ~= s.signature then
    s.signature, s.changed_at = signature, now
  end
  -- Plugin khác có thể chỉnh kích thước thêm vài nhịp sau khi mở cửa sổ
  local settling = now - s.changed_at < 300
  if valid(s.cues) then
    if settling then
      if vim.api.nvim_win_get_width(s.cues) ~= s.width then
        vim.api.nvim_win_set_width(s.cues, s.width)
      end
    else
      s.width = vim.api.nvim_win_get_width(s.cues)
    end
  end
  if valid(s.summary) then
    if settling then
      if vim.api.nvim_win_get_height(s.summary) ~= s.height then
        vim.api.nvim_win_set_height(s.summary, s.height)
      end
    else
      s.height = vim.api.nvim_win_get_height(s.summary)
    end
  end
end

--- Đổi độ rộng cột Cues ngay, áp dụng tới khi thoát Neovim
function M.set_width(arg)
  local width = tonumber(arg)
  if not width or width <= 0 then
    return util.warn("Dùng: :Cornell width 40 (số cột) hoặc :Cornell width 0.25 (tỉ lệ)")
  end
  config.options.layout.cue_width = width
  local s = state()
  if s and valid(s.cues) then
    s.width = size(width, vim.o.columns)
    vim.api.nvim_win_set_width(s.cues, s.width)
  end
end

--- keep: trạng thái giữ lại khi mở lại layout để thêm ô Summary
function M.open(keep)
  keep = keep or {}
  if M.is_open() then
    return
  end
  local buf = vim.api.nvim_get_current_buf()
  if not parser.is_note(buf) then
    return util.warn("Đây không phải ghi chú Cornell")
  end
  if require("cornell.review").active(buf) then
    return util.warn("Đang ôn tập, bấm q để kết thúc trước")
  end

  local opts = config.options.layout
  local main = vim.api.nvim_get_current_win()
  local tab = vim.api.nvim_get_current_tabpage()
  local s = { main = main, buf = buf, tab = tab, show_info = not opts.hide_info }
  if keep.show_info ~= nil then
    s.show_info = keep.show_info
  end

  s.width = keep.width or size(opts.cue_width, vim.o.columns)
  s.height = keep.height or size(opts.summary_height, vim.o.lines)

  local doc = parser.buf(buf)
  if doc.summary and (opts.summary or keep.summary) then
    s.summary = vim.api.nvim_open_win(buf, false, { split = "below", win = main, height = s.height })
    set(s.summary, {
      winbar = " " .. config.options.sections.summary,
      winfixheight = true,
      number = false,
      relativenumber = false,
      scrolloff = 0,
      foldenable = false,
    })
    vim.api.nvim_win_call(s.summary, function()
      vim.api.nvim_win_set_cursor(0, { math.min(doc.summary + 1, doc.summary_last), 0 })
      vim.cmd("normal! zt")
    end)
  end

  s.cue_buf = vim.api.nvim_create_buf(false, true)
  vim.bo[s.cue_buf].bufhidden = "wipe"
  vim.bo[s.cue_buf].filetype = "cornell-cues"
  s.cues = vim.api.nvim_open_win(s.cue_buf, false, { split = "left", win = main, width = s.width })
  set(s.cues, {
    winbar = " Cues",
    winfixwidth = true,
    number = false,
    relativenumber = false,
    signcolumn = "no",
    foldcolumn = "0",
    foldenable = false,
    spell = false,
    list = false,
    wrap = false,
    scrolloff = 0,
    cursorline = false,
  })
  -- Cùng có winbar thì hai cột mới bắt đầu ở cùng một hàng
  local title = " " .. config.options.sections.notes
  if vim.wo[main].winbar == "" or vim.wo[main].winbar == title then
    set(main, { winbar = title })
    s.own_winbar = true
  end
  for key, step in pairs({ j = 1, k = -1, ["<Down>"] = 1, ["<Up>"] = -1 }) do
    vim.keymap.set("n", key, function()
      move(s, step * vim.v.count1)
    end, { buffer = s.cue_buf, nowait = true, desc = step > 0 and "Cue sau" or "Cue trước" })
  end
  for _, key in ipairs({ "i", "a", "o", "I", "A" }) do
    vim.keymap.set("n", key, function()
      write_note(s)
    end, { buffer = s.cue_buf, nowait = true, desc = "Viết tiếp note của cue này" })
  end
  vim.keymap.set("n", "<CR>", function()
    jump(s)
  end, { buffer = s.cue_buf, desc = "Nhảy tới note" })
  vim.keymap.set("n", "q", function()
    M.close(tab)
  end, { buffer = s.cue_buf, nowait = true, desc = "Đóng layout" })

  s.group = vim.api.nvim_create_augroup("cornell_layout_" .. tab, { clear = true })
  -- Chỉ ẩn trong cửa sổ Notes; ô Summary vẫn hiện đủ
  s.can_hide = vim.fn.has("nvim-0.11") == 1
    and vim.api.nvim__ns_set ~= nil
    and (pcall(vim.api.nvim__ns_set, hide_ns, { wins = { main } }))
  if s.can_hide and vim.wo[main].conceallevel < 2 then
    s.own_conceal = vim.wo[main].conceallevel
    set(main, { conceallevel = 2 })
  end
  guard_join(s)
  states[tab] = s
  keep_size(s)
  -- Neovim nhớ winbar theo từng file, nên phải gỡ khi mở lại file lúc layout đã đóng
  vim.api.nvim_create_autocmd("BufWinEnter", {
    group = vim.api.nvim_create_augroup("cornell_winbar", { clear = true }),
    callback = function()
      local win, current = vim.api.nvim_get_current_win(), state()
      if vim.wo[win].winbar == title and not (current and current.main == win) then
        set(win, { winbar = "" })
      end
    end,
  })

  local function on(events, options, fn)
    options.group = s.group
    options.callback = fn
    vim.api.nvim_create_autocmd(events, options)
  end
  on({ "TextChanged", "TextChangedI" }, { buffer = buf }, function()
    render(s)
  end)
  on({ "CursorMoved", "CursorMovedI" }, { buffer = buf }, function()
    if vim.api.nvim_get_current_win() == s.main then
      render(s)
    end
  end)
  -- Có cửa sổ mở/đóng: lần đổi kích thước kế tiếp không phải do người dùng kéo
  on({ "WinNew", "WinClosed" }, {}, function(ev)
    local win = ev.event == "WinClosed" and tonumber(ev.match) or vim.api.nvim_get_current_win()
    -- Bỏ qua cửa sổ nổi (which-key, thông báo...)
    if valid(win) and vim.api.nvim_win_get_config(win).relative == "" then
      s.signature = nil
    end
  end)
  -- Cuộn hoặc đổi kích thước cửa sổ
  on({ "WinScrolled", "WinResized" }, {}, function(ev)
    vim.schedule(function()
      if states[tab] == s then
        if ev.event == "WinResized" then
          keep_size(s)
        end
        render(s)
      end
    end)
  end)
  -- :q ở cửa sổ Notes phải thoát luôn, không để sót cửa sổ phụ
  on("QuitPre", {}, function()
    if vim.api.nvim_get_current_win() == s.main then
      M.close(tab)
    end
  end)
  on("WinClosed", {}, function(ev)
    local win = tonumber(ev.match)
    if win == s.summary then
      -- Chỉ đóng riêng ô Summary, layout vẫn mở
      s.summary = nil
    elseif win == s.main or win == s.cues then
      vim.schedule(function()
        if states[tab] == s then
          M.close(tab)
        end
      end)
    end
  end)
  -- Mở file khác ngay trong cửa sổ Notes
  on("BufWinEnter", {}, function()
    vim.schedule(function()
      if states[tab] ~= s or not valid(s.main) or vim.api.nvim_win_get_buf(s.main) == s.buf then
        return
      end
      M.close(tab)
      if vim.api.nvim_get_current_win() == s.main and parser.is_note(vim.api.nvim_get_current_buf()) then
        M.open()
      end
    end)
  end)

  vim.cmd.redraw()
  render(s)
end

--- Hiện/ẩn thông tin đầu file (title, date, tags...) khi layout đang mở
function M.toggle_info()
  local s = state()
  if not s then
    return util.warn("Phím này chỉ dùng khi đang bật layout")
  end
  if not s.can_hide then
    return util.warn("Cần Neovim 0.11 trở lên để ẩn thông tin đầu file")
  end
  if not parser.buf(s.buf).frontmatter then
    return util.info("Ghi chú này không có thông tin đầu file")
  end
  s.show_info = not s.show_info
  vim.api.nvim_set_current_win(s.main)
  if s.show_info then
    -- Nhớ chỗ đang đứng để quay lại khi ẩn đi
    s.back = vim.api.nvim_buf_set_extmark(s.buf, back_ns, vim.api.nvim_win_get_cursor(s.main)[1] - 1, 0, { id = s.back })
    render(s)
    vim.api.nvim_win_set_cursor(s.main, { 1, 0 })
  else
    local mark = s.back and vim.api.nvim_buf_get_extmark_by_id(s.buf, back_ns, s.back, {}) or {}
    -- Chỉ quay lại khi con trỏ còn ở phần sắp ẩn
    if mark[1] and vim.api.nvim_win_get_cursor(s.main)[1] <= parser.buf(s.buf).frontmatter then
      vim.api.nvim_win_set_cursor(s.main, { mark[1] + 1, 0 })
    end
  end
  vim.cmd.redraw()
  render(s)
end

--- Mở ô Summary bên dưới khi layout đang mở. Mở lại cả layout để ô này nằm dưới cả hai cột.
function M.open_summary()
  local s = state()
  if not s or valid(s.summary) or not valid(s.main) then
    return
  end
  vim.api.nvim_set_current_win(s.main)
  M.close()
  M.open({ summary = true, width = s.width, height = s.height, show_info = s.show_info })
end

--- Đang đứng trong ô Summary thì đóng ô đó và về Notes
function M.leave_summary()
  local win = M.summary_win()
  if not win or vim.api.nvim_get_current_win() ~= win then
    return false
  end
  M.focus_main()
  vim.api.nvim_win_close(win, true)
  return true
end

function M.toggle()
  if M.is_open() then
    M.close()
  else
    M.open()
  end
end

return M
