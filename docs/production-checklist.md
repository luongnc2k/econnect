# Checklist Production EConnect

Checklist này dùng để chốt release cho cả backend, mobile app, và luồng payment/payout.

## 1. Secret và môi trường

- [ ] `APP_ENV=production`
- [ ] `STRICT_STARTUP_VALIDATION=true`
- [ ] `JWT_SECRET` đã đổi khỏi giá trị mặc định và dài tối thiểu 32 ký tự
- [ ] `ADMIN_CREATE_SECRET` và `JOB_SECRET` đã đổi khỏi giá trị mẫu
- [ ] `DATABASE_URL` đang trỏ tới production database đúng
- [ ] `PAYMENT_GATEWAY_MODE=live` hoặc giá trị production tương đương, không còn mock
- [ ] `PAYOS_CLIENT_ID`, `PAYOS_API_KEY`, `PAYOS_CHECKSUM_KEY` đã được cấp đúng
- [ ] `PAYOS_PAYOUT_CLIENT_ID`, `PAYOS_PAYOUT_API_KEY`, `PAYOS_PAYOUT_CHECKSUM_KEY` đã được cấp đúng cho kênh payout
- [ ] `PAYMENT_PUBLIC_BASE_URL` là HTTPS public URL đúng
- [ ] `SERVER_PUBLIC_URL` là HTTPS public URL đúng
- [ ] `STATIC_PUBLIC_URL` đã được cấu hình đúng nếu backend còn fallback sang local `/static/...`
- [ ] `CORS_ALLOW_ORIGINS` chỉ chứa các domain frontend thực tế, không dùng `*`
- [ ] `AUTO_INIT_SCHEMA=false` trên production
- [ ] `INTERNAL_JOB_RUNNER_ENABLED` và `INTERNAL_JOB_RUNNER_INTERVAL_SECONDS` đã được chốt đúng theo mô hình vận hành
- [ ] `CANCEL_UNDERFILLED_CLASSES_HOURS` đã được chốt đúng theo rule hủy lớp thiếu học viên của production

## 2. Database và storage

- [ ] Đã chạy migration/schema update có kiểm soát trước khi rollout
- [ ] Backup database gần nhất đã sẵn sàng và đã test restore
- [ ] `MINIO_*` hoặc storage production đã cấu hình đúng
- [ ] Quy trình xóa/ghi avatar, teacher documents, và thumbnails đã test trên storage thật

## 3. Backend sẵn sàng vận hành

- [ ] `python -m compileall -q server`
- [ ] `python scripts/check_backend_imports.py`
- [ ] `pytest server/tests -q`
- [ ] `/health/live` trả `200`
- [ ] `/health/ready` trả `200`
- [ ] Login không lộ thông tin phân biệt email tồn tại hay sai mật khẩu
- [ ] Public profile/search không lộ email, số điện thoại, bank info, verification docs
- [ ] Job endpoint chỉ gọi được bằng admin token hoặc `x-job-secret`
- [ ] Mock payment routes không mở trên production

## 4. payOS payment và payout

- [ ] Đã gọi `POST /payments/providers/payos/confirm-webhook` cho public webhook URL
- [ ] Đã test creation fee payment end-to-end với payOS thật
- [ ] Đã test student tuition payment end-to-end với payOS thật
- [x] Đã test poll status và webhook idempotency cho giao dịch thành công/thất bại (cổng giả lập, `server/tests/test_payment_e2e_flows.py`, 01/01/2027; vẫn cần thử với payOS thật ở mục 7.1)
- [ ] Đã test payout balance endpoint với credential production
- [ ] Đã test release payout cho tutor có `bank_bin` và `bank_account_number`
- [ ] Đã test `sync-payout-statuses` và `retry-payout`
- [ ] IP public outbound của backend đã được thêm vào `my.payos.vn > Kênh chuyển tiền > Quản lý IP` cho các API payout thật và verify tài khoản ngân hàng
- [ ] Đã có quy trình đối soát `transaction_ref` và `provider_order_id`

## 5. Phát hành mobile app

- [ ] Release build truyền `--dart-define=SERVER_URL=https://econnect-server-327836936974.asia-southeast1.run.app` (URL Cloud Run hiện tại) hoặc custom domain đã map. Bắt buộc — không truyền sẽ fail check `isReleaseReady` trong `main.dart` vì `defaultValue` của `SERVER_URL` là `''`.
- [ ] Release build không còn `ENABLE_MANUAL_TEST_MOCKS=true`
- [ ] `dart analyze`
- [ ] `flutter test`
- [ ] Đã test login, search, public profile, payment, profile edit trên build release/staging
- [ ] Đã test app trên Android/iOS với backend production-like

## 6. Quan sát hệ thống và vận hành

- [ ] Log aggregation/monitoring đã sẵn sàng
- [ ] Alert cho `/health/ready` và lỗi payment/payout đã được cấu hình
- [ ] Có dashboard hoặc query để theo dõi creation fee, tuition, escrow, payout
- [ ] Có runbook cho lỗi webhook, payout fail, và DB outage

## 7. Trước khi mở cho người dùng thật (cập nhật 30/12/2026)

Đã làm trong code:
- [x] Xóa dữ liệu demo trên production (giữ lại 1 lớp demo có thanh toán thật của học viên "Lương", lớp "Small talk nơi công sở" 01/01/2027; xử lý sau khi lớp qua)
- [x] Production tắt `/docs`, `/redoc`, `/openapi.json`
- [x] Trang `/legal/terms`, `/legal/privacy`, `/legal/account-deletion`; app bắt buộc tick đồng ý khi đăng ký
- [x] Xóa tài khoản trong app (`DELETE /profile/me`), đáp ứng yêu cầu của Google Play
- [x] Học viên tự hủy trước 12 giờ, hoàn 100%
- [x] Khu vực Admin trong app: khiếu nại, chi trả/hoàn tiền lỗi

Người vận hành cần làm:
- [x] Điền `OPERATOR_NAME`, `OPERATOR_ADDRESS`, `OPERATOR_EMAIL`, `EFFECTIVE_DATE` trong `server/routes/legal.py` (bản tạm 30/12/2026, cần cập nhật khi có thông tin chính thức)
- [ ] Đọc lại nội dung pháp lý (nên có người hiểu luật xem qua) và xác nhận email liên hệ nhận được thư
- [ ] Bật gửi email (Gmail SMTP, xem `docs/deploy-gcp.md` mục "Bật gửi email"), rồi thử: đăng ký bằng email → nhận mã → đăng nhập; Quên mật khẩu → nhận mã → đăng nhập bằng mật khẩu mới
- [x] Bật sao lưu tự động Cloud SQL (hằng ngày 02:00 giờ VN, giữ 7 bản) và chống xóa instance `econnect-db` (30/12/2026)
- [ ] Thử khôi phục một bản sao lưu vào instance tạm (không khôi phục đè lên `econnect-db`)
- [ ] Thử tiền thật với lớp nhỏ (xem 7.1)
- [ ] Google Play Console: URL chính sách bảo mật = `<SERVER_URL>/legal/privacy`, URL xóa tài khoản = `<SERVER_URL>/legal/account-deletion`, khai báo Data safety (tên, email, SĐT, tài khoản ngân hàng, lịch sử giao dịch; mã hóa khi truyền; người dùng yêu cầu xóa được)
- [ ] Tạo tài khoản admin vận hành (`POST /auth/create-admin`) và đăng nhập app để thấy khu vực Admin

### 7.1 Thử tiền thật (payOS live)

Dùng 1 tài khoản gia sư và 2 tài khoản học viên thật, lớp giá nhỏ (ví dụ 20.000đ, sĩ số tối đa 2 → 10.000đ/học viên).

1. Gia sư tạo lớp, trả phí tạo lớp 2.000đ → lớp hiện ở tab Buổi học.
2. Học viên A và B đăng ký, thanh toán 10.000đ mỗi người → sĩ số 2/2, cả hai thấy "Đã đăng ký".
3. Học viên B bấm "Hủy đăng ký" (trước giờ học ≥ 12h) → B nhận lại 10.000đ vào tài khoản ngân hàng, sĩ số 1/2, gia sư nhận thông báo.
4. Để lớp diễn ra; học viên A gửi khiếu nại trong giờ học → admin vào khu vực Admin, **Từ chối** kèm lý do.
5. Sau giờ kết thúc + 2h, job chi trả chạy → gia sư nhận 10.000đ.
6. Nếu bước 3 hoặc 5 lỗi: mục "Chi trả lỗi" trong khu vực Admin phải hiện lệnh, sửa nguyên nhân rồi bấm "Thử lại".

Đối chiếu số tiền trên my.payos.vn với bảng `payments` sau mỗi bước.

## 8. Go/No-Go

- [ ] Có người chịu trách nhiệm rollout
- [ ] Có cửa sổ rollback và rollback plan
- [ ] Có người trực sau release cho payment/payout
- [ ] Đã chốt “go” sau khi hoàn thành tất cả mục bắt buộc bên trên
