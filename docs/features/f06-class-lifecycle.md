# F06 — Vòng đời buổi học: chi trả, hoàn tiền, khiếu nại

Yêu cầu: FR-LIFE-01..11, BR-08..10, BR-16..17 · Trạng thái: Đã có

## Mục tiêu
Tự động hóa toàn bộ phần tiền sau khi lớp được mở: nhắc lịch, hủy lớp thiếu người, giữ tiền, chi trả, hoàn tiền, xử lý khiếu nại.

## Dòng thời gian một buổi học

| Thời điểm | Sự kiện | Ai/Job |
|---|---|---|
| Đủ sĩ số tối thiểu | Báo gia sư xác nhận dạy (`minimum_participants_reached`) | Server, khi xác nhận thanh toán |
| Gia sư xác nhận | Báo học viên (`tutor_confirmed_teaching`) | Gia sư |
| Trước giờ học | Nhắc gia sư và học viên (`class_starting_soon`), một lần | Job nhắc, 5 phút |
| Còn N giờ (mặc định 4) mà chưa đủ tối thiểu | Hủy lớp, hoàn học phí, hoàn phí tạo lớp nếu không còn ai (`class_cancelled`, `refund_issued`) | Job hủy, 5 phút |
| Kết thúc → +2 giờ | Cửa sổ khiếu nại | Học viên |
| ≥ 2 giờ sau kết thúc, không khiếu nại mở | Chi tổng học phí giữ cho gia sư (`payout_updated`) | Job chi trả, 15 phút |
| Payout đang xử lý | Đồng bộ với payOS | Job đồng bộ, 10 phút |
| Kết thúc mà không có học viên | Hủy lớp, hoàn phí tạo lớp | Job chi trả |

## Khiếu nại
1. **Học viên gửi trong app:** màn chi tiết lớp hiện thẻ "Buổi học có vấn đề?" từ giờ bắt đầu đến 2 giờ sau khi kết thúc (`GET /payments/classes/{id}/my-complaint` trả `can_complain`). Bấm "Gửi khiếu nại" → nhập lý do (≤ 1000 ký tự) và xác nhận "mỗi buổi chỉ khiếu nại một lần" → `POST /payments/bookings/{id}/complaints`. Kết quả: `complaint_status=open`, lớp `has_active_dispute=true`, chi trả `on_hold`. Gia sư, học viên và admin nhận `dispute_opened`.
   - **Qua hotline:** admin ghi nhận thay bằng `POST /payments/admin/bookings/{id}/complaints`, không áp hạn 2 giờ nhưng chỉ khi lớp chưa được chi trả. Thẻ của học viên ghi "ghi nhận qua hotline".
   - Job chi trả khóa lớp và đọc lại `has_active_dispute` trước khi chi, nên khiếu nại vừa mở không bị bỏ sót.
   - Mỗi booking chỉ khiếu nại một lần (BR-17); gửi lại trả 409.
2. Admin xem danh sách `GET /payments/admin/complaints?status=open` rồi xử lý (`POST /payments/complaints/resolve`): chấp nhận → hoàn tiền **riêng học viên đó**, học phí của các học viên khác vẫn chi cho gia sư (BR-16); từ chối → booking trở lại `held`, tiếp tục chi trả. Hai bên nhận `dispute_resolved`. Hết khiếu nại mở thì lớp về `pending` (còn tiền giữ) hoặc `withheld` (không còn gì để chi). Ghi chú của admin lưu ở `complaint_resolution_note` và hiện trên thẻ khiếu nại của học viên; lý do ban đầu giữ nguyên.

## Lỗi và retry
- Chi hộ thất bại → trạng thái `failed`/`refund_failed`, ghi log, thông báo người nhận; admin retry: `retry-payout`, `retry-creation-fee-refund`, `retry-refund`.
- Người nhận thiếu tài khoản ngân hàng → không gọi payOS, ghi thất bại; bổ sung tài khoản rồi admin retry.

## Tiêu chí nghiệm thu
- **AC-01** Given lớp còn 4 giờ nữa bắt đầu mà chưa đủ tối thiểu, when job chạy, then lớp `cancelled`, học viên đã trả tiền được tạo lệnh hoàn.
- **AC-02** Given lớp kết thúc 2 giờ, không khiếu nại, when job chạy, then tạo đúng một payout cho gia sư bằng tổng học phí giữ.
- **AC-03** Given khiếu nại mở, then không chi trả cho đến khi admin xử lý.
- **AC-04** Given quá 2 giờ sau kết thúc, when học viên khiếu nại, then bị từ chối với thông báo hết hạn.
- **AC-05** Given job chạy lại nhiều lần, then không tạo payout/hoàn tiền trùng.
- **AC-06** Given khiếu nại đã bị từ chối, when học viên gửi lại trong hạn, then bị từ chối (409) và chi trả không bị giữ lại.
- **AC-07** Given lớp đã kết thúc 2 giờ 10 phút, chưa chi trả, when admin ghi nhận khiếu nại qua hotline, then job không chi trả cho đến khi xử lý.
- **AC-08** Given lớp đã chi trả cho gia sư, when admin ghi nhận khiếu nại, then bị từ chối (400).
