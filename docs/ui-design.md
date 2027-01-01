# Thiết kế giao diện và hệ thống thiết kế

Phiên bản 1.0 · 30/12/2026 · Hiện thực NFR-ACC-01, NFR-UX-01 trong [`srs.md`](srs.md).

- **Bản thiết kế (mockup):** canvas "EConnect App Redesign" trên claude.ai (8 màn hình điện thoại + bảng logo). Chỉ chủ sở hữu mở được cho tới khi chia sẻ.
- **Mã nguồn:** `client/lib/core/theme/app_pallete.dart` (màu), `client/lib/core/theme/theme.dart` (component), `client/assets/fonts/` (font), `client/assets/images/logo.png`.

## 1. Nguyên tắc
1. **Tối giản, chuyên nghiệp kiểu app giáo dục:** nền sáng, thẻ trắng viền mảnh, một màu nhấn cho hành động chính.
2. **Ưu tiên điện thoại:** thiết kế ở 390×844; nội dung tối đa 480 px trên màn hình rộng.
3. **Tiếp cận được:** WCAG 2.2 AA (mục 5).
4. **Theo nền tảng:** theo chế độ sáng/tối của hệ thống (Apple HIG, Material 3).

## 2. Logo
Nền vuông bo góc navy `#13233A`, chữ **e** trắng trong vòng kết nối `#8EA6C4`, một nút xanh dương `#2D8CF0` bên trái và hai nút xanh lá `#6CC04A` bên phải. Icon app trên mọi nền tảng được vẽ từ cùng một bản (script `render_logo.py` trong lịch sử phát triển). Không thêm bóng đổ, không kéo giãn, khoảng trống tối thiểu quanh logo bằng 1/8 cạnh.

## 3. Màu sắc

| Token | Sáng | Tối | Dùng cho |
|---|---|---|---|
| `primary` | `#1E5EDB` | `#8AB0F7` | Nút chính, link, mục đang chọn |
| `onPrimary` | `#FFFFFF` | `#0F1B2D` | Chữ trên nút chính |
| `primaryContainer` | `#EEF3FD` | `#22344F` | Tag chủ đề, nền chọn nhẹ |
| `navy` / `tertiary` | `#13233A` | `#22344F` | Banner nổi bật, chip đang chọn |
| `success` chữ / nền / chữ dài | `#2F7D3E` / `#EAF6E7` / `#1F5129` | `#7DD78C` / `#183A2A` / `#B5EDBD` | Trạng thái tốt (đủ học viên, đã thanh toán) |
| `warning` chữ / nền / chữ dài | `#B45309` / `#FEF3E2` / `#7A3A06` | `#F4B266` / `#3D2A12` / `#FFDDAF` | Sắp hết chỗ, thiếu sĩ số tối thiểu, hoàn tiền |
| `danger` chữ / nền / chữ dài | `#C2353B` / `#FDECEC` / `#8E1F24` | `#F2777B` / `#4A1C22` / `#FFD9DB` | Lỗi, hủy, đăng xuất |
| `neutral` (lớp đã đủ) | `#13233A` / `#E8EDF5` | `#C9D6E8` / `#2A3B55` | Nhãn trung tính |
| Nền | `#F5F7FB` | `#0F1B2D` | Scaffold |
| Bề mặt (thẻ) | `#FFFFFF` | `#18273D` | Card, ô nhập |
| Chữ chính / phụ / mờ | `#0F1B2D` / `#5F6B7C` / `#667181` | `#FFFFFF` / `#A7B3C4` | |
| Viền thẻ (trang trí) | `#E4E9F0` | `#2A3B55` | Không yêu cầu tương phản |
| Viền ô nhập | `#848FA0` | `#62738C` | ≥ 3:1 (WCAG 1.4.11) |

Quy tắc:
- Dùng `Theme.of(context).colorScheme` thay cho mã màu cứng. Màu trạng thái lấy từ `context.status.success|warning|danger|info|neutral` (`core/theme/status_colors.dart`), mỗi loại có `fg` (icon, nhãn ngắn), `container` (nền) và `onContainer` (đoạn chữ dài trên nền đó), đổi theo chế độ sáng/tối.
- Không dùng `Pallete.success`, `Pallete.warning`, `Pallete.navy`, `Pallete.textPrimary`... trực tiếp trong widget: đó là màu của chế độ sáng, sang chế độ tối sẽ thành chữ tối trên nền tối hoặc khối sáng chói.
- Nhãn/pill dùng nền đặc `container`, không pha trong suốt màu chữ (nền pha 12% làm chữ cam/xanh lá tụt dưới 4,5:1).
- Ô chứa chữ dài (địa chỉ, ghi chú) phải giãn theo nội dung, không khóa tỉ lệ khung, để không tràn khi phóng chữ 200%.
- Mọi màu mới phải thêm vào `scripts/check_contrast.py` (script tự đọc `status_colors.dart`).

## 4. Chữ, khoảng cách, thành phần
- **Font:** Be Vietnam Pro (Regular 400, Medium 500, SemiBold 600, Bold 700), giấy phép SIL OFL.
- **Cỡ chữ:** tiêu đề màn 24–26/700, tiêu đề thanh 19/700, tiêu đề thẻ 16–17/600, nội dung 14–15, chú thích 12–13. Nhỏ nhất 12 (theme đặt `labelSmall` = 12 thay cho 11 mặc định của Material 3). Không khóa `textScaler`, không dùng `RichText` (bỏ qua cỡ chữ hệ thống) mà dùng `Text.rich`.
- **Bo góc:** nút và ô nhập 12, thẻ 16, banner 18, chip 18 (dạng viên thuốc), badge 10.
- **Khoảng cách:** lưới 4 px; lề màn 20–24; khoảng giữa nhóm 14–18.
- **Nút:** cao 52; chính (filled `primary`), phụ (viền `inputBorder`), chữ (text `primary`).
- **Ô nhập:** nền trắng, viền 1 px, focus 1,5 px `primary`, nhãn phía trên ô (gộp với ô qua `MergeSemantics`). Ô email/mật khẩu/mã có `autofillHints` (email, password, newPassword, oneTimeCode) và nằm trong `AutofillGroup`; ô mật khẩu có nút hiện/ẩn; phím Enter chuyển ô kế tiếp rồi gửi form.
- **Thanh điều hướng dưới:** cao 72, indicator `primaryContainer`, nhãn 12.
- **Trạng thái:** luôn có chữ (StatusBadge), không chỉ chấm màu. Màu đỏ (`error`) chỉ dành cho lỗi/hủy, không dùng để đánh dấu "có lớp" trên lịch.
- **Lịch học:** ngày có lớp nền `primaryContainer` + chấm, ngày đang chọn nền `primary`, hôm nay viền `primary`; mỗi ô đọc được "T4, 6/5, 1 lớp"; nút chuyển kỳ 48 px; ô giãn theo cỡ chữ.
- **Thẻ lớp (không ảnh bìa):** `ClassFeedCard` 220 px cho hàng ngang (chủ đề · trình độ, tên lớp 2 dòng, giáo viên ★, giờ, khu vực, học phí + nhãn sĩ số) và `ClassCompactTile` một dòng cho danh sách (khối giờ/thời lượng, tên, giáo viên ★, chủ đề · khu vực, học phí + nhãn). Nhãn sĩ số `ClassSeatBadge`: `x/y học viên` xanh; cam khi còn ≤ 2 chỗ; **Đã đủ x/x** xám navy có khóa; **Đã đăng ký** xanh có dấu tích; luôn có nhãn trợ năng ("4 trên 8 học viên đã đăng ký").

## 5. Khả năng tiếp cận (WCAG 2.2 AA)
| Tiêu chí | Cách đáp ứng | Kiểm tra |
|---|---|---|
| 1.4.3 Tương phản chữ ≥ 4,5:1 | Bảng màu mục 3 | `python scripts/check_contrast.py` (CI) |
| 1.4.11 Tương phản thành phần ≥ 3:1 | Viền ô nhập, icon | Như trên |
| 1.4.1 Không chỉ dùng màu | Badge có chữ; thông báo có tiêu đề | Review |
| 1.4.4 Phóng to chữ | Không khóa text scale | Thử 200% |
| 2.5.8 Vùng bấm ≥ 24×24 | Mọi nút ≥ 48 px (Material) / 44 pt (Apple HIG); không dùng `shrinkWrap`/`VisualDensity.compact` cho nút | `meetsGuideline(androidTapTargetGuideline)` trong test |
| 4.1.2 Tên, vai trò | `tooltip` cho nút chỉ có icon; `Semantics` cho thẻ chọn; vùng bấm tự làm (`GestureDetector`) phải có `Semantics(button, label)` | `labeledTapTargetGuideline`, TalkBack/VoiceOver |
| 1.3.5 Mục đích ô nhập | `autofillHints` cho email, tên, mật khẩu, mã | Test `accessibility_standards_test.dart` |
| 3.3.8 Xác thực dễ tiếp cận | Cho phép trình quản lý mật khẩu điền và dán mã | Như trên |

Còn hạn chế: ảnh bìa tạo lớp và avatar chữ cái có kích thước cố định (chữ tự thu nhỏ để không tràn).

Rà soát 31/12/2026: chụp các màn ở cả hai chế độ. Đã sửa ở chế độ tối: khung sĩ số tối thiểu (chữ trắng trên nền cam nhạt), chip chủ đề đang chọn (navy trên nền navy, 1,09:1), nhãn trạng thái/thông báo màu cam, xanh lá (≈3:1), thẻ giảng viên nền trắng, chữ xám cố định ở hồ sơ. Ở cả hai chế độ: ô thông tin chi tiết lớp tràn chữ và nhãn cỡ 10px (nay 12px), link "Xem tất cả" đổi sang màu nhấn.

Rà soát 01/01/2027 (Material 3, Apple HIG, WCAG 2.2 AA):
- Lịch học: ngày có lớp dùng màu đỏ báo lỗi, chữ 9–10 px, nút 34 px, ô khóa chiều cao (cắt chữ khi phóng to), không có nhãn đọc màn hình. Đã đổi sang màu nhấn, chữ ≥ 12, nút 48, ô giãn theo nội dung, thêm nhãn.
- Đăng nhập/đăng ký/quên mật khẩu: thêm tự điền, nút hiện/ẩn mật khẩu, phím Enter; link "Đăng ký"/"Đăng nhập" đổi từ `RichText` (không phóng chữ, không phải nút) sang `TextButton`; checkbox điều khoản có nhãn, bấm vào chữ cũng tick.
- Chữ 11 px ở nhãn trạng thái, thẻ lớp, thẻ gia sư nâng lên 12; `labelSmall` 12.
- Nút ngôn ngữ, Tuần/Tháng: bỏ thu gọn vùng bấm (40 → 48 px).
- "Xem tất cả", avatar trang chủ, thẻ gia sư ở chi tiết lớp, avatar học viên, ảnh bìa tạo lớp: có vai trò nút và tên; thẻ có hiệu ứng khi bấm.
- Banner "Lớp hôm nay" ở chế độ tối trùng màu nền: nâng lên `navySoft` + viền.
- Ô tìm kiếm giãn theo cỡ chữ, phím bàn phím là "Tìm".

## 6. Chế độ sáng/tối
Mặc định theo hệ thống (`ThemeMode.system`); nút chuyển ở header trang chủ; lựa chọn lưu ở `SharedPreferences` khóa `theme_mode`. Chế độ tối dùng nền navy, không dùng đen tuyệt đối; màu nhấn sáng hơn và chữ trên nút chính là navy.

## 7. Màn hình đã thiết kế
Đăng nhập, Đăng ký, Trang chủ học viên (hàng ngang), Buổi học (theo ngày), Bộ lọc, Chi tiết lớp (thường, đã đủ, đã đăng ký), Kết quả thanh toán khi lớp vừa đủ, Trang chủ gia sư, Tạo lớp, Hồ sơ, Thông báo. Các màn khác kế thừa theme chung.
