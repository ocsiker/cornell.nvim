local config = require("cornell.config")
local parser = require("cornell.parser")
local util = require("cornell.util")

local M = {}

local ns = vim.api.nvim_create_namespace("cornell_layout")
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

local function highlight(s, doc)
  if not (valid(s.main) and valid(s.cues)) then
    return
  end
  vim.api.nvim_buf_clear_namespace(s.cue_buf, ns, 0, -1)
  local _, index = parser.cue_at(doc, vim.api.nvim_win_get_cursor(s.main)[1])
  if index then
    vim.api.nvim_buf_set_extmark(s.cue_buf, ns, index - 1, 0, { line_hl_group = "Visual" })
    if vim.api.nvim_get_current_win() ~= s.cues then
      vim.api.nvim_win_set_cursor(s.cues, { index, 0 })
    end
  end
end

local function render(s)
  if not (vim.api.nvim_buf_is_valid(s.buf) and vim.api.nvim_buf_is_valid(s.cue_buf)) then
    return
  end
  local doc = parser.buf(s.buf)
  local lines = {}
  for _, cue in ipairs(doc.cues) do
    table.insert(lines, "▸ " .. (cue.text ~= "" and cue.text or "(trống)"))
  end
  if #lines == 0 then
    lines = { "(chưa có cue)" }
  end
  vim.bo[s.cue_buf].modifiable = true
  vim.api.nvim_buf_set_lines(s.cue_buf, 0, -1, false, lines)
  vim.bo[s.cue_buf].modifiable = false
  highlight(s, doc)
end

function M.close(tab)
  tab = tab or vim.api.nvim_get_current_tabpage()
  local s = states[tab]
  if not s then
    return
  end
  states[tab] = nil
  pcall(vim.api.nvim_del_augroup_by_id, s.group)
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

local function jump(s)
  local cue = parser.buf(s.buf).cues[vim.api.nvim_win_get_cursor(s.cues)[1]]
  if cue and valid(s.main) then
    vim.api.nvim_set_current_win(s.main)
    vim.cmd("normal! m'")
    vim.api.nvim_win_set_cursor(s.main, { cue.line, 0 })
    vim.cmd("normal! zvzt")
  end
end

function M.open()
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
  local s = { main = main, buf = buf }

  local doc = parser.buf(buf)
  if doc.summary then
    s.summary = vim.api.nvim_open_win(buf, false, { split = "below", win = main, height = opts.summary_height })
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
  s.cues = vim.api.nvim_open_win(s.cue_buf, false, { split = "left", win = main, width = opts.cue_width })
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
    wrap = true,
    linebreak = true,
    breakindent = true,
    breakindentopt = "shift:2",
    cursorline = true,
  })
  vim.keymap.set("n", "<CR>", function()
    jump(s)
  end, { buffer = s.cue_buf, desc = "Nhảy tới note" })
  vim.keymap.set("n", "q", function()
    M.close(tab)
  end, { buffer = s.cue_buf, nowait = true, desc = "Đóng layout" })

  s.group = vim.api.nvim_create_augroup("cornell_layout_" .. tab, { clear = true })
  states[tab] = s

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
      highlight(s, parser.buf(s.buf))
    end
  end)
  -- :q ở cửa sổ Notes phải thoát luôn, không để sót cửa sổ phụ
  on("QuitPre", {}, function()
    if vim.api.nvim_get_current_win() == s.main then
      M.close(tab)
    end
  end)
  on("WinClosed", {}, function(ev)
    local win = tonumber(ev.match)
    if win == s.main or win == s.cues or win == s.summary then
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

  render(s)
end

function M.toggle()
  if M.is_open() then
    M.close()
  else
    M.open()
  end
end

return M
