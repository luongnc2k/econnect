# F01 — Tài khoản và đăng nhập

Yêu cầu: FR-AUTH-01..07 · Trạng thái: Đã có

## Mục tiêu
Cho người dùng tạo tài khoản theo vai trò và đăng nhập nhanh, giữ phiên giữa các lần mở app.

## Câu chuyện người dùng
- Là khách, tôi muốn đăng ký bằng email hoặc Google và chọn mình là học viên hay gia sư để dùng đúng chức năng.
- Là người dùng, tôi muốn mở app là vào thẳng trang chủ mà không phải đăng nhập lại.

## Luồng
1. **Đăng ký:** Chọn vai trò (thẻ Học viên/Gia sư) → nhập họ tên, email, mật khẩu → `POST /auth/signup` → thông báo "Tạo tài khoản thành công" → về màn đăng nhập.
2. **Đăng nhập:** Email + mật khẩu → `POST /auth/login` → lưu token (`SharedPreferences` khóa `x-auth-token`) → vào trang chủ theo vai trò.
3. **Google:** Nút "Tiếp tục với Google" → lấy ID token (serverClientId = Web client) → `POST /auth/google` (`allow_signup=true` ở màn đăng ký, kèm vai trò đã chọn).
4. **Khôi phục phiên:** Khi mở app gọi `GET /auth/`; lỗi 401 thì xóa token, về đăng nhập.
5. **Đăng xuất:** Ở Hồ sơ → xóa token, hồ sơ đã nạp, hủy token push.

## Màn hình
Đăng nhập, Đăng ký (thiết kế: [`../ui-design.md`](../ui-design.md)). Có chọn ngôn ngữ EN/VI ở góc trên.

## API
`POST /auth/signup`, `POST /auth/login`, `POST /auth/google`, `GET /auth/`.

## Quy tắc và trường hợp biên
- Mật khẩu ≥ 8 ký tự; email chuẩn hóa chữ thường; họ tên ≥ 2 ký tự.
- Email trùng → 400 "User with the same email already exists!".
- Trên Windows/Linux ẩn nút Google (plugin không hỗ trợ).
- Token hạn 7 ngày (`JWT_EXPIRE_MINUTES`).
- Thiếu tài khoản ngân hàng vẫn vào trang chủ bình thường.

## Tiêu chí nghiệm thu
- **AC-01** Given email chưa dùng, when đăng ký hợp lệ, then tài khoản được tạo và app về màn đăng nhập.
- **AC-02** Given tài khoản đúng, when đăng nhập, then vào trang chủ theo vai trò trong ≤ 3 giây (máy chủ đã khởi động).
- **AC-03** Given đã đăng nhập, when tắt và mở lại app, then vào thẳng trang chủ.
- **AC-04** Given sai mật khẩu, when đăng nhập, then hiện thông báo lỗi, không vào app.
- **AC-05** Given app chạy trên Windows, then không có nút đăng nhập Google.
- **AC-06** Given gia sư chưa có tài khoản ngân hàng, when đăng nhập, then vào trang chủ gia sư (không bị chuyển sang màn ngân hàng).
