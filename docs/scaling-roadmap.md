# Lộ trình nâng tải cho EConnect

Tài liệu này ghi lại hệ thống đang chịu được bao nhiêu người dùng cùng lúc, đã tối ưu những gì, và **cần làm gì tiếp khi muốn nâng lên 10.000 – 100.000 người online**.

Các con số dưới đây là ước lượng từ code và cấu hình, chưa đo bằng load test. Trước mỗi lần nâng cấp nên chạy load test (k6 hoặc Locust) trên môi trường giống production.

## Hiện trạng (cập nhật 28/12/2026)

Hạ tầng chạy trên project `econnect-vht` (dùng free trial), với **cấu hình tiết kiệm**: khoảng 20 – 25 USD/tháng, chịu được **vài trăm người mở app cùng lúc**.

| Thành phần | Cấu hình tiết kiệm (đang dùng) | Cấu hình chuẩn (khi cần 2.000 – 3.000 người) |
|---|---|---|
| Cloud Run `econnect-server` | `--concurrency 250`, `--max-instances 5`, `--min-instances 0`, `--timeout 3600` | `--max-instances 10`, `--min-instances 1` |
| Pool kết nối DB mỗi máy | `DB_POOL_SIZE=3`, `DB_MAX_OVERFLOW=1` → tối đa 20 kết nối | giữ nguyên → tối đa 40 kết nối |
| Cloud SQL `econnect-db` | `db-f1-micro` (khoảng 25 kết nối), không bật backup | `db-g1-small` (khoảng 50 kết nối), bật backup |

Để lên cấu hình chuẩn: `gcloud sql instances patch econnect-db --tier=db-g1-small --backup-start-time=19:00`, rồi đổi `--min-instances 1` và `--max-instances 10` trong `.github/workflows/deploy-server.yml`.

`--min-instances 0` nghĩa là request đầu tiên sau một lúc không có ai dùng sẽ chậm 5 – 10 giây, vì máy phải khởi động lại.

**Quy tắc bắt buộc:** `max-instances × (DB_POOL_SIZE + DB_MAX_OVERFLOW)` phải nhỏ hơn `max_connections` của Cloud SQL, chừa khoảng 10 kết nối cho admin, migration và Cloud SQL Studio. Kiểm tra bằng `SHOW max_connections;`. Nếu tăng số máy mà không đổi hai biến pool, Cloud SQL sẽ từ chối kết nối và API trả lỗi 500.

### Đã tối ưu

1. **WebSocket thông báo dùng chung một bộ hỏi DB cho mỗi máy** (`server/notification_live_hub.py`).
   Trước đây mỗi người mở app tốn 3–4 truy vấn mỗi 5 giây và chặn event loop. Bây giờ mỗi máy chỉ chạy 2 truy vấn gộp mỗi 5 giây cho tất cả người đang kết nối, và truy vấn chạy trong threadpool. Giao thức gửi cho app (`notifications_changed`, `heartbeat`) giữ nguyên, client không phải sửa.
   Vòng lặp WebSocket không còn tự gửi nhắc lịch "sắp đến giờ học". Việc này do Cloud Scheduler (`/payments/jobs/notify-classes-starting-soon`) và các API REST đảm nhiệm.
2. **Thêm index** cho các truy vấn hay dùng (`_ensure_performance_indexes` trong `server/schema_sync.py`): notifications theo user và chưa đọc, classes theo `status/start_time` và `teacher_id`, bookings theo `student_id`, payments theo `booking_id/class_id/provider_order_id`, tutor_reviews theo `teacher_id`.
3. **Pool kết nối cấu hình được qua biến môi trường** (`server/database.py`): `DB_POOL_SIZE`, `DB_MAX_OVERFLOW`, `DB_POOL_TIMEOUT_SECONDS`, `DB_POOL_RECYCLE_SECONDS`.
4. **Cloud Run:** WebSocket sống tới 1 giờ thay vì bị cắt sau 5 phút. Ở cấu hình chuẩn, `--min-instances 1` giữ sẵn một máy chạy để không phải chờ khởi động, đổi lại phải trả tiền cho máy đó.

### Điều kiện để hoạt động đúng

- Cloud Scheduler phải chạy 4 job `/payments/jobs/*` với header `x-job-secret`, và Cloud Run phải có secret `JOB_SECRET`. Nếu không, các việc nhắc lịch, tự hủy lớp thiếu người và trả tiền gia sư sẽ không tự chạy.
- `INTERNAL_JOB_RUNNER_ENABLED` để `false` trên production để job không chạy hai lần.

## Nấc 0: từ cấu hình tiết kiệm lên cấu hình chuẩn (2.000 – 3.000 người)

Làm khi hết free trial, khi có người dùng thật, hoặc khi Cloud SQL báo hết kết nối.

- [ ] Nâng Cloud SQL lên `db-g1-small` và bật backup tự động.
- [ ] Đổi Cloud Run sang `--min-instances 1` và `--max-instances 10`.

## Nấc tiếp theo: khoảng 5.000 người online

Làm khi Cloud SQL thường xuyên trên 70% CPU, hoặc Cloud Run chạm 10 máy.

- [ ] Nâng Cloud SQL lên `db-custom-1-3840` hoặc `db-custom-2-7680` và kiểm tra lại `max_connections`.
- [ ] Tăng `--max-instances` lên 20, giữ quy tắc pool ở trên (ví dụ 20 × 4 = 80 kết nối).
- [ ] Bỏ việc gọi `dispatch_due_class_starting_soon_notifications` trong các API đọc dữ liệu (`/classes/upcoming`, `/classes/by-code`, `/notifications`, `/notifications/unread-count`, `/notifications/cursor`, các API summary trong `/payments`). Mỗi lần gọi, hàm này khóa (`FOR UPDATE`) và quét mọi lớp sắp diễn ra. Khi Cloud Scheduler chạy ổn định thì không cần nữa.
- [ ] Phân trang cho các API trả danh sách (`/classes/upcoming`, `/classes/my`, `/classes/registered`, `/profile/featured-teachers`). Hiện các API này trả toàn bộ, không có `limit`.
- [ ] Tìm người dùng (`/users/search`) đang dùng `ILIKE '%từ khóa%'`, phải quét cả bảng. Chuyển sang `pg_trgm` hoặc full-text search.

## Nấc 10.000 – 30.000 người online

- [ ] **Bỏ cơ chế hỏi DB định kỳ cho realtime.** Chọn một trong hai cách:
  - chỉ dùng push FCM, và lấy `GET /notifications/unread-count` mỗi khi app được mở lại;
  - hoặc khi tạo thông báo, phát sự kiện qua Redis pub/sub (Memorystore) hoặc Postgres `LISTEN/NOTIFY`, để server chỉ gửi cho đúng người, không hỏi DB nữa.
- [ ] Connection pooler (PgBouncer, hoặc Managed Connection Pooling của Cloud SQL Enterprise Plus) để hàng trăm máy Cloud Run dùng chung vài trăm kết nối thật.
- [ ] Cache bằng Redis (TTL 30–60 giây) cho dữ liệu ai cũng xem: lớp sắp diễn ra, chủ đề, gia sư nổi bật, địa điểm học.
- [ ] Cloud CDN phía trước các bucket ảnh.
- [ ] Bật Cloud Monitoring, Cloud Trace và Query Insights để tìm truy vấn chậm.

## Nấc 100.000 người online

Tải dự kiến: khoảng 3.000 – 10.000 request mỗi giây.

- [ ] Cloud SQL Enterprise Plus 8–16 vCPU và read replica. Các API chủ yếu đọc dữ liệu thì đọc từ replica.
- [ ] Cloud Run hàng trăm máy. Chuyển các API nặng sang SQLAlchemy async, và đảm bảo không còn truy vấn đồng bộ nào trong hàm `async`.
- [ ] Các job định kỳ xử lý theo lô, có index cho điều kiện lọc.
- [ ] Làm việc với payOS về giới hạn tạo link thanh toán và payout mỗi giây.
- [ ] Load test trước mỗi đợt tăng. Chi phí hạ tầng dự kiến vài nghìn USD/tháng, cần tính lại bằng Google Cloud Pricing Calculator.
