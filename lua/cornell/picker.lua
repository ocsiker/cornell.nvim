local config = require("cornell.config")
local util = require("cornell.util")

local M = {}

function M.files()
  local dir = config.dir()
  if not vim.uv.fs_stat(dir) then
    return {}
  end
  local files = vim.fs.find(function(name)
    return name:match("%.md$") ~= nil
  end, { path = dir, type = "file", limit = math.huge })
  -- Mới sửa gần đây lên đầu
  local mtime = {}
  for _, path in ipairs(files) do
    local stat = vim.uv.fs_stat(path)
    mtime[path] = stat and stat.mtime.sec or 0
  end
  table.sort(files, function(a, b)
    return mtime[a] == mtime[b] and a < b or mtime[a] > mtime[b]
  end)
  return files
end

--- Dùng picker người dùng đang chọn: LazyVim (snacks/fzf/telescope), rồi tới snacks
local function external(lazyvim_name, snacks_name)
  local opts = { cwd = config.dir() }
  if _G.LazyVim and _G.LazyVim.pick then
    _G.LazyVim.pick(lazyvim_name, opts)()
    return true
  elseif _G.Snacks and _G.Snacks.picker then
    _G.Snacks.picker[snacks_name](opts)
    return true
  end
end

function M.find()
  local files = M.files()
  if #files == 0 then
    return util.info("Chưa có ghi chú nào trong " .. config.dir())
  end
  if external("files", "files") then
    return
  end
  vim.ui.select(files, { prompt = "Ghi chú", format_item = vim.fs.basename }, function(path)
    if path then
      vim.cmd.edit(vim.fn.fnameescape(path))
    end
  end)
end

function M.grep()
  local files = M.files()
  if #files == 0 then
    return util.info("Chưa có ghi chú nào trong " .. config.dir())
  end
  if external("live_grep", "grep") then
    return
  end
  vim.ui.input({ prompt = "Tìm trong ghi chú: " }, function(query)
    if not query or query == "" then
      return
    end
    local items, needle = {}, vim.fn.tolower(query)
    for _, path in ipairs(files) do
      for lnum, line in ipairs(vim.fn.readfile(path)) do
        if vim.fn.tolower(line):find(needle, 1, true) then
          table.insert(items, { filename = path, lnum = lnum, text = line })
        end
      end
    end
    if #items == 0 then
      return util.info("Không tìm thấy: " .. query)
    end
    vim.fn.setqflist({}, " ", { title = "Cornell: " .. query, items = items })
    vim.cmd.copen()
  end)
end

--- Mọi cue trong mọi ghi chú; ghi chú đang mở đứng đầu, kể cả nội dung chưa lưu
---@return {file:string, line:integer, cue:string, title:string}[]
function M.list_cues()
  local parser = require("cornell.parser")
  local items, seen = {}, {}
  local function add(path)
    path = vim.fs.normalize(path)
    if seen[path] then
      return
    end
    seen[path] = true
    local buf = vim.fn.bufnr("^" .. vim.fn.escape(path, "\\*?[]{},^$") .. "$")
    local ok, lines
    if buf > 0 and vim.api.nvim_buf_is_loaded(buf) then
      ok, lines = true, vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    else
      ok, lines = pcall(vim.fn.readfile, path)
    end
    if not ok then
      return
    end
    local title = parser.meta(lines).title or vim.fs.basename(path)
    for _, cue in ipairs(parser.parse(lines).cues) do
      if cue.text ~= "" then
        table.insert(items, { file = path, line = cue.line, cue = cue.text, title = title })
      end
    end
  end
  for _, win in ipairs(vim.list_extend({ vim.api.nvim_get_current_win() }, vim.api.nvim_tabpage_list_wins(0))) do
    local buf = vim.api.nvim_win_get_buf(win)
    if parser.is_note(buf) and vim.api.nvim_buf_get_name(buf) ~= "" then
      add(vim.api.nvim_buf_get_name(buf))
    end
  end
  for _, path in ipairs(M.files()) do
    add(path)
  end
  return items
end

local function open_cue(item)
  vim.schedule(function()
    require("cornell.layout").focus_main()
    vim.cmd("normal! m'")
    if vim.fs.normalize(vim.api.nvim_buf_get_name(0)) ~= item.file then
      vim.cmd.edit(vim.fn.fnameescape(item.file))
    end
    local last = vim.api.nvim_buf_line_count(0)
    vim.api.nvim_win_set_cursor(0, { math.min(item.line, last), 0 })
    vim.cmd("normal! zvzz")
  end)
end

local function fzf_cues(fzf, items)
  local lines = {}
  for i, item in ipairs(items) do
    -- Cột ẩn: số thứ tự, file, dòng. fzf chỉ hiện từ cột 4
    lines[i] = table.concat({ i, item.file, item.line, item.cue .. "  │ " .. item.title }, "\t")
  end
  fzf.fzf_exec(lines, {
    prompt = "Cue> ",
    fzf_opts = { ["--delimiter"] = "\t", ["--with-nth"] = "4..", ["--tiebreak"] = "begin,index" },
    -- Xem trước từ dòng cue trở xuống
    preview = "tail -n +{3} {2}",
    actions = {
      ["default"] = function(selected)
        local item = selected and selected[1] and items[tonumber(selected[1]:match("^(%d+)\t"))]
        if item then
          open_cue(item)
        end
      end,
    },
  })
end

local function snacks_cues(items)
  local list = {}
  for i, item in ipairs(items) do
    list[i] = {
      idx = i,
      -- Thêm bản không dấu để gõ "bo nho" vẫn ra "Bộ nhớ"
      text = table.concat({ item.cue, item.title, util.plain(item.cue .. " " .. item.title) }, " "),
      file = item.file,
      pos = { item.line, 0 },
      cornell = item,
    }
  end
  _G.Snacks.picker.pick({
    source = "cornell_cues",
    title = "Cue",
    items = list,
    format = function(item)
      return { { item.cornell.cue }, { "  " }, { item.cornell.title, "Comment" } }
    end,
    preview = "file",
    confirm = function(picker, item)
      picker:close()
      if item then
        open_cue(item.cornell)
      end
    end,
  })
end

function M.cues()
  local items = M.list_cues()
  if #items == 0 then
    return util.info("Chưa có cue nào")
  end
  local chosen = _G.LazyVim and _G.LazyVim.pick and _G.LazyVim.pick.picker and _G.LazyVim.pick.picker.name
  if chosen ~= "fzf" and _G.Snacks and _G.Snacks.picker then
    return snacks_cues(items)
  end
  local ok, fzf = pcall(require, "fzf-lua")
  if ok then
    return fzf_cues(fzf, items)
  end
  vim.ui.select(items, {
    prompt = "Cue",
    format_item = function(item)
      return item.cue .. "  │ " .. item.title
    end,
  }, function(item)
    if item then
      open_cue(item)
    end
  end)
end

return M
