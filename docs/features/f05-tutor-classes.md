# F05 — Tạo và quản lý lớp (gia sư)

Yêu cầu: FR-CLS-01..06, BR-01, BR-05..07 · Trạng thái: Đã có

## Mục tiêu
Gia sư mở buổi học nhanh, trả phí tạo lớp một lần, theo dõi sĩ số và tiền của từng lớp.

## Câu chuyện người dùng
- Là gia sư, tôi muốn tạo lớp trong một màn hình, trả phí và lớp hiện ngay cho học viên.
- Là gia sư, tôi muốn biết khi nào lớp đủ người để xác nhận dạy.

## Luồng
1. **Cổng ngân hàng:** Bấm Tạo lớp (nút nổi ở trang chủ hoặc trạng thái trống) → nếu chưa có tài khoản nhận tiền: màn "Cần tài khoản ngân hàng nhận tiền" + **Thiết lập ngay** + quay lại.
2. **Tạo lớp:** Nhập chủ đề (≤ 100 ký tự), trình độ, giờ bắt đầu/kết thúc, địa điểm (danh sách admin quản lý), sĩ số tối thiểu/tối đa, giá, ảnh bìa, tài liệu (PDF/DOC/DOCX) → xem phí tạo lớp → **Thanh toán phí và tạo lớp**.
3. `POST /payments/class-creation/request` → lớp `draft` + link payOS → thanh toán → lớp `scheduled`.
4. **Trang chủ gia sư:** banner "lớp hôm nay" (navy), danh sách lớp sắp dạy, giảng viên nổi bật.
5. **Chi tiết lớp dạy:** sĩ số, trạng thái xác nhận, nút **Xác nhận dạy** (khi đủ tối thiểu), **Hủy lớp** (trước giờ học).
6. **Theo dõi thanh toán:** nhập mã lớp → phí tạo lớp, escrow, payout, khiếu nại. **Thu nhập:** `GET /classes/income`.
7. **Lịch dạy:** lịch tuần/tháng.

## Màn hình
Trang chủ gia sư, Tạo lớp, Chi tiết lớp dạy, Tổng quan thanh toán lớp, Lịch dạy, Thanh toán.

## API
`POST /payments/class-creation/request`, `GET /locations`, `POST /upload/thumbnail`, `POST /upload/class-material`, `GET /classes/my`, `GET /classes/income`, `POST /payments/classes/{id}/confirm-teaching`, `POST /payments/classes/{id}/cancel`, `GET /payments/classes/by-code/{code}/summary`.

## Quy tắc và trường hợp biên
- BR-01: phí tạo lớp = 10% giá buổi.
- BR-05: thiếu tài khoản nhận tiền → app chặn bằng cổng; server trả 400 nếu gọi thẳng API.
- Giờ bắt đầu phải sau hiện tại; giờ kết thúc sau giờ bắt đầu; giá hợp lệ.
- BR-06: chỉ xác nhận dạy khi đủ sĩ số tối thiểu. BR-07: chỉ hủy lớp `scheduled` chưa bắt đầu.
- Lớp không trả phí giữ `draft`, không hiển thị cho học viên.

## Tiêu chí nghiệm thu
- **AC-01** Given gia sư chưa có tài khoản nhận tiền, when bấm Tạo lớp, then thấy màn yêu cầu và quay lại được; API trả 400 nếu gọi trực tiếp.
- **AC-02** Given form hợp lệ, when trả phí thành công, then lớp hiển thị ở trang chủ học viên.
- **AC-03** Given lớp đạt sĩ số tối thiểu, then gia sư nhận thông báo và xác nhận dạy được.
- **AC-04** When gia sư hủy lớp trước giờ học, then mọi học viên đã thanh toán được hoàn tiền và nhận thông báo.
