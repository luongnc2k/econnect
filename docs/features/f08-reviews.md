# F08 — Đánh giá gia sư

Yêu cầu: FR-REV-01..02, BR-11 · Trạng thái: Đã có

## Mục tiêu
Học viên chia sẻ trải nghiệm thật để học viên khác chọn gia sư; gia sư có điểm uy tín.

## Luồng
1. Sau buổi học đã thanh toán và tham gia, chi tiết lớp hiện mục **Đánh giá buổi học**.
2. Chọn 0–5 sao, nhận xét ≤ 100 từ → **Gửi đánh giá** → `PUT /classes/{id}/my-tutor-review`.
3. Đã gửi thì hiện lại đánh giá và cho sửa.
4. Điểm trung bình gia sư tính lại toàn bộ, làm tròn 1 chữ số; hiển thị ở thẻ gia sư và hồ sơ.

## Quy tắc
- Mỗi học viên một đánh giá cho mỗi buổi; chỉ buổi đã thanh toán và tham gia.
- Nhận xét quá 100 từ bị chặn ở app.

## Tiêu chí nghiệm thu
- **AC-01** Given học viên chưa tham gia buổi học, then không thấy mục đánh giá (hoặc bị từ chối).
- **AC-02** When gửi 4 sao, then điểm trung bình gia sư cập nhật đúng.
- **AC-03** When sửa đánh giá, then không tạo bản ghi mới.
