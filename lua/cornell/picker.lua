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

return M
