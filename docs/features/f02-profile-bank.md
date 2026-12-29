# F02 — Hồ sơ và tài khoản ngân hàng

Yêu cầu: FR-PROF-01..05, BR-04, BR-05 · Trạng thái: Đã có

## Mục tiêu
Người dùng quản lý thông tin cá nhân và tài khoản ngân hàng để nhận tiền (gia sư) hoặc nhận hoàn tiền (học viên).

## Câu chuyện người dùng
- Là gia sư, tôi muốn khai báo tài khoản ngân hàng một lần, được xác minh đúng tên chủ tài khoản, để nhận học phí sau mỗi buổi.
- Là học viên, tôi muốn có thể bỏ qua bước nhập ngân hàng và chỉ bổ sung khi thật sự đăng ký lớp.

## Luồng
1. **Xem hồ sơ của tôi:** Tab Hồ sơ → `GET /profile/me` → thông tin cá nhân, thông tin học viên/gia sư, tài khoản ngân hàng (che bớt số).
2. **Sửa hồ sơ:** Nút sửa → chỉnh trường → `PUT /profile/me`. Đổi ảnh đại diện qua `POST /upload/avatar`.
3. **Thiết lập ngân hàng:** Chọn ngân hàng (tự điền BIN) → số tài khoản → chủ tài khoản (tự chuyển HOA không dấu).
   - Gia sư: hệ thống tự xác minh với payOS (`POST /profile/me/payout-bank-account/verify`); chỉ lưu được khi xác minh thành công.
   - Lưu xong: nếu mở từ cổng (tạo lớp/đăng ký lớp) thì về trang chủ theo vai trò.
4. **Thoát màn ngân hàng:** Nút quay lại; nếu không có trang trước thì nút ✕ về trang chủ.
5. **Xem hồ sơ người khác:** Từ chi tiết lớp hoặc tìm kiếm → `GET /profile/{user_id}`.

## Màn hình
Hồ sơ của tôi, Sửa hồ sơ, Thiết lập tài khoản ngân hàng (`/teacher/bank-setup`, `/student/bank-setup`), Hồ sơ người dùng.

## API
`GET/PUT /profile/me`, `POST /profile/me/payout-bank-account/verify`, `GET /profile/{user_id}`, `POST /upload/avatar`, `POST /upload/teacher-document`.

## Quy tắc và trường hợp biên
- Danh sách ngân hàng là danh sách payOS hỗ trợ chi hộ; ngân hàng ngoài danh sách không chọn được.
- Số tài khoản chỉ hiển thị đầy đủ cho chính chủ và admin.
- Thiếu tài khoản ngân hàng không chặn dùng app; chỉ chặn tạo lớp (gia sư) và đăng ký lớp (học viên).

## Tiêu chí nghiệm thu
- **AC-01** Given gia sư nhập tài khoản hợp lệ, when payOS xác minh thành công, then nút Lưu bật và lưu được.
- **AC-02** Given xác minh thất bại, then không lưu được và hiện lý do.
- **AC-03** Given người dùng ở màn thiết lập ngân hàng chưa nhập gì, when bấm quay lại (hoặc ✕), then rời màn hình.
- **AC-04** Given học viên lưu tài khoản lần đầu từ chi tiết lớp, then quay về được luồng đăng ký.
