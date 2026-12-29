# F04 — Đăng ký lớp và thanh toán học phí

Yêu cầu: FR-BOOK-01..05, BR-02..04 · Trạng thái: Đã có

## Mục tiêu
Học viên giữ chỗ và thanh toán an toàn qua payOS; tiền được giữ (escrow) đến sau buổi học.

## Câu chuyện người dùng
- Là học viên, tôi muốn thanh toán bằng chuyển khoản/QR qua payOS và quay lại app thấy ngay mình đã đăng ký thành công.
- Là học viên, tôi muốn được hoàn tiền tự động nếu lớp bị hủy.

## Luồng chính
1. Chi tiết lớp → nút **Đăng ký và thanh toán** (đáy màn, kèm học phí).
2. App kiểm tra tài khoản ngân hàng của học viên:
   - Thiếu → thẻ "Cần tài khoản ngân hàng" + nút mở màn thiết lập (quay lại được).
   - Đủ → `POST /payments/classes/{id}/join/request`.
3. App mở link payOS → học viên thanh toán.
4. payOS gọi webhook → server xác nhận → booking `confirmed`, escrow `held`.
5. payOS chuyển về trang kết quả → deep link `econnect://payment-return?transaction_ref=…&status=…` → app hiện kết quả và tải lại trạng thái đăng ký.

## Luồng thay thế
- **Giao dịch đang chờ:** nút đổi thành tiếp tục thanh toán (mở lại link cũ), không tạo giao dịch mới.
- **Lớp đầy khi xác nhận:** hệ thống tự hoàn tiền, thông báo cho học viên.
- **Thanh toán bị hủy/thất bại:** booking giữ `payment_pending`/`failed`; học viên có thể thử lại.

## Màn hình
Chi tiết lớp (khu vực thanh toán, thẻ trạng thái đăng ký), Kết quả thanh toán, Lịch học (Sắp học / Đã học).

## API
`POST /payments/classes/{id}/join/request`, `GET /payments/transactions/{ref}`, `GET /classes/{id}/my-booking-status`, `GET /classes/registered`, webhook và trang return của payOS.

## Quy tắc và trường hợp biên
- BR-03: chỉ lớp `scheduled`, đã trả phí tạo lớp, chưa bắt đầu; gia sư không đăng ký lớp của mình; một giao dịch đang xử lý mỗi học viên mỗi lớp (409).
- BR-04: học viên cần đủ 4 trường ngân hàng (400).
- Học phí = giá buổi ÷ sĩ số tối đa (BR-02).
- Môi trường production dùng payOS thật: thanh toán là tiền thật.

## Tiêu chí nghiệm thu
- **AC-01** Given học viên chưa có tài khoản ngân hàng, when bấm đăng ký, then không tạo giao dịch và app hướng dẫn bổ sung.
- **AC-02** Given đủ điều kiện, when thanh toán thành công, then trong ≤ 10 giây sau khi quay về app, trạng thái hiện "Đăng ký thành công" và lớp xuất hiện ở Lịch học.
- **AC-03** Given đã có giao dịch chờ, when bấm lại, then mở lại đúng link cũ.
- **AC-04** Given lớp đã đầy lúc payOS xác nhận, then học viên được hoàn tiền và nhận thông báo.
