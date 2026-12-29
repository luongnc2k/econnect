# F03 — Khám phá và tìm kiếm lớp

Yêu cầu: FR-DISC-01..08 · Trạng thái: Đã có

## Mục tiêu
Học viên tìm nhanh buổi học phù hợp về chủ đề, thời gian, địa điểm và gia sư.

## Câu chuyện người dùng
- Là học viên, tôi muốn thấy ngay các buổi học sắp tới gần mình và lọc theo chủ đề.
- Là học viên, tôi muốn nhập mã lớp bạn gửi để mở đúng lớp đó.

## Luồng
1. **Trang chủ học viên (một lần gọi `/classes/upcoming?limit=60`, app tự chia hàng):** lời chào + chuông → ô tìm người dùng/mã lớp → banner navy **Lớp của bạn hôm nay** (nếu có) → hàng ngang **Sắp diễn ra gần bạn** → **Sắp đủ người, giữ chỗ ngay** (còn 1–2 chỗ) → lưới **Theo chủ đề** (kèm số lớp) → **Cuối tuần này** → **Giảng viên nổi bật**. Các hàng chỉ gồm lớp còn chỗ và chưa đăng ký. Kéo xuống để tải lại.
2. **Bấm chủ đề hoặc "Xem tất cả":** mở tab Buổi học với bộ lọc tương ứng (chủ đề, Sắp đủ người, Cuối tuần).
3. **Tab Buổi học:** ô tìm (tên lớp, chủ đề, gia sư; mã `CLS-…` tra trực tiếp) có debounce 350 ms → nút **Bộ lọc** (huy hiệu số nhóm đang bật) → thanh ngày (Tất cả ngày, Hôm nay, Ngày mai, Cuối tuần, Chọn ngày) → chip bộ lọc đang bật có ✕ → **Sắp xếp** → danh sách nhóm theo ngày ("Thứ Bảy, 03/01 · 3 lớp"), tải thêm 20 lớp khi gần cuối.
4. **Bảng Bộ lọc:** chủ đề (nhiều, kèm số lớp), trình độ, khung giờ, khu vực, khoảng học phí (thanh trượt 0–500.000đ), công tắc Ẩn lớp đã đủ; **Xóa lọc** / **Áp dụng**.
5. **Thẻ lớp (không ảnh):** thẻ lớn ở hàng ngang, thẻ gọn một dòng ở danh sách; nhãn sĩ số `x/y học viên` (xanh), cam khi còn ≤ 2 chỗ, **Đã đủ x/x** (xám, có khóa), **Đã đăng ký** (xanh, có dấu tích).
6. **Chi tiết lớp:** Ảnh bìa, tag chủ đề, tiêu đề, mô tả, thời gian, địa điểm, sĩ số, tài liệu, gia sư (xem hồ sơ), học viên đã đăng ký, khu vực thanh toán ở đáy màn.

## Màn hình
Trang chủ học viên, Tìm kiếm, Tìm lớp (tab Buổi học), Chi tiết lớp.

## API
`GET /classes/upcoming` (lọc, sắp xếp, phân trang), `GET /classes/filter-options`, `GET /profile/featured-teachers`, `GET /users/search`, `GET /classes/by-code/{code}`, `GET /classes/{id}`.

## Quy tắc và trường hợp biên
- Chỉ hiển thị lớp `scheduled` chưa bắt đầu.
- Học phí hiển thị là học phí mỗi học viên (BR-02).
- Danh sách rỗng hiện trạng thái trống; lỗi mạng hiện thông báo kèm địa chỉ server.
- Tìm người dùng dùng `ILIKE` (giới hạn khi dữ liệu lớn, xem `scaling-roadmap.md`).

## Tiêu chí nghiệm thu
- **AC-01** Given có lớp sắp diễn ra, then trang chủ hiển thị lớp kèm thời gian, địa điểm, gia sư, học phí mỗi học viên.
- **AC-02** When chọn chip chủ đề, then chỉ còn lớp của chủ đề đó.
- **AC-03** When nhập đúng mã lớp, then tìm thấy và mở được chi tiết lớp.
- **AC-04** Given lớp có 3/6 học viên, then thẻ lớp hiện "3/6 học viên"; 6/6 thì "Đã đủ 6/6"; học viên đã có tên trong lớp thấy "Đã đăng ký".
- **AC-05** When bấm chủ đề IELTS ở Trang chủ, then app chuyển sang tab Buổi học với chip "IELTS" đang bật.
- **AC-06** Given hơn 20 lớp phù hợp, when cuộn gần cuối, then tải thêm và không lặp lớp.
- **AC-07** Given lọc Tối + Cầu Giấy + học phí 100–200 nghìn, then chỉ còn lớp thỏa cả ba điều kiện.
