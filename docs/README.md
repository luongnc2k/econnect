# Bộ tài liệu EConnect

Phiên bản tài liệu: **1.0** · Cập nhật: 30/12/2026 · Trạng thái: Bản nền (baseline) sau đợt thiết kế lại giao diện và chuyển hạ tầng sang `econnect-vht`.

EConnect là ứng dụng di động kết nối gia sư và học viên cho các buổi học tiếng Anh trực tiếp (offline), gồm app Flutter (Android, iOS, web, Windows) và backend FastAPI chạy trên Google Cloud Run.

## 1. Quy trình phát triển và vị trí của từng tài liệu

Dự án theo quy trình phát triển phần mềm lặp (iterative), mỗi vòng gồm các pha dưới đây. Mỗi pha có tài liệu đầu ra; tài liệu của pha sau phải truy vết được về pha trước bằng mã yêu cầu (`FR-…`, `NFR-…`).

| Pha | Câu hỏi trả lời | Tài liệu | Người chịu trách nhiệm |
|---|---|---|---|
| 1. Khảo sát, phân tích yêu cầu | Hệ thống phải làm gì, cho ai, với ràng buộc nào? | [`srs.md`](srs.md) (Đặc tả yêu cầu phần mềm) | Product owner, BA |
| 2. Thiết kế kiến trúc | Hệ thống gồm những thành phần nào, giao tiếp ra sao, chạy ở đâu? | [`hld.md`](hld.md) (Thiết kế tổng thể) | Tech lead |
| 3. Thiết kế chi tiết | Từng module, API, bảng dữ liệu, trạng thái hoạt động thế nào? | [`dld.md`](dld.md), [`erd.md`](erd.md), [`routing.md`](routing.md) | Developer |
| 3b. Thiết kế giao diện | Màn hình trông thế nào, theo chuẩn nào? | [`ui-design.md`](ui-design.md) | Designer |
| 4. Đặc tả tính năng | Mỗi tính năng có luồng, màn hình, API, tiêu chí nghiệm thu gì? | [`features/`](features/README.md) | BA + developer |
| 5. Hiện thực | Code, review, CI | Mã nguồn, `CLAUDE.md`, README trong `client/lib/features/*` | Developer |
| 6. Kiểm thử | Kiểm tra thế nào, đạt khi nào? | [`test-plan.md`](test-plan.md) | QA |
| 7. Triển khai, vận hành | Deploy, giám sát, xử lý sự cố, mở rộng | [`deploy-gcp.md`](deploy-gcp.md), [`production-checklist.md`](production-checklist.md), [`admin-operations.md`](admin-operations.md), [`fcm-setup.md`](fcm-setup.md), [`scaling-roadmap.md`](scaling-roadmap.md) | DevOps, admin |
| Hướng dẫn | Cài đặt môi trường phát triển | [`setup_guide.md`](setup_guide.md), `server/README.md` | Developer |

## 2. Quy ước

- **Mã yêu cầu:** `FR-<MODULE>-<số>` cho yêu cầu chức năng, `NFR-<nhóm>-<số>` cho phi chức năng, `BR-<số>` cho quy tắc nghiệp vụ. Mã đã cấp không đổi và không dùng lại; yêu cầu bị bỏ thì ghi "Đã hủy".
- **Mức ưu tiên:** `P1` bắt buộc cho bản phát hành, `P2` nên có, `P3` có thì tốt.
- **Trạng thái yêu cầu:** `Đã có` (đã hiện thực và có test), `Một phần`, `Kế hoạch`.
- **Ngôn ngữ:** tài liệu viết tiếng Việt; tên trường, API, trạng thái giữ nguyên tiếng Anh như trong code.

## 3. Quy định cập nhật tài liệu

Tài liệu là một phần của sản phẩm. Một thay đổi chỉ được xem là xong khi tài liệu liên quan đã cập nhật trong cùng pull request:

| Loại thay đổi | Phải cập nhật |
|---|---|
| Thêm/bỏ/đổi hành vi tính năng | `srs.md` (yêu cầu), file tương ứng trong `features/`, `test-plan.md` (ca kiểm thử) |
| Thêm/đổi API, bảng, cột, trạng thái | `dld.md`, `erd.md`; cột mới cần bước `_ensure_*` trong `server/schema_sync.py` |
| Thêm màn hình hoặc route | `routing.md`, file tính năng |
| Đổi màu, font, thành phần giao diện | `ui-design.md`; chạy `python scripts/check_contrast.py` |
| Đổi hạ tầng, biến môi trường, secret | `hld.md`, `deploy-gcp.md` |

## 4. Lịch sử phiên bản

| Phiên bản | Ngày | Nội dung |
|---|---|---|
| 1.0 | 30/12/2026 | Lập SRS, HLD, DLD, bộ đặc tả tính năng, tài liệu thiết kế giao diện và kế hoạch kiểm thử từ hiện trạng mã nguồn. |
| 1.1 | 30/12/2026 | Khám phá lớp (thẻ không ảnh, trang chủ hàng ngang, tab Buổi học có lọc/sắp xếp/phân trang), lớp đã đủ, Báo tôi khi có chỗ, quy tắc tranh chấp chỗ cuối (BR-13..15) và sửa khóa dòng khi xác nhận thanh toán. |
