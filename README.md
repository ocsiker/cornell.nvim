# cornell.nvim

Ghi chú theo phương pháp Cornell trong Neovim / LazyVim. Mỗi ghi chú là một file Markdown bình thường.

```
┌─ Cues ───────────┬─ Notes ──────────────────────┐
│ ▸ SGA gồm gì?    │ ### SGA gồm gì?              │
│ ▸ PGA khác SGA?  │ - Buffer cache, shared pool  │
└──────────────────┴──────────────────────────────┘
```

Cần Neovim 0.10 trở lên. Không bắt buộc plugin nào khác.

## Cài đặt với LazyVim

Tạo file `~/.config/nvim/lua/plugins/cornell.lua`:

```lua
return {
  {
    "GITHUB_USERNAME/cornell.nvim",
    event = "VeryLazy",
    cmd = "Cornell",
    opts = {},
  },
  {
    "folke/which-key.nvim",
    optional = true,
    opts = { spec = { { "<leader>k", group = "cornell" } } },
  },
}
```

Mở lại Neovim, lazy.nvim sẽ tự clone về. Nếu muốn tự clone để vừa dùng vừa sửa,
thay dòng tên repo bằng `dir = "~/đường/dẫn/cornell.nvim"`.

## Phím tắt và lệnh

| Phím | Lệnh | Việc |
|---|---|---|
| `<leader>kn` | `:Cornell new [tiêu đề]` | Tạo ghi chú |
| `<leader>kc` | `:Cornell cue [nội dung]` | Tạo cue mới: đặt trên đoạn chưa có cue; ở dòng trống hoặc đoạn đã có cue thì mở mục mới; ngoài phần Notes thì thêm vào cuối Notes |
| `<leader>ke` | `:Cornell edit [nội dung]` | Sửa cue của phần đang đứng |
| `<leader>ks` | `:Cornell summary` | Tới Summary. Khi đang bật layout: mở ô Summary bên dưới, bấm lần nữa trong ô đó để đóng |
| `<leader>kk` | `:Cornell toggle` | Bật/tắt layout Cornell |
| `<leader>ki` | `:Cornell info` | Hiện/ẩn title, date, tags... (khi đang bật layout) |
| | `:Cornell width 40` | Đổi độ rộng cột Cues (số cột, hoặc tỉ lệ như `0.25`) tới khi thoát Neovim |
| `<leader>kf` | `:Cornell find` | Tìm ghi chú |
| `<leader>kg` | `:Cornell grep` | Tìm nội dung |
| `<leader>k/` | `:Cornell cues` | Tìm cue trong mọi ghi chú (gõ không dấu cũng được) |
| `<leader>kr` | `:Cornell review` | Ôn tập |
| `<leader>kd` | `:Cornell due` | Ghi chú đến hạn ôn |

Cột Cues luôn xếp mỗi cue cùng hàng với heading của nó bên Notes và cuộn theo Notes. Trong cột này:
`j`/`k` đi từng cue, `<CR>` nhảy tới note, `i`/`a`/`o` viết tiếp note của cue đó, `q` đóng layout.

Khi layout mở, thông tin đầu file (title, date, tags...) tự ẩn; bấm `<leader>ki` để hiện hoặc ẩn lại.
Phần Summary cũng tự ẩn; bấm `<leader>ks` khi cần viết hoặc xem. Muốn luôn hiện ô Summary bên dưới thì đặt
`layout = { summary = true }`. Việc ẩn cần Neovim 0.11 trở lên.

Khi ôn tập: `<Tab>` mở/che đáp án, `]]` và `[[` chuyển cue, `q` kết thúc và chấm kết quả.
File bị khóa sửa cho tới khi kết thúc.

## Gõ tiếng Việt

Dùng được với [vietnamese.nvim](https://github.com/sontungexpt/vietnamese.nvim), kể cả trong ô nhập cue và tiêu đề.
Không cần cấu hình thêm.

## Định dạng ghi chú

```markdown
---
title: "Kiến trúc Oracle"
date: 2026-12-23
tags: []
review_count: 0
next_review: 2026-12-24
---

## Notes

### SGA gồm gì?
- Buffer cache, shared pool

## Summary

SGA là vùng nhớ dùng chung của instance.
```

Mỗi heading `###` trong phần Notes là một cue. Phần bên dưới, tới cue kế tiếp, là note của nó.

## Lịch ôn

Mặc định cách 1, 3, 7, 14, 30 ngày. Chọn "Nhớ tốt" thì sang mốc kế tiếp, "Chưa nhớ" thì quay về mốc đầu.

## Cấu hình

Giá trị mặc định:

```lua
opts = {
  dir = "~/notes/cornell",
  sections = { notes = "Notes", summary = "Summary" },
  intervals = { 1, 3, 7, 14, 30 },
  auto_layout = false, -- true: tự mở layout khi tạo ghi chú
  completion = false,  -- true: bật menu gợi ý từ (blink.cmp) trong ghi chú
  -- cue_width, summary_height: số cột/dòng, hoặc tỉ lệ màn hình nếu nhỏ hơn 1 (0.25 = 25%)
  -- summary = true: luôn hiện ô Summary khi mở layout
  layout = { cue_width = 32, summary_height = 8, hide_info = true, summary = false },
  keys = { -- đặt keys = false, hoặc từng phím = false để tắt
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
```

## Chạy test

```sh
nvim --clean --headless -u NONE -l tests/run.lua
```

## Giấy phép

MIT
