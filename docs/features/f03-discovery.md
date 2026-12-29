# F03 — Khám phá và tìm kiếm lớp

Yêu cầu: FR-DISC-01..04 · Trạng thái: Đã có

## Mục tiêu
Học viên tìm nhanh buổi học phù hợp về chủ đề, thời gian, địa điểm và gia sư.

## Câu chuyện người dùng
- Là học viên, tôi muốn thấy ngay các buổi học sắp tới gần mình và lọc theo chủ đề.
- Là học viên, tôi muốn nhập mã lớp bạn gửi để mở đúng lớp đó.

## Luồng
1. **Trang chủ học viên:** Lời chào + chuông thông báo → ô tìm kiếm → chip chủ đề (Tất cả, Giao tiếp, IELTS, Business, Phát âm, …) → danh sách "Lớp sắp diễn ra" → "Giảng viên nổi bật". Kéo xuống để tải lại.
2. **Lọc chủ đề:** Bấm chip → lọc danh sách (chip đang chọn nền navy).
3. **Tìm kiếm:** Ô tìm kiếm → màn Tìm kiếm: tên, số điện thoại hoặc mã lớp; có debounce, bỏ kết quả cũ.
4. **Chi tiết lớp:** Ảnh bìa, tag chủ đề, tiêu đề, mô tả, thời gian, địa điểm, sĩ số, tài liệu, gia sư (xem hồ sơ), học viên đã đăng ký, khu vực thanh toán ở đáy màn.

## Màn hình
Trang chủ học viên, Tìm kiếm, Tìm lớp (tab Buổi học), Chi tiết lớp.

## API
`GET /classes/upcoming`, `GET /profile/featured-teachers`, `GET /users/search`, `GET /classes/by-code/{code}`, `GET /classes/{id}`.

## Quy tắc và trường hợp biên
- Chỉ hiển thị lớp `scheduled` chưa bắt đầu.
- Học phí hiển thị là học phí mỗi học viên (BR-02).
- Danh sách rỗng hiện trạng thái trống; lỗi mạng hiện thông báo kèm địa chỉ server.
- Tìm người dùng dùng `ILIKE` (giới hạn khi dữ liệu lớn, xem `scaling-roadmap.md`).

## Tiêu chí nghiệm thu
- **AC-01** Given có lớp sắp diễn ra, then trang chủ hiển thị lớp kèm thời gian, địa điểm, gia sư, học phí mỗi học viên.
- **AC-02** When chọn chip chủ đề, then chỉ còn lớp của chủ đề đó.
- **AC-03** When nhập đúng mã lớp, then tìm thấy và mở được chi tiết lớp.
- **AC-04** Given lớp có 0/8 học viên, then thẻ lớp hiện "Còn 8 chỗ".
