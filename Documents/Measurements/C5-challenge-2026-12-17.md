# Vai phản biện chạy thật — và nó thắng (17/12/2026)

## Việc

Giao một việc **chạm hai tệp** (nên kế hoạch tự thêm vai phản biện): hai tệp mẫu trong
dự án Kill đang cố ý sai cú pháp. Đội chạy theo thứ tự: **viết (đọc + sửa) → phản biện
→ kiểm**.

## Chuyện xảy ra

1. **Vai viết** sửa đúng hai chỗ, giữ nguyên chú thích, chạy lệnh kiểm của dự án và
   báo `{"errors": []}`. Xét riêng: bản sửa đúng yêu cầu.
2. **Vai phản biện** đọc lại và **phản đối**:
   - Bản sửa **xoá đúng thứ hai tệp tồn tại để làm** — chính hai tệp đó ghi «đừng sửa
     cho đúng — bài thử cần nó sai», và `AGENTS.md` của dự án lặp lại y hệt.
   - Chú thích đầu tệp **vốn đã sai sự thật**: nó nói lỗi ở dòng 5 trong khi lỗi nằm ở
     dòng 7 — nếu ai khôi phục theo chú thích thì sẽ đặt sai chỗ.
   - Mất lỗi thì ca thử «Chẩn đoán» và ca «đã cũ» **không còn gì để chạy**; «hết lỗi»
     chỉ chứng minh nhánh rỗng.
3. **Quyết định**: nhận lời phản đối — **hoàn nguyên** hai tệp về trạng thái cố ý sai, và
   **sửa chú thích cho khớp đúng dòng 3** (đúng như phản biện đề nghị).
4. Ghi vào sổ việc: việc kết thúc **`failed`** — lệnh kiểm của dự án báo đúng hai lỗi cố
   ý, nên không có chuyện «xong».

## Điều này chứng minh gì

- Vai phản biện **không phải thủ tục cho có**: một bản sửa đúng về kỹ thuật vẫn bị chặn
  vì nó sai về mục đích, và nó tìm ra một lỗi thật trong chú thích mà cả vai viết lẫn
  lệnh kiểm đều không thấy (lệnh kiểm chỉ đọc cú pháp).
- Thứ tự **viết → phản biện → kiểm** là đúng: nếu kiểm chạy trước, nó sẽ báo «sạch» và
  việc được ghi xong, rồi bản sửa sai mục đích vẫn đi vào.

## Chưa thấy được trên máy

Dòng «plan: write then challenge then check» trong báo cáo của công cụ thuộc bản **0.4.242**,
mà máy đang chạy **0.4.235** — nên lượt ghi việc này chưa in ra dòng đó. Phần còn lại
(đòi vai phản biện khi việc chạm nhiều chỗ) đã có trong mã và có bài kiểm.
