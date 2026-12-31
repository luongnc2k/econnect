# DLD — Thiết kế chi tiết EConnect

Phiên bản 1.0 · 30/12/2026 · Chi tiết hóa [`hld.md`](hld.md). Mô hình dữ liệu đầy đủ ở [`erd.md`](erd.md), bảng route app ở [`routing.md`](routing.md).

## 1. Quy ước API

- Base URL production: `https://econnect-server-327836936974.asia-southeast1.run.app`. Swagger: `/docs` (môi trường dev).
- Xác thực: header `x-auth-token: <JWT>`; payload `{id, role, iat, exp}`, HS256, hạn `JWT_EXPIRE_MINUTES` (mặc định 10080 phút = 7 ngày).
- Lỗi: HTTP status + `{"detail": "<thông điệp>"}`. `400` vi phạm quy tắc nghiệp vụ, `401` thiếu/sai token, `403` không có quyền, `404` không tìm thấy, `409` xung đột (giao dịch đang xử lý).
- Thời gian: ISO 8601 có múi giờ, lưu UTC. Tiền: số nguyên VND.

## 2. Danh mục API

Vai trò: `-` công khai, `U` mọi người dùng đăng nhập, `S` học viên, `T` gia sư, `A` admin, `J` job (`x-job-secret` hoặc admin).

### 2.1 Xác thực `/auth`
| Method | Đường dẫn | Vai trò | Chức năng | Yêu cầu |
|---|---|---|---|---|
| POST | `/auth/signup` | - | Đăng ký (có thể kèm tài khoản ngân hàng) | FR-AUTH-01 |
| POST | `/auth/login` | - | Đăng nhập, trả `{token, user}` | FR-AUTH-02 |
| POST | `/auth/google` | - | Đăng nhập/đăng ký bằng Google ID token (`allow_signup`, `role`) | FR-AUTH-03 |
| GET | `/auth/` | U | Lấy người dùng hiện tại (khôi phục phiên) | FR-AUTH-04 |
| POST | `/auth/create-admin` | `x-admin-secret` | Tạo admin | FR-AUTH-06 |
| POST | `/auth/email-verification/request` · `/confirm` | - | Gửi lại / xác nhận mã xác minh email (`{email}` / `{email, code}`) | FR-AUTH-09 |
| POST | `/auth/password-reset/request` · `/confirm` | - | Gửi mã / đặt mật khẩu mới (`{email, code, new_password}`); 503 khi chưa cấu hình SMTP | FR-AUTH-10 |

### 2.2 Hồ sơ, người dùng, tệp
| Method | Đường dẫn | Vai trò | Chức năng | Yêu cầu |
|---|---|---|---|---|
| GET | `/profile/me` | U | Hồ sơ của tôi (kèm hồ sơ học viên/gia sư) | FR-PROF-01 |
| PUT | `/profile/me` | U | Cập nhật hồ sơ, tài khoản ngân hàng | FR-PROF-01, 03 |
| DELETE | `/profile/me` | S/T | Xóa tài khoản: ẩn danh thông tin cá nhân, giữ giao dịch; 400 nếu vi phạm BR-19 | FR-PROF-06 |
| GET | `/legal/terms` · `/legal/privacy` · `/legal/account-deletion` | Công khai | Trang pháp lý HTML (`server/routes/legal.py`, thông tin đơn vị vận hành là hằng số đầu file) | FR-AUTH-08, FR-PROF-06 |
| POST | `/profile/me/payout-bank-account/verify` | T | Xác minh tài khoản nhận tiền với payOS | FR-PROF-03 |
| GET | `/profile/{user_id}` | U | Hồ sơ công khai. Gia sư: `total_students` = số học viên khác nhau đã đăng ký thành công, `total_sessions` = số lớp đã hoàn thành có học viên | FR-PROF-05 |
| GET | `/profile/featured-teachers` | U | Giảng viên nổi bật | FR-DISC-02 |
| GET | `/users/search` | U | Tìm người dùng | FR-DISC-03 |
| POST | `/upload/avatar` · `/upload/thumbnail` · `/upload/teacher-document` · `/upload/class-material` | U/T | Tải tệp lên GCS (local: `uploads/`) | FR-PROF-02, FR-CLS-01 |

### 2.3 Lớp học `/classes`
| Method | Đường dẫn | Vai trò | Chức năng | Yêu cầu |
|---|---|---|---|---|
| GET | `/classes/upcoming` | U | Lớp sắp diễn ra. Tham số: `q`, `topic` (nhiều, cách bởi dấu phẩy), `level`, `date_from`, `date_to` (YYYY-MM-DD, giờ VN), `time_of_day` (`morning,afternoon,evening`), `district`, `price_min`, `price_max` (học phí mỗi học viên), `hide_full`, `sort` (`soonest`, `price_asc`, `rating_desc`, `almost_full`), `limit` (≤ 100, mặc định 20), `offset`. Lớp đã đủ luôn xếp sau lớp còn chỗ (trừ `soonest`: xếp sau trong cùng thời điểm) | FR-DISC-01, 05..08 |
| GET | `/classes/filter-options` | U | Chủ đề kèm số lớp, danh sách quận, trình độ | FR-DISC-07 |
| POST / DELETE | `/classes/{class_id}/waitlist` | S | Bật/tắt Báo tôi khi có chỗ. POST chỉ cho lớp `scheduled`, chưa bắt đầu, đã đủ, học viên chưa đăng ký; trả `{class_id, in_waitlist, waitlist_count}` | FR-BOOK-07 |
| GET | `/classes/by-code/{class_code}` | U | Tra lớp theo mã | FR-DISC-03 |
| GET | `/classes/{class_id}` | T | Chi tiết lớp của gia sư; `enrolled_students` chỉ gồm booking `confirmed`/`completed` (khớp `current_participants`) | FR-DISC-04 |
| GET | `/classes/{class_id}/my-booking-status` | S | Trạng thái đăng ký của tôi, kèm `can_self_cancel`, `self_cancel_deadline` (giờ học − 12h), `self_cancel_unavailable_reason` | FR-BOOK-04 |
| GET | `/classes/{class_id}/view` | U | Một lớp theo id kèm cờ của người xem (`is_registered`, `in_waitlist`); màn Chi tiết lớp dùng để tải lại | FR-DISC-04 |
| POST | `/payments/bookings/{booking_id}/cancel` | S | Học viên tự hủy, hoàn 100% (BR-18); trả trạng thái đăng ký mới | FR-BOOK-09 |
| GET | `/classes/registered` | S | Lớp tôi đã đăng ký (lịch học). Sắp học = `end_time > now` (gồm lớp đang diễn ra), `past=true` = đã kết thúc | FR-BOOK-05 |
| GET | `/classes/my` | T | Lớp tôi dạy. Sắp dạy = `scheduled` và `end_time > now` (gồm lớp đang diễn ra) | FR-CLS-06 |
| GET | `/classes/income` | T | Thống kê thu nhập | FR-CLS-06 |
| GET/PUT | `/classes/{class_id}/my-tutor-review` | S | Xem/gửi đánh giá gia sư | FR-REV-01 |
| POST | `/classes` | T | Tạo lớp trực tiếp, **bị chặn** khi `ALLOW_DIRECT_CLASS_CREATION=false` (production) | — |

### 2.4 Thanh toán và vòng đời `/payments`
| Method | Đường dẫn | Vai trò | Chức năng | Yêu cầu |
|---|---|---|---|---|
| POST | `/payments/class-creation/request` | T | Tạo lớp nháp + link trả phí tạo lớp | FR-CLS-01..03 |
| POST | `/payments/classes/{class_id}/join/request` | S | Tạo booking + link trả học phí | FR-BOOK-01..03 |
| GET | `/payments/transactions/{transaction_ref}` | U (chủ giao dịch) | Trạng thái giao dịch | FR-BOOK-01 |
| POST | `/payments/providers/payos/webhook` | payOS | Nhận kết quả thanh toán (kiểm tra chữ ký) | FR-BOOK-01 |
| GET | `/payments/providers/payos/return` | - | Trang kết quả, mở deep link về app | FR-BOOK-01 |
| POST | `/payments/callback` | - | Callback chung (chế độ giả lập) | — |
| GET | `/payments/mock/checkout/{ref}` · `/mock/complete/{ref}` | - | Trang thanh toán giả lập (dev/test) | — |
| POST | `/payments/classes/{class_id}/confirm-teaching` | T | Xác nhận dạy | FR-CLS-04 |
| POST | `/payments/classes/{class_id}/cancel` | T | Hủy lớp, hoàn tiền học viên | FR-CLS-05 |
| GET | `/payments/classes/{class_id}/summary` · `/classes/by-code/{code}/summary` | T/A | Tổng quan thanh toán của lớp | FR-CLS-06 |
| GET | `/payments/classes/{class_id}/my-complaint` | S | Trạng thái khiếu nại của học viên cho lớp (`can_complain`, `unavailable_reason`, `deadline`, lý do, phản hồi) | FR-LIFE-04 |
| POST | `/payments/bookings/{booking_id}/complaints` | S | Gửi khiếu nại `{reason}`; trả trạng thái như trên. 400 ngoài khung giờ/đã chi trả, 409 đã khiếu nại | FR-LIFE-04, BR-17 |
| POST | `/payments/admin/bookings/{booking_id}/complaints` | A | Ghi nhận khiếu nại thay học viên (không áp hạn 2 giờ) | FR-LIFE-10 |
| GET | `/payments/admin/complaints?status=open\|resolved_valid\|resolved_rejected\|all` | A | Danh sách khiếu nại | FR-LIFE-05 |
| GET | `/payments/admin/payment-issues` | A | Lệnh chi trả gia sư / hoàn tiền học viên / hoàn phí tạo lớp thất bại chưa có lần thử lại thành công (`kind`, lớp, người nhận, số tiền, lý do) | FR-ADM-05 |
| POST | `/payments/complaints/resolve` | A | Xử lý khiếu nại | FR-LIFE-05 |
| POST | `/payments/classes/{class_id}/retry-payout` | A | Retry chi trả gia sư | FR-LIFE-08 |
| POST | `/payments/classes/{class_id}/retry-creation-fee-refund` | A | Retry hoàn phí tạo lớp | FR-LIFE-08 |
| POST | `/payments/bookings/{booking_id}/retry-refund` | A | Retry hoàn học phí | FR-LIFE-08 |
| POST | `/payments/providers/payos/confirm-webhook` | A | Đăng ký URL webhook với payOS | FR-ADM-02 |
| GET | `/payments/providers/payos/payout-account/balance` | A | Số dư tài khoản chi hộ | FR-ADM-02 |
| POST | `/payments/jobs/notify-classes-starting-soon` | J | Nhắc giờ học | FR-LIFE-02 |
| POST | `/payments/jobs/cancel-underfilled-classes` | J | Hủy lớp thiếu học viên | FR-LIFE-03 |
| POST | `/payments/jobs/release-eligible-payouts` | J | Chi trả gia sư, hủy lớp rỗng đã kết thúc | FR-LIFE-06, 07 |
| POST | `/payments/jobs/sync-payout-statuses` | J | Đồng bộ trạng thái chi hộ với payOS | FR-LIFE-09 |

### 2.5 Thông báo, địa điểm, hệ thống
| Method | Đường dẫn | Vai trò | Chức năng | Yêu cầu |
|---|---|---|---|---|
| GET | `/notifications` · `/notifications/cursor` | U | Danh sách (phân trang con trỏ) | FR-NOTI-01 |
| GET | `/notifications/unread-count` | U | Số chưa đọc | FR-NOTI-02 |
| POST | `/notifications/{id}/read` | U | Đánh dấu đã đọc | FR-NOTI-01 |
| DELETE | `/notifications` | U | Xóa tất cả của tôi | FR-NOTI-01 |
| POST | `/notifications/delete` | U | Xóa các thông báo đã chọn (`{ids}`, 1–200 id; id của người khác bị bỏ qua) | FR-NOTI-01 |
| DELETE | `/notifications/{id}` | U | Xóa một thông báo (404 nếu không phải của tôi) | FR-NOTI-01 |
| WS | `/notifications/ws?token=` | U | Sự kiện `notifications_changed`, `heartbeat` | FR-NOTI-02 |
| POST | `/notifications/push-tokens` · `/push-tokens/unregister` | U | Đăng ký/hủy token FCM | FR-NOTI-03 |
| GET | `/locations` | U | Địa điểm học đang hoạt động | FR-CLS-01 |
| POST / PATCH | `/locations` · `/locations/{id}` | A | Tạo/sửa/bật tắt địa điểm | FR-ADM-01 |
| GET | `/health/live` · `/health/ready` | - | Kiểm tra sức khỏe | FR-ADM-04 |

## 3. Mô hình dữ liệu

Bảng chính (chi tiết cột ở [`erd.md`](erd.md)): `users`, `student_profiles`, `teacher_profiles`, `topics`, `teacher_specialties`, `learning_locations`, `classes`, `bookings`, `payments`, `tutor_reviews`, `notifications`, `push_device_tokens`.

### 3.1 Trạng thái lớp (`classes.status`)
```
draft ──(trả phí tạo lớp)──▶ scheduled ──(hết giờ, chi trả xong)──▶ completed
  │                            │
  │                            ├─(gia sư hủy trước giờ học)──────────▶ cancelled
  │                            ├─(thiếu sĩ số, còn N giờ trước học)──▶ cancelled
  │                            └─(kết thúc mà không có học viên)────▶ cancelled
  └─(không thanh toán)── giữ draft, không hiển thị cho học viên
```
Trạng thái phụ: `creation_payment_status` (`pending → paid → refund_processing → refunded | refund_failed`), `tutor_confirmation_status` (`waiting_minimum → pending → confirmed`), `tutor_payout_status` (`pending | processing | on_hold | paid | withheld | failed`), `has_active_dispute`, `complaint_deadline`.

### 3.2 Booking (`bookings`)
| Trường | Giá trị |
|---|---|
| `status` | `payment_pending → confirmed → completed`, hoặc `cancelled`, `refunded` |
| `payment_status` | `pending → paid`, hoặc `refunded`, `failed` |
| `escrow_status` | `pending → held → released`, hoặc `refunded`, `disputed` |
| `complaint_status` | `none → open → resolved_valid | resolved_rejected` (một chiều, không mở lại). Kèm `complaint_reason` (lý do của học viên), `complaint_opened_by` (`student`/`admin`), `complaint_resolution_note`, `complaint_resolved_at` |

### 3.3 Giao dịch (`payments`)
`payment_type`: `class_creation`, `tuition` (thu); `payout` (chi gia sư), `refund_payout` (hoàn học phí), `creation_fee_refund_payout` (hoàn phí tạo lớp), `refund`.
`status`: `pending → processing → paid | released | refunded | failed`. Mỗi giao dịch có `transaction_ref` duy nhất (tiền tố `CLS`, `OUT`, `RFC`…) để đảm bảo idempotent.

### 3.4 Trường bổ sung của `ClassResponse`
`tuition_amount` (học phí mỗi học viên), `seats_left`, `is_full`, `location_district` (tách từ địa chỉ dạng "số nhà, Quận, Thành phố"), và theo người gọi: `is_registered`, `in_waitlist`, `waitlist_count` (người đang chờ chưa được báo). `PaymentResponse` và tra cứu giao dịch có `refund_kind = "class_full"` khi hoàn tiền vì lớp đã đủ.

### 3.5 Đồng bộ schema
Không dùng Alembic. Khi `AUTO_INIT_SCHEMA=true`: `Base.metadata.create_all` rồi `schema_sync.sync_schema()` chạy các bước `_ensure_*` idempotent (thêm cột thiếu, index hiệu năng). Thêm cột vào model có sẵn **bắt buộc** thêm bước `_ensure_*`; model mới phải được import trong `main.py` và `tests/conftest.py`.

## 4. Thiết kế module server

### 4.1 Thanh toán (`routes/payments.py`, `payment_gateways.py`)
- `create_provider_payment` / `create_provider_payout` / `verify_provider_callback` / `verify_provider_payout_destination`: lớp trừu tượng chọn payOS hoặc giả lập theo `PAYMENT_GATEWAY_MODE`, `PAYOS_MOCK_MODE`, `PAYOS_PAYOUT_MOCK_MODE`.
- Kiểm tra trước khi tạo giao dịch:
  - `_require_teacher_bank_account_for_class_creation` (BR-05) → 400.
  - `_require_student_bank_account_for_registration` (BR-04) → 400.
  - `_require_teacher_payout_destination` trước mọi lệnh chi cho gia sư → nếu thiếu, giao dịch `refund_failed`/`failed`, **không gọi payOS**.
- **Xác nhận thanh toán học phí (chống bán vượt chỗ, BR-13, BR-14):** khóa theo thứ tự `payments` → `classes` → `bookings` bằng `SELECT … FOR UPDATE` **kèm `populate_existing()`** để luôn đọc lại dòng sau khi giành được khóa (đối tượng đã có trong session sẽ không tự làm mới nếu thiếu `populate_existing`). Trong khóa: giao dịch đã ở trạng thái cuối → trả về luôn; booking đã xác nhận → trả về luôn; lớp không còn `scheduled` / chưa trả phí tạo lớp / đã đủ → hoàn tiền tự động; còn chỗ → tăng `current_participants`, booking `confirmed`, escrow `held`.
- Đăng ký lớp đã đủ → 409 ngay, không tạo link payOS. Hai request đăng ký trùng của cùng học viên → 409 (ràng buộc duy nhất `uq_booking_class_student`).
- `_refund_booking` của booking đang giữ chỗ, khi lớp còn `scheduled` và chưa bắt đầu: đồng bộ sĩ số và gọi `notify_waitlist_seat_available` (BR-15).
- Kết quả chi hộ lỗi được ghi log `_log_payout_failure` và gửi thông báo cho người nhận.

### 4.2 Job định kỳ
| Job | Tần suất (Cloud Scheduler) | Lọc | Hành động |
|---|---|---|---|
| notify-classes-starting-soon | 5 phút | Lớp `scheduled` sắp bắt đầu, chưa nhắc | Gửi `class_starting_soon`, ghi `starting_soon_notified_at` |
| cancel-underfilled-classes | 5 phút | `scheduled`, `now < start_time ≤ now + N giờ`, số booking hoạt động < `min_participants` | Hủy, hoàn học phí, hoàn phí tạo lớp nếu không còn học viên |
| release-eligible-payouts | 15 phút | `scheduled/completed`, `end_time ≤ now − 2 giờ`, không có khiếu nại | Chi tổng học phí giữ cho gia sư; lớp rỗng thì hủy và hoàn phí |
| sync-payout-statuses | 10 phút | Payout `pending/processing` | Hỏi payOS, cập nhật trạng thái, gửi thông báo |

`INTERNAL_JOB_RUNNER_ENABLED=true` chạy các job này trong tiến trình (dùng cho local); production để `false`.

### 4.3 Thông báo
- `notification_service.py` ghi bản ghi `notifications` (loại, tiêu đề, nội dung, dữ liệu kèm).
- `push_notification_service.py` gửi FCM tới các token của người nhận; lỗi push không làm hỏng nghiệp vụ.
- `notification_live_hub.py`: mỗi instance một vòng hỏi gộp 5 giây, phát `notifications_changed` cho đúng socket.

### 4.4 Đánh giá
`teacher_profiles.rating_avg` = trung bình tất cả `tutor_reviews.rating` của gia sư, làm tròn 1 chữ số, tính lại sau mỗi lần tạo/sửa (BR-11, FR-REV-02).

## 5. Thiết kế module app

| Feature (`client/lib/features/`) | Provider/viewmodel chính | Repository | Màn hình |
|---|---|---|---|
| `auth` | `authViewModelProvider` | `AuthRemoteRepository`, `AuthLocalRepository` | Đăng nhập, Đăng ký |
| `student` | `studentHomeViewModelProvider` | `StudentRemoteRepository` | Trang chủ, Chi tiết lớp, Lịch học |
| `tutor` | `tutorHomeViewModelProvider`, `createClassViewModelProvider` | (dùng `payments`, `student`) | Trang chủ gia sư, Tạo lớp, Chi tiết lớp dạy, Tổng quan thanh toán, Lịch dạy |
| `payments` | — | `PaymentsRemoteRepository` | Màn kết quả thanh toán (`/payment-return`) |
| `profile` | `myProfileViewModelProvider` | `MyProfileRepository`, `UserProfileRepository` | Hồ sơ, Sửa hồ sơ, Thiết lập ngân hàng, Hồ sơ người khác |
| `notifications` | `notificationsControllerProvider`, `unreadNotificationsCountProvider` | Remote, Local (cache), Live (WebSocket) | Thông báo |
| `search` | — | `UserSearchRepository` | Tìm người dùng, Tìm lớp |
| `schedule` | — | — | Lịch tuần/tháng (widget dùng chung) |
| `home` | — | — | Widget dùng chung cho trang chủ |

Provider dùng chung trong `core/`: `currentUserProvider`, `themeModeProvider` (theo hệ thống, lưu lựa chọn ở `SharedPreferences` khóa `theme_mode`), `appLocaleProvider`/`appStringsProvider`, `dioProvider`.

### 5.1 Cổng tài khoản ngân hàng
- Router **không** ép người dùng vào màn ngân hàng (FR-AUTH-07, FR-PROF-04).
- Route tạo lớp bọc trong `TeacherBankAccountGate`: thiếu tài khoản thì hiện màn giải thích và nút mở `/teacher/bank-setup` (FR-CLS-03).
- Chi tiết lớp của học viên hiện thẻ yêu cầu ngân hàng thay cho nút thanh toán khi thiếu (FR-BOOK-02).
- Màn thiết lập ngân hàng: nút quay lại, hoặc nút đóng về trang chủ khi không có trang trước.

## 6. Cấu hình

| Nhóm | Biến |
|---|---|
| Lõi | `DATABASE_URL`, `APP_ENV`, `STRICT_STARTUP_VALIDATION`, `AUTO_INIT_SCHEMA`, `DB_POOL_SIZE`, `DB_MAX_OVERFLOW` |
| Bảo mật | `JWT_SECRET`, `JWT_EXPIRE_MINUTES`, `ADMIN_CREATE_SECRET`, `JOB_SECRET`, `CORS_ALLOW_ORIGINS`, `CORS_ALLOW_ORIGIN_REGEX` |
| Nghiệp vụ | `CANCEL_UNDERFILLED_CLASSES_HOURS`, `ALLOW_DIRECT_CLASS_CREATION`, `INTERNAL_JOB_RUNNER_ENABLED` |
| URL | `SERVER_PUBLIC_URL`, `PAYMENT_PUBLIC_BASE_URL`, `STATIC_PUBLIC_URL` |
| payOS | `PAYMENT_GATEWAY_MODE`, `PAYOS_CLIENT_ID`, `PAYOS_API_KEY`, `PAYOS_CHECKSUM_KEY`, `PAYOS_PAYOUT_*`, `PAYOS_MOCK_MODE`, `PAYOS_PAYOUT_MOCK_MODE` |
| Tệp | `GCS_PROJECT`, `GCS_FORCE_REMOTE`, `LOCAL_UPLOAD_ROOT` |
| Google/Firebase | `GOOGLE_OAUTH_CLIENT_IDS`, `FCM_SERVICE_ACCOUNT_PATH`, `FCM_SERVICE_ACCOUNT_JSON` |
| App (`--dart-define`) | `SERVER_URL`, `GOOGLE_SERVER_CLIENT_ID`, `FCM_*`, `ENABLE_MANUAL_TEST_MOCKS` |

Giá trị production và cách đặt secret: [`deploy-gcp.md`](deploy-gcp.md).

## 7. Dữ liệu demo
`server/seed_demo.py` tạo 5 gia sư và 12 lớp demo (email `*.demo@example.com`). Gia sư demo không có tài khoản ngân hàng để mọi lệnh chi/hoàn dừng trước khi gọi payOS. `--remove` để xóa.
