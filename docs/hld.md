# HLD — Thiết kế tổng thể EConnect

Phiên bản 1.0 · 30/12/2026 · Hiện thực các yêu cầu trong [`srs.md`](srs.md). Thiết kế chi tiết từng module ở [`dld.md`](dld.md).

## 1. Mục tiêu thiết kế

1. **Đúng về tiền:** mọi khoản thu, giữ, chi, hoàn đều có bản ghi `payments` và trạng thái rõ ràng; lỗi bên ngoài không làm mất tiền và có thể retry (NFR-REL-01).
2. **Một mã nguồn cho nhiều nền tảng:** Flutter cho Android, iOS, web, Windows (NFR-PORT-01).
3. **Vận hành rẻ khi ít người dùng, mở rộng được khi tăng tải:** Cloud Run scale theo request, scale về 0 (NFR-CAP-01).
4. **Bảo mật mặc định:** secret ở Secret Manager, kiểm tra cấu hình nguy hiểm khi khởi động (NFR-SEC-01, NFR-SEC-02).

## 2. Kiến trúc tổng thể

```
 ┌────────────────────────┐        HTTPS REST (x-auth-token)        ┌──────────────────────────────┐
 │  App Flutter            │ ──────────────────────────────────────▶ │  Cloud Run: econnect-server   │
 │  Android / iOS / web /  │ ◀────── WebSocket /notifications/ws ─── │  FastAPI + SQLAlchemy         │
 │  Windows                │                                          │  (0–5 instance, 250 req/inst) │
 └───────┬────────┬───────┘                                          └──┬──────┬───────┬──────┬─────┘
         │        │ mở link thanh toán                                  │      │       │      │
         │        ▼                                                     │      │       │      │ Cloud SQL connector
         │   ┌──────────┐  webhook (chữ ký)  ────────────────────────▶  │      │       │      ▼
         │   │  payOS   │ ◀── tạo link, chi hộ, xác minh tài khoản ───  │      │       │  ┌─────────────────┐
         │   └──────────┘   (đi ra qua IP tĩnh 35.240.175.206)         │      │       │  │ Cloud SQL PG15  │
         │                                                              │      │       │  │ econnect-db     │
         │ push            ┌────────────────────────┐                  │      │       │  └─────────────────┘
         └──────────────── │ Firebase Cloud Messaging│ ◀───────────────┘      │       │
                           └────────────────────────┘                         │       ▼
                           ┌────────────────────────┐   POST /payments/jobs/* │  ┌──────────────────┐
                           │ Cloud Scheduler (4 job) │ ───── x-job-secret ─────┘  │ Cloud Storage    │
                           └────────────────────────┘                            │ 4 bucket ảnh/tài │
                           ┌────────────────────────┐                            │ liệu (public-read)│
                           │ Secret Manager          │ ── nạp secret lúc deploy   └──────────────────┘
                           └────────────────────────┘
```

| Thành phần | Công nghệ | Vai trò |
|---|---|---|
| App di động | Flutter 3.44, Riverpod, go_router, Dio | Giao diện, trạng thái, gọi API, nhận push, mở link payOS |
| API server | Python FastAPI, SQLAlchemy, uvicorn | Nghiệp vụ, xác thực, tích hợp payOS/FCM/GCS, job |
| Database | Cloud SQL PostgreSQL 15 (`db-f1-micro`) | Dữ liệu nghiệp vụ |
| File | Google Cloud Storage | Ảnh bìa lớp, ảnh đại diện, tài liệu xác minh gia sư, tài liệu buổi học |
| Thanh toán | payOS | Thu học phí và phí tạo lớp, chi hộ cho gia sư, hoàn tiền |
| Push | Firebase Cloud Messaging | Thông báo đẩy Android/iOS |
| Lập lịch | Cloud Scheduler | 4 job: nhắc giờ học (5 phút), hủy lớp thiếu học viên (5 phút), chi trả (15 phút), đồng bộ chi trả (10 phút) |
| Mạng ra | VPC connector + Cloud NAT, IP tĩnh | payOS yêu cầu whitelist IP cho kênh chi hộ |
| CI/CD | GitHub Actions + Workload Identity Federation | Test, build app, deploy server |

## 3. Kiến trúc phía app

Tổ chức theo tính năng (feature-first), mỗi tính năng chia lớp:

```
view (màn hình, widget)  →  viewmodel (Riverpod Notifier)  →  repository (gọi API, trả Either<AppFailure, T>)  →  Dio / http
                                       ↑
                         core/providers (người dùng hiện tại, theme, ngôn ngữ)
```

- **Điều hướng:** `go_router`, toàn bộ route ở `core/router/app_router.dart`; chặn route theo đăng nhập và vai trò (xem [`routing.md`](routing.md)).
- **Thời gian thực:** WebSocket thông báo, tự chuyển sang hỏi định kỳ khi mất kết nối; push FCM.
- **Cấu hình theo môi trường:** `--dart-define` (`SERVER_URL`, `GOOGLE_SERVER_CLIENT_ID`, `FCM_*`).
- **Giao diện:** theme tập trung ở `core/theme` theo [`ui-design.md`](ui-design.md).

## 4. Kiến trúc phía server

| Lớp | Thư mục | Ghi chú |
|---|---|---|
| Router API | `routes/` | `/auth`, `/classes`, `/profile`, `/users`, `/payments`, `/notifications`, `/locations`, `/upload` |
| Schema vào/ra | `pydantic_schemas/` | Kiểm tra dữ liệu, chuẩn hóa |
| Mô hình dữ liệu | `models/` | SQLAlchemy ORM |
| Dịch vụ | `payment_gateways.py`, `notification_service.py`, `push_notification_service.py`, `notification_live_hub.py`, `gcs_client.py`, `learning_location_service.py` | Tích hợp ngoài và logic dùng chung |
| Hạ tầng | `database.py`, `schema_sync.py`, `runtime_checks.py`, `job_runner.py` | Kết nối DB, đồng bộ schema, kiểm tra cấu hình, job nội bộ |

Server **không giữ trạng thái** giữa các request (trừ hub WebSocket trong bộ nhớ của từng instance), nên scale ngang được.

## 5. Luồng chính

### 5.1 Học viên đăng ký lớp và thanh toán
1. App gọi `POST /payments/classes/{id}/join/request`. Server kiểm tra BR-03, BR-04, tạo `bookings` (`payment_pending`) và `payments` (`tuition`, `pending`), gọi payOS tạo link.
2. App mở link payOS; học viên thanh toán.
3. payOS gọi webhook. Server xác thực chữ ký, đánh dấu payment `paid`, booking `confirmed`, escrow `held`, cập nhật sĩ số; nếu lớp đã đầy thì hoàn tiền ngay.
4. payOS chuyển trình duyệt về `/payments/providers/payos/return`, trang này mở deep link `econnect://payment-return` để app tải lại trạng thái.

### 5.2 Gia sư tạo lớp
1. App gọi `POST /payments/class-creation/request` với nội dung lớp. Server kiểm tra BR-05, tạo `classes` ở trạng thái `draft` và payment `class_creation`.
2. Sau khi payOS báo thanh toán thành công, lớp chuyển `scheduled` và xuất hiện cho học viên.

### 5.3 Sau buổi học
1. Hết giờ học: học viên có 2 giờ để khiếu nại (BR-08).
2. Job chi trả (15 phút) chọn lớp đã kết thúc ≥ 2 giờ, không có khiếu nại mở; tạo payout payOS cho gia sư với tổng học phí đang giữ (BR-09).
3. Job đồng bộ (10 phút) cập nhật payout đang xử lý; kết quả gửi thông báo.

Sơ đồ tuần tự đầy đủ ở `client/lib/features/payments/README.md`.

## 6. Triển khai

| Môi trường | Server | Database | Thanh toán |
|---|---|---|---|
| Local | `uvicorn` cổng 8000 | Docker PostgreSQL 5433 | Giả lập (`PAYMENT_GATEWAY_MODE=mock`) |
| Test (CI) | pytest + TestClient | PostgreSQL service của GitHub Actions | Giả lập |
| Production | Cloud Run `econnect-server`, project `econnect-vht`, `asia-southeast1` | Cloud SQL `econnect-db` | payOS thật |

- Push thay đổi `server/**` lên `main` sẽ tự build image, đẩy lên Artifact Registry và deploy Cloud Run.
- App build bằng workflow **Build App** (APK/AAB ký bằng upload key, bản Windows, bản iOS chưa ký).
- Chi tiết lệnh, secret, chi phí: [`deploy-gcp.md`](deploy-gcp.md).

## 7. Bảo mật

| Mối đe dọa | Biện pháp |
|---|---|
| Lộ secret | Secret Manager; CI dùng Workload Identity, không có khóa tài khoản dịch vụ |
| Giả mạo webhook payOS | Kiểm tra chữ ký payOS |
| Gọi job trái phép | `x-job-secret` hoặc token admin |
| Truy cập dữ liệu người khác | Kiểm tra quyền sở hữu ở từng endpoint (NFR-SEC-04) |
| Cấu hình nguy hiểm ở production | `runtime_checks.py` + `STRICT_STARTUP_VALIDATION` |
| Chi tiền sai người | Chỉ chi tới tài khoản người dùng tự khai và (với gia sư) đã xác minh qua payOS; chi hộ đi từ IP đã whitelist |

## 8. Khả năng mở rộng và giới hạn

- Hiện tại: tối đa 5 instance × 4 kết nối DB = 20 < 25 (`db-f1-micro`).
- WebSocket: mỗi instance chạy 1 vòng hỏi DB gộp mỗi 5 giây cho mọi kết nối.
- Các nấc nâng cấp (Cloud SQL lớn hơn, Redis pub/sub, phân trang, CDN): [`scaling-roadmap.md`](scaling-roadmap.md).

## 9. Quyết định kiến trúc

| Quyết định | Lý do | Đánh đổi |
|---|---|---|
| Cloud Run thay vì VM/Kubernetes | Không phải quản trị máy, scale về 0 | Khởi động nguội 5–10 giây |
| Không dùng Alembic, đồng bộ schema khi khởi động | Đơn giản cho đội nhỏ | Mỗi cột mới phải viết bước `_ensure_*`; không hỗ trợ xóa/đổi kiểu cột tự động |
| Escrow do hệ thống quản lý bằng trạng thái, tiền nằm ở tài khoản payOS của nền tảng | Kiểm soát khiếu nại trước khi chi | Nền tảng chịu trách nhiệm đối soát |
| Một bộ hỏi DB chung cho WebSocket mỗi instance | Giảm tải DB so với hỏi theo từng kết nối | Độ trễ thông báo tới 5 giây |
| Font Be Vietnam Pro đóng gói trong app | Không phụ thuộc mạng, hiển thị tiếng Việt tốt | Tăng dung lượng app khoảng 550 KB |
