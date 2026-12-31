# F07 — Thông báo

Yêu cầu: FR-NOTI-01..04 · Trạng thái: Đã có (push iOS cần APNs key)

## Mục tiêu
Người dùng biết ngay các thay đổi quan trọng về lớp và tiền, kể cả khi không mở app.

## Kênh
| Kênh | Khi nào | Ghi chú |
|---|---|---|
| Hộp thư trong app | Luôn | Lưu ở bảng `notifications` |
| WebSocket `/notifications/ws` | Khi app mở | Sự kiện `notifications_changed`; mất kết nối thì hỏi định kỳ |
| Push FCM | Android, iOS | Không có trên Windows; iOS cần APNs key |

## Loại thông báo
`minimum_participants_reached`, `tutor_confirmed_teaching`, `class_starting_soon`, `class_cancelled`, `refund_issued` (gồm hoàn phí tạo lớp và hoàn tiền vì lớp vừa đủ, có ghi lý do), `payout_updated`, `dispute_resolved`, `class_seat_available` (lớp đang chờ có chỗ trống). Mỗi loại có icon và màu riêng nhưng luôn kèm tiêu đề chữ (không chỉ dựa vào màu).

## Luồng
1. Chuông ở trang chủ hiển thị số chưa đọc (nhãn trợ năng "Thông báo, N chưa đọc").
2. Màn Thông báo: bộ lọc (Tất cả/Lớp học/Thanh toán/Khiếu nại), nhóm theo ngày (Hôm nay, Hôm qua…), "Đọc tất cả", cuộn tải thêm (con trỏ).
3. Xóa thông báo: vuốt sang trái để xóa một thông báo (trình đọc màn hình có hành động "Xóa thông báo"); nhấn giữ một thông báo hoặc bấm nút "Chọn" trên thanh tiêu đề để vào chế độ chọn, tick các thông báo, "Chọn tất cả", rồi "Xóa" (có hộp xác nhận); nút Back thoát chế độ chọn. Vẫn giữ "Xóa tất cả".
3. Bấm thông báo → đánh dấu đã đọc → mở lớp liên quan; thông báo "đủ tối thiểu" có nút Xác nhận dạy.

## API
`GET /notifications/cursor`, `GET /notifications/unread-count`, `POST /notifications/{id}/read`, `DELETE /notifications`, `POST /notifications/delete`, `DELETE /notifications/{id}`, `WS /notifications/ws`, `POST /notifications/push-tokens`, `POST /notifications/push-tokens/unregister`.

## Tiêu chí nghiệm thu
- **AC-01** Given có thông báo mới khi app đang mở, then số chưa đọc cập nhật trong ≤ 10 giây.
- **AC-02** Given mất mạng WebSocket, then app vẫn cập nhật bằng hỏi định kỳ.
- **AC-03** When xóa tất cả, then danh sách, số chưa đọc, phân trang và cache đều về rỗng.
- **AC-03b** When chọn một số thông báo rồi xóa (hoặc vuốt xóa một thông báo), then chỉ các thông báo đó biến mất, số chưa đọc giảm đúng số thông báo chưa đọc bị xóa, thông báo của người khác không bị ảnh hưởng.
- **AC-04** Given Android đã cấp quyền thông báo, when lớp bị hủy, then nhận push.
