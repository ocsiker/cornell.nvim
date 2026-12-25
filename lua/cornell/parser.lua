local config = require("cornell.config")

local M = {}

---@class cornell.Cue
---@field line integer dòng chứa heading ### (tính từ 1)
---@field last integer dòng cuối của phần note
---@field text string

---@class cornell.Doc
---@field cues cornell.Cue[]
---@field notes? integer dòng "## Notes"
---@field notes_last? integer
---@field summary? integer dòng "## Summary"
---@field summary_last? integer
---@field frontmatter? integer dòng "---" đóng frontmatter
---@field fence table<integer, integer> dòng trong khối code -> dòng mở khối

---@param lines string[]
---@param stop? integer khối code chưa đóng phải kết thúc trước dòng này
---@return cornell.Doc
function M.parse(lines, stop)
  local names = config.options.sections
  local doc = { cues = {}, fence = {} }
  local start = 1

  if lines[1] == "---" then
    for i = 2, #lines do
      if lines[i] == "---" then
        doc.frontmatter = i
        start = i + 1
        break
      end
    end
  end

  local section, cue, fence_char, fence_len, fence_start
  local function close(last)
    if cue then
      cue.last = last
      cue = nil
    end
  end
  local function close_section(last)
    close(last)
    if section then
      doc[section .. "_last"] = last
      section = nil
    end
  end

  for i = start, #lines do
    local line = lines[i]
    if i == stop then
      fence_char = nil
    end
    local marks, rest = line:match("^%s*(```+)(.*)$")
    if not marks then
      marks, rest = line:match("^%s*(~~~+)(.*)$")
    end

    if fence_char then
      doc.fence[i] = fence_start
      if marks and marks:sub(1, 1) == fence_char and #marks >= fence_len and rest:match("^%s*$") then
        fence_char = nil
      end
    elseif marks then
      fence_char, fence_len, fence_start = marks:sub(1, 1), #marks, i
      doc.fence[i] = i
    else
      -- Markdown cho phép heading thụt vào tối đa 3 dấu cách
      local hashes, text = line:match("^ ? ? ?(#+)%s+(.-)%s*$")
      if not hashes and line:match("^ ? ? ?###%s*$") then
        hashes, text = "###", ""
      end
      if section == "summary" and hashes == "##" and text == names.summary then
        -- Heading Summary bị lặp: vẫn thuộc cùng một phần
        hashes = nil
      end
      if hashes and #hashes <= 2 then
        close_section(i - 1)
        for _, key in ipairs({ "notes", "summary" }) do
          if #hashes == 2 and text == names[key] and not doc[key] then
            section = key
            doc[key] = i
          end
        end
      elseif hashes and #hashes == 3 and section == "notes" then
        close(i - 1)
        cue = { line = i, text = text, last = i }
        table.insert(doc.cues, cue)
      end
    end
  end
  -- Đang gõ dở khối code (chưa có ``` đóng): không để nó nuốt mất phần Summary
  if fence_char and not stop and not doc.summary then
    for i = fence_start + 1, #lines do
      if lines[i]:match("^ ? ? ?##%s+(.-)%s*$") == names.summary then
        return M.parse(lines, i)
      end
    end
  end
  close_section(#lines)
  return doc
end

function M.buf(buf)
  return M.parse(vim.api.nvim_buf_get_lines(buf, 0, -1, false))
end

function M.is_note(buf)
  return vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].filetype == "markdown" and M.buf(buf).notes ~= nil
end

--- Cue đang chứa dòng `line`
function M.cue_at(doc, line)
  for i, cue in ipairs(doc.cues) do
    if line >= cue.line and line <= cue.last then
      return cue, i
    end
  end
end

--- Đọc các trường `key: value` trong frontmatter
function M.meta(lines)
  local meta = {}
  if lines[1] ~= "---" then
    return meta
  end
  for i = 2, #lines do
    if lines[i] == "---" then
      return meta
    end
    local key, value = lines[i]:match("^([%w_]+):%s*(.-)%s*$")
    if key then
      local quoted = value:match('^"(.*)"$')
      meta[key] = quoted and quoted:gsub("\\(.)", "%1") or value
    end
  end
  return {} -- frontmatter chưa đóng
end

return M
