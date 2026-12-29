# Bộ đặc tả tính năng

Mỗi tính năng có một file theo cùng mẫu: **mục tiêu → câu chuyện người dùng → luồng → màn hình → API → quy tắc và trường hợp biên → tiêu chí nghiệm thu**. Mã yêu cầu tham chiếu [`../srs.md`](../srs.md); mã ca kiểm thử tham chiếu [`../test-plan.md`](../test-plan.md).

| Mã | Tính năng | File | Yêu cầu SRS | README kỹ thuật trong code |
|---|---|---|---|---|
| F01 | Tài khoản và đăng nhập | [`f01-auth.md`](f01-auth.md) | FR-AUTH-* | `client/lib/features/auth/README.md` |
| F02 | Hồ sơ và tài khoản ngân hàng | [`f02-profile-bank.md`](f02-profile-bank.md) | FR-PROF-* | `client/lib/features/profile/README.md` |
| F03 | Khám phá và tìm kiếm lớp | [`f03-discovery.md`](f03-discovery.md) | FR-DISC-* | `features/student`, `features/search`, `features/home` |
| F04 | Đăng ký lớp và thanh toán học phí | [`f04-booking-payment.md`](f04-booking-payment.md) | FR-BOOK-* | `client/lib/features/payments/README.md` |
| F05 | Tạo và quản lý lớp (gia sư) | [`f05-tutor-classes.md`](f05-tutor-classes.md) | FR-CLS-* | `client/lib/features/tutor/README.md` |
| F06 | Vòng đời buổi học: chi trả, hoàn tiền, khiếu nại | [`f06-class-lifecycle.md`](f06-class-lifecycle.md) | FR-LIFE-*, BR-08..10 | `client/lib/features/payments/README.md` |
| F07 | Thông báo | [`f07-notifications.md`](f07-notifications.md) | FR-NOTI-* | `client/lib/features/notifications/README.md` |
| F08 | Đánh giá gia sư | [`f08-reviews.md`](f08-reviews.md) | FR-REV-* | — |
| F09 | Vận hành (admin, job) | [`f09-operations.md`](f09-operations.md) | FR-ADM-* | [`../admin-operations.md`](../admin-operations.md) |

## Mẫu cho tính năng mới

```markdown
# Fxx — Tên tính năng
Yêu cầu: FR-… · Trạng thái: Kế hoạch | Một phần | Đã có
## Mục tiêu
## Câu chuyện người dùng   (Là <vai trò>, tôi muốn <việc> để <lợi ích>)
## Luồng chính và luồng thay thế
## Màn hình
## API
## Quy tắc và trường hợp biên
## Tiêu chí nghiệm thu     (Given / When / Then, đánh số AC-xx)
```
