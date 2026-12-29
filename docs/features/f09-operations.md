# F09 — Vận hành (admin, job)

Yêu cầu: FR-ADM-01..05 · Trạng thái: Đã có qua API (chưa có giao diện quản trị — FR-ADM-05 Kế hoạch)

## Mục tiêu
Admin vận hành hệ thống an toàn: quản lý địa điểm, xử lý khiếu nại, retry tiền, theo dõi payOS.

## Chức năng
| Việc | API | Ghi chú |
|---|---|---|
| Tạo admin | `POST /auth/create-admin` + `x-admin-secret` | Secret ở Secret Manager `ADMIN_CREATE_SECRET` |
| Quản lý địa điểm học | `GET/POST /locations`, `PATCH /locations/{id}` | Bật/tắt bằng `is_active` |
| Xử lý khiếu nại | `POST /payments/complaints/resolve` | |
| Retry tiền | `retry-payout`, `retry-creation-fee-refund`, `retry-refund` | |
| Đăng ký webhook payOS | `POST /payments/providers/payos/confirm-webhook` body `{}` | Làm lại khi đổi URL server |
| Số dư chi hộ | `GET /payments/providers/payos/payout-account/balance` | |
| Chạy job thủ công | `POST /payments/jobs/*` + `x-job-secret` hoặc token admin | Cloud Scheduler gọi tự động |
| Sức khỏe | `GET /health/ready` | Dùng cho uptime check |
| Dữ liệu demo | `server/seed_demo.py` (`--remove` để xóa) | Chạy qua Cloud SQL Auth Proxy |

Hướng dẫn từng bước (PowerShell, ngrok, payOS): [`../admin-operations.md`](../admin-operations.md).

## Tiêu chí nghiệm thu
- **AC-01** Gọi job không có `x-job-secret` → 401/403.
- **AC-02** Tắt một địa điểm → không còn trong danh sách khi gia sư tạo lớp.
- **AC-03** `GET /health/ready` trả 200 và `database: ok` khi DB sẵn sàng.
