# SRS — Đặc tả yêu cầu phần mềm EConnect

Phiên bản 1.1 · 30/12/2026 · Cấu trúc theo ISO/IEC/IEEE 29148. Xem quy ước mã yêu cầu ở [`README.md`](README.md).

## 1. Giới thiệu

### 1.1 Mục đích
Tài liệu mô tả đầy đủ yêu cầu chức năng, quy tắc nghiệp vụ và yêu cầu phi chức năng của EConnect. Đây là cơ sở cho thiết kế ([`hld.md`](hld.md), [`dld.md`](dld.md)), đặc tả tính năng ([`features/`](features/README.md)) và kiểm thử ([`test-plan.md`](test-plan.md)).

### 1.2 Phạm vi sản phẩm
EConnect là nền tảng kết nối gia sư và học viên cho các buổi học tiếng Anh **trực tiếp** tại địa điểm học do hệ thống quản lý (quán cà phê, phòng học). Gia sư mở buổi học, trả phí tạo lớp; học viên tìm và đăng ký buổi học, trả học phí qua payOS. Hệ thống giữ học phí (escrow) đến sau buổi học, xử lý khiếu nại, rồi chi trả cho gia sư hoặc hoàn tiền cho học viên.

Ngoài phạm vi: học trực tuyến (video call), nhắn tin giữa người dùng, ví điện tử nội bộ, nhiều đơn vị tiền tệ (chỉ VND).

### 1.3 Thuật ngữ

| Thuật ngữ | Nghĩa |
|---|---|
| Gia sư (tutor, teacher) | Người mở và dạy buổi học. Vai trò `teacher`. |
| Học viên (student) | Người đăng ký và tham gia buổi học. Vai trò `student`. |
| Admin | Người vận hành: xử lý khiếu nại, retry chi trả/hoàn tiền, quản lý địa điểm. |
| Buổi học / lớp (class) | Một buổi học có thời gian, địa điểm, sĩ số tối thiểu/tối đa và giá. |
| Mã lớp | Mã dạng `CLS-YYMMDD-XXXX` dùng để tra cứu. |
| Phí tạo lớp | Phí gia sư trả để mở lớp. |
| Học phí | Số tiền mỗi học viên trả khi đăng ký. |
| Escrow | Học phí được hệ thống giữ cho đến khi đủ điều kiện chi trả hoặc hoàn tiền. |
| Payout | Chuyển tiền từ tài khoản payOS của hệ thống sang tài khoản ngân hàng người nhận. |
| payOS | Cổng thanh toán và chi hộ (PSP) duy nhất của hệ thống. |

### 1.4 Tài liệu tham chiếu
ISO/IEC/IEEE 29148:2018; WCAG 2.2; Apple Human Interface Guidelines; Material Design 3; tài liệu API payOS; [`erd.md`](erd.md); `client/lib/features/payments/README.md` (sơ đồ tuần tự thanh toán).

## 2. Mô tả tổng quan

### 2.1 Bối cảnh
App di động gọi REST API và WebSocket của backend. Backend lưu dữ liệu ở PostgreSQL (Cloud SQL), file ở Google Cloud Storage, thanh toán và chi hộ qua payOS, gửi push qua Firebase Cloud Messaging, xác thực Google qua Google Identity. Bốn job định kỳ do Cloud Scheduler gọi. Chi tiết ở [`hld.md`](hld.md).

### 2.2 Tác nhân

| Tác nhân | Mục tiêu chính |
|---|---|
| Khách (chưa đăng nhập) | Đăng ký, đăng nhập |
| Học viên | Tìm lớp, đăng ký và thanh toán, theo dõi lịch học, khiếu nại, đánh giá gia sư |
| Gia sư | Tạo lớp, trả phí tạo lớp, xác nhận dạy, hủy lớp, theo dõi lịch dạy và thu nhập |
| Admin | Xử lý khiếu nại, retry chi trả/hoàn tiền, quản lý địa điểm học, xem số dư payOS |
| Hệ thống (job) | Nhắc lịch, hủy lớp thiếu học viên, chi trả, đồng bộ trạng thái chi trả |
| payOS | Thông báo kết quả thanh toán (webhook), thực hiện chi hộ |

### 2.3 Môi trường vận hành
- App: Android 7+ (minSdk theo Flutter), iOS 13+, trình duyệt hiện đại, Windows 10+ (bản desktop dùng để thử nghiệm, không có push và đăng nhập Google).
- Backend: Cloud Run, vùng `asia-southeast1`; PostgreSQL 15.
- Ngôn ngữ giao diện: Tiếng Việt và tiếng Anh. Giao diện sáng và tối.

### 2.4 Ràng buộc
- Chỉ dùng payOS cho thu và chi; mọi số tiền tính bằng VND, làm tròn đến đồng.
- Backend không dùng công cụ migration; schema tự đồng bộ khi khởi động (xem [`dld.md`](dld.md)).
- Gói hạ tầng hiện tại là cấu hình tiết kiệm (vài trăm người dùng đồng thời), xem [`scaling-roadmap.md`](scaling-roadmap.md).

### 2.5 Giả định và phụ thuộc
- Người dùng có tài khoản ngân hàng Việt Nam hỗ trợ chuyển khoản qua payOS.
- Địa điểm học do admin tạo sẵn; gia sư chỉ chọn trong danh sách.
- payOS và Firebase sẵn sàng; khi payOS lỗi, giao dịch giữ trạng thái chờ và có thể retry.

## 3. Yêu cầu chức năng

Trạng thái: `Đã có` / `Một phần` / `Kế hoạch`. Tất cả yêu cầu dưới đây đang ở trạng thái `Đã có` trừ khi ghi khác.

### 3.1 Tài khoản và xác thực (AUTH)

| Mã | Yêu cầu | Ưu tiên |
|---|---|---|
| FR-AUTH-01 | Khách đăng ký bằng họ tên (≥ 2 ký tự), email hợp lệ, mật khẩu (≥ 8 ký tự) và vai trò Học viên hoặc Gia sư. Email là duy nhất. | P1 |
| FR-AUTH-02 | Người dùng đăng nhập bằng email và mật khẩu, nhận JWT dùng cho các yêu cầu sau. | P1 |
| FR-AUTH-03 | Người dùng đăng nhập hoặc đăng ký bằng Google trên Android, iOS, macOS, web. Trên Windows/Linux nút Google bị ẩn. | P2 |
| FR-AUTH-04 | App khôi phục phiên khi mở lại nếu token còn hiệu lực; token hết hạn thì về màn đăng nhập. | P1 |
| FR-AUTH-05 | Người dùng đăng xuất; app xóa token và dữ liệu hồ sơ đã nạp. | P1 |
| FR-AUTH-06 | Admin chỉ được tạo qua API riêng có khóa bí mật `x-admin-secret`, không qua màn đăng ký. | P1 |
| FR-AUTH-07 | Sau đăng nhập, người dùng vào trang chủ theo vai trò (admin vào khu vực `/admin`). Thiếu tài khoản ngân hàng **không** chặn vào app. | P1 |
| FR-AUTH-09 | Khi đã cấu hình gửi email (SMTP), tài khoản đăng ký bằng email phải nhập mã 6 số gửi qua email trước khi đăng nhập (server trả 428 nếu chưa xác minh). Tài khoản Google và tài khoản cũ coi như đã xác minh. | P1 |
| FR-AUTH-10 | Quên mật khẩu: nhập email, nhận mã 6 số (hiệu lực 15 phút, tối đa 5 lần nhập sai, gửi lại sau 60 giây), đặt mật khẩu mới. Không tiết lộ email có tồn tại hay không. Chưa cấu hình email thì hướng dẫn gọi hotline. | P1 |
| FR-AUTH-11 | Token của tài khoản đã xóa hoặc bị khóa bị từ chối ở mọi API (401). | P1 |
| FR-AUTH-08 | Khi đăng ký (cả bằng Google), người dùng phải tick đồng ý Điều khoản sử dụng và Chính sách bảo mật; hai trang này phục vụ công khai tại `/legal/terms`, `/legal/privacy`. | P1 |

### 3.2 Hồ sơ và tài khoản ngân hàng (PROF)

| Mã | Yêu cầu | Ưu tiên |
|---|---|---|
| FR-PROF-01 | Người dùng xem và sửa hồ sơ của mình: họ tên, số điện thoại, ảnh đại diện; học viên có trình độ, mục tiêu; gia sư có tiểu sử, quốc tịch, ngôn ngữ mẹ đẻ, số năm kinh nghiệm, chứng chỉ. | P1 |
| FR-PROF-02 | Người dùng tải ảnh đại diện; gia sư tải tài liệu xác minh. | P2 |
| FR-PROF-03 | Người dùng cập nhật tài khoản ngân hàng (ngân hàng, BIN, số tài khoản, chủ tài khoản viết HOA không dấu). Gia sư phải qua bước xác minh tài khoản với payOS trước khi lưu. | P1 |
| FR-PROF-04 | Màn thiết lập ngân hàng luôn thoát được (quay lại, hoặc đóng về trang chủ). | P1 |
| FR-PROF-05 | Người dùng xem hồ sơ công khai của người khác (gia sư: chuyên môn, đánh giá, số buổi đã dạy). | P1 |
| FR-PROF-06 | Người dùng tự xóa tài khoản trong mục Hồ sơ (gõ XOA để xác nhận). Hệ thống ẩn danh họ tên, email, số điện thoại, ảnh, ngân hàng, hồ sơ, tài liệu và xóa push token; giữ lịch sử giao dịch ẩn danh. Từ chối khi còn lớp/học phí/khiếu nại đang xử lý (BR-19). Hướng dẫn công khai tại `/legal/account-deletion`. | P1 |

### 3.3 Khám phá và tìm kiếm (DISC)

| Mã | Yêu cầu | Ưu tiên |
|---|---|---|
| FR-DISC-01 | Trang chủ học viên hiển thị các buổi học sắp diễn ra, lọc theo chủ đề. | P1 |
| FR-DISC-02 | Trang chủ hiển thị giảng viên nổi bật. | P2 |
| FR-DISC-03 | Tìm người dùng theo tên, số điện thoại; tìm lớp theo tên hoặc mã lớp. | P1 |
| FR-DISC-04 | Chi tiết lớp hiển thị chủ đề, trình độ, thời gian, địa điểm, sĩ số hiện tại/tối đa, học phí mỗi học viên, gia sư, tài liệu, ảnh đại diện học viên đã đăng ký. | P1 |
| FR-DISC-05 | Thẻ lớp khi lướt chỉ hiện thông tin cơ bản, không có ảnh bìa: chủ đề và trình độ, tên lớp, tên giáo viên và số sao, thời gian, khu vực, học phí, nhãn sĩ số `x/y học viên` (hoặc **Đã đủ x/x**, **Đã đăng ký**). Chi tiết đầy đủ ở màn Chi tiết lớp. | P1 |
| FR-DISC-06 | Trang chủ gồm các hàng lướt ngang: Lớp của bạn hôm nay (nếu có), Sắp diễn ra, Sắp đủ người (còn ≤ 2 chỗ), Theo chủ đề (kèm số lớp), Cuối tuần này; chỉ gồm lớp còn chỗ. Bấm một chủ đề hoặc "Xem tất cả" mở tab Buổi học đã lọc sẵn. | P1 |
| FR-DISC-07 | Tab Buổi học: tìm theo tên lớp, chủ đề, tên gia sư hoặc mã lớp; chọn nhanh ngày (Tất cả, Hôm nay, Ngày mai, Cuối tuần, Chọn ngày); bộ lọc chủ đề (nhiều), trình độ, khung giờ (Sáng/Chiều/Tối), khu vực (quận), khoảng học phí, ẩn lớp đã đủ; sắp xếp Sớm nhất, Học phí thấp, Đánh giá cao, Sắp đủ người; nhóm theo ngày; tải thêm 20 lớp mỗi lần khi cuộn. | P1 |
| FR-DISC-08 | Lớp đã đủ vẫn hiển thị trong tab Buổi học (thẻ nhạt, xếp cuối mỗi ngày/cuối danh sách) để học viên theo dõi, trừ khi bật "Ẩn lớp đã đủ". | P2 |

### 3.4 Đăng ký và thanh toán học phí (BOOK)

| Mã | Yêu cầu | Ưu tiên |
|---|---|---|
| FR-BOOK-01 | Học viên đăng ký buổi học và thanh toán học phí qua link payOS; app mở trang thanh toán và nhận kết quả qua deep link `econnect://payment-return`. | P1 |
| FR-BOOK-02 | Học viên chưa có đủ tài khoản ngân hàng nhận hoàn tiền thì không đăng ký được; app hiện yêu cầu bổ sung và mở màn thiết lập. | P1 |
| FR-BOOK-03 | Học viên tiếp tục giao dịch đang chờ thay vì tạo giao dịch mới. | P2 |
| FR-BOOK-04 | Học viên xem trạng thái đăng ký của mình với từng lớp. | P1 |
| FR-BOOK-05 | Học viên xem lịch học: sắp học và đã học. | P1 |
| FR-BOOK-06 | Lớp đã đủ: nút đăng ký bị thay bằng thông báo "Lớp đã đủ x/x học viên"; server từ chối tạo giao dịch (409). Học viên đã có tên trong lớp thấy trạng thái "Bạn đã đăng ký" thay vì "đã đủ". | P1 |
| FR-BOOK-07 | **Báo tôi khi có chỗ:** học viên bật/tắt nhận thông báo cho một lớp đã đủ; hiển thị số người đang chờ. Khi một chỗ được giải phóng trước giờ học, mọi người đang chờ nhận thông báo `class_seat_available`; thông báo không giữ chỗ. | P2 |
| FR-BOOK-08 | Nếu lớp đầy trong lúc học viên đang thanh toán, màn kết quả thanh toán hiện "Lớp vừa đủ học viên", số tiền hoàn, gợi ý lớp khác còn chỗ; học viên nhận thông báo hoàn tiền có ghi lý do. | P1 |

### 3.5 Tạo và quản lý lớp của gia sư (CLS)

| Mã | Yêu cầu | Ưu tiên |
|---|---|---|
| FR-CLS-01 | Gia sư tạo lớp: chủ đề, tiêu đề (≤ 100 ký tự), mô tả, trình độ, địa điểm (từ danh sách), giờ bắt đầu/kết thúc, sĩ số tối thiểu/tối đa, giá, ảnh bìa, tài liệu (PDF, DOC, DOCX). | P1 |
| FR-CLS-02 | Lớp chỉ được công bố sau khi gia sư trả phí tạo lớp qua payOS; trước đó lớp ở trạng thái nháp. | P1 |
| FR-CLS-03 | Gia sư chưa có tài khoản ngân hàng nhận tiền thì không tạo được lớp; app hiện giải thích và nút thiết lập. | P1 |
| FR-CLS-04 | Gia sư xác nhận sẽ dạy khi lớp đạt sĩ số tối thiểu, từ thông báo hoặc trong màn chi tiết lớp. Nếu sĩ số tụt dưới tối thiểu (học viên hủy), lớp quay lại chờ đủ người và gia sư xác nhận lại. | P1 |
| FR-CLS-07 | Giờ bắt đầu phải cách lúc tạo ít nhất `CANCEL_UNDERFILLED_CLASSES_HOURS` + 1 giờ (mặc định 5 giờ), để lớp không bị tự hủy ngay. Học phí mỗi học viên (giá ÷ sĩ số tối đa) tối thiểu 10.000đ. | P1 |
| FR-CLS-08 | Học viên thấy sĩ số tối thiểu, số còn thiếu và mốc tự hủy trên thẻ lớp và chi tiết lớp; gia sư thấy cảnh báo này khi tạo lớp và trong chi tiết lớp. | P1 |
| FR-CLS-05 | Gia sư hủy lớp trước giờ bắt đầu; học viên được hoàn học phí. | P1 |
| FR-CLS-06 | Gia sư xem lịch dạy (lịch tuần/tháng), lớp của mình, tổng quan thanh toán theo mã lớp và thu nhập. | P1 |

### 3.6 Vòng đời buổi học, chi trả, hoàn tiền, khiếu nại (LIFE)

| Mã | Yêu cầu | Ưu tiên |
|---|---|---|
| FR-LIFE-01 | Khi đạt sĩ số tối thiểu, hệ thống báo gia sư xác nhận dạy; khi gia sư xác nhận, hệ thống báo học viên. | P1 |
| FR-LIFE-02 | Trước giờ học, hệ thống nhắc gia sư và học viên (một lần mỗi lớp). | P1 |
| FR-LIFE-03 | Lớp chưa đủ sĩ số tối thiểu tại thời điểm `CANCEL_UNDERFILLED_CLASSES_HOURS` (mặc định 4 giờ) trước giờ học bị tự hủy; học viên được hoàn học phí; nếu không còn học viên, gia sư được hoàn phí tạo lớp. | P1 |
| FR-LIFE-04 | Học viên gửi khiếu nại ngay trên màn chi tiết lớp, từ lúc buổi học bắt đầu đến 2 giờ sau khi kết thúc, kèm lý do (≤ 1000 ký tự); lớp có khiếu nại mở bị tạm giữ chi trả. Học viên theo dõi trạng thái (đang xử lý, chấp nhận, từ chối) và phản hồi của admin trên cùng màn. | P1 |
| FR-LIFE-05 | Admin xử lý khiếu nại: chấp nhận (hoàn tiền học viên) hoặc từ chối, kèm ghi chú gửi cho hai bên. Admin xem danh sách khiếu nại theo trạng thái. | P1 |
| FR-LIFE-10 | Admin ghi nhận khiếu nại thay học viên (học viên gọi hotline), kể cả sau hạn 2 giờ, miễn là học phí chưa được chi cho gia sư. | P1 |
| FR-LIFE-11 | Khi khiếu nại được mở, gia sư, học viên và admin nhận thông báo `dispute_opened`. | P1 |
| FR-LIFE-06 | Sau khi buổi học kết thúc 2 giờ và không có khiếu nại mở, hệ thống chi học phí đang giữ cho gia sư qua payOS. | P1 |
| FR-LIFE-07 | Lớp kết thúc mà không có học viên thì tự hủy và hoàn phí tạo lớp. | P1 |
| FR-LIFE-08 | Admin retry chi trả cho gia sư, retry hoàn phí tạo lớp, retry hoàn học phí khi lần trước thất bại. | P1 |
| FR-LIFE-09 | Hệ thống đồng bộ trạng thái chi trả đang xử lý với payOS. | P1 |

### 3.7 Đánh giá gia sư (REV)

| Mã | Yêu cầu | Ưu tiên |
|---|---|---|
| FR-REV-01 | Học viên đã thanh toán và tham gia buổi học được đánh giá gia sư 0–5 sao kèm nhận xét (≤ 100 từ); mỗi học viên một đánh giá cho mỗi buổi, được sửa. | P2 |
| FR-REV-02 | Điểm trung bình của gia sư được tính lại toàn bộ sau mỗi lần tạo/sửa đánh giá, làm tròn 1 chữ số thập phân. | P2 |

### 3.8 Thông báo (NOTI)

| Mã | Yêu cầu | Ưu tiên |
|---|---|---|
| FR-NOTI-01 | Hộp thư thông báo có phân trang con trỏ, lọc theo loại, nhóm theo ngày, đánh dấu đã đọc. Xóa: vuốt để xóa một thông báo, nhấn giữ hoặc nút "Chọn" để chọn nhiều rồi xóa (có "Chọn tất cả"), hoặc xóa tất cả. | P1 |
| FR-NOTI-02 | Số thông báo chưa đọc cập nhật gần thời gian thực qua WebSocket; app tự chuyển sang hỏi định kỳ khi mất kết nối. | P1 |
| FR-NOTI-03 | Push FCM trên Android/iOS; app đăng ký và hủy token thiết bị khi đăng nhập/đăng xuất. | P2 |
| FR-NOTI-04 | Các loại thông báo: đủ sĩ số tối thiểu, gia sư xác nhận dạy, sắp đến giờ học, lớp bị hủy, hoàn tiền, cập nhật chi trả, có khiếu nại mới, khiếu nại đã xử lý, lớp đang chờ có chỗ trống, học viên tự hủy, "Buổi học có diễn ra không?" (gửi học viên ngay sau giờ kết thúc, kèm lối vào khiếu nại). | P1 |

### 3.9 Vận hành (ADM)

| Mã | Yêu cầu | Ưu tiên |
|---|---|---|
| FR-ADM-01 | Admin tạo, sửa, bật/tắt địa điểm học. | P1 |
| FR-ADM-02 | Admin xác nhận webhook payOS và xem số dư tài khoản chi hộ. | P1 |
| FR-ADM-03 | Job định kỳ chỉ chạy được với `x-job-secret` hoặc token admin. | P1 |
| FR-ADM-04 | Kiểm tra sức khỏe: `/health/live`, `/health/ready` (gồm kết nối database). | P1 |
| FR-ADM-05 | Khu vực admin trong app: danh sách khiếu nại (chấp nhận/từ chối kèm ghi chú, từ chối bắt buộc có lý do) và danh sách chi trả/hoàn tiền thất bại (`GET /payments/admin/payment-issues`) để thử lại. | P1 |
| FR-ADM-06 | Production không mở Swagger/OpenAPI (`/docs`, `/redoc`, `/openapi.json`). | P1 |
| FR-BOOK-09 | Học viên tự hủy đăng ký trong màn Chi tiết lớp, trước giờ học ít nhất 12 giờ, được hoàn 100% học phí (BR-18). Gia sư nhận thông báo `booking_cancelled`. | P1 |

## 4. Quy tắc nghiệp vụ

| Mã | Quy tắc |
|---|---|
| BR-01 | Phí tạo lớp = 10% × giá buổi học, làm tròn đến đồng. |
| BR-02 | Học phí mỗi học viên = giá buổi học ÷ sĩ số tối đa, làm tròn đến đồng. Giá buổi học là tổng giá của cả lớp. |
| BR-03 | Chỉ đăng ký được lớp ở trạng thái `scheduled`, đã trả phí tạo lớp, chưa bắt đầu. Gia sư không tự đăng ký lớp của mình. Mỗi học viên chỉ có một giao dịch đang xử lý với một lớp. Nếu lúc payOS báo thanh toán thành công mà lớp đã đủ sĩ số tối đa, hệ thống tự hoàn tiền cho học viên đó (chống bán vượt chỗ). |
| BR-04 | Học viên phải có tên ngân hàng, BIN, số tài khoản và chủ tài khoản trước khi đăng ký lớp (để nhận hoàn tiền). |
| BR-05 | Gia sư phải có BIN và số tài khoản nhận tiền trước khi tạo lớp. |
| BR-06 | Gia sư chỉ xác nhận dạy khi lớp đã đạt sĩ số tối thiểu và đang `scheduled`. |
| BR-07 | Gia sư chỉ hủy được lớp `scheduled` chưa bắt đầu. |
| BR-08 | Học viên khiếu nại từ giờ bắt đầu đến 2 giờ sau giờ kết thúc buổi học. Admin ghi nhận thay được đến khi lớp được chi trả. |
| BR-09 | Chi trả cho gia sư chỉ khi lớp đã kết thúc ít nhất 2 giờ, không có khiếu nại mở. Số tiền = tổng học phí đang giữ của lớp. |
| BR-10 | Lớp chưa đủ sĩ số tối thiểu bị tự hủy khi còn `CANCEL_UNDERFILLED_CLASSES_HOURS` giờ trước giờ học. |
| BR-11 | Mỗi học viên đánh giá tối đa một lần cho mỗi buổi đã thanh toán và tham gia; 0–5 sao. |
| BR-12 | Tiền tệ duy nhất là VND; mọi số tiền lưu dạng số nguyên đồng. |
| BR-13 | **Ưu tiên chỗ cuối:** hệ thống không giữ chỗ khi bấm đăng ký. Chỗ thuộc về thanh toán được server xác nhận trước (webhook payOS hoặc tra cứu trạng thái); các xác nhận của cùng một lớp được xử lý tuần tự bằng khóa dòng. Thanh toán đến sau khi lớp đã đủ được hoàn tiền đầy đủ tự động (`refund_kind = class_full`). |
| BR-14 | Một giao dịch chỉ được ghi nhận một lần dù payOS gửi webhook lặp hoặc app tra cứu cùng lúc; giao dịch đã thất bại không chuyển thành thành công. |
| BR-16 | Khiếu nại hợp lệ chỉ hoàn tiền cho booking bị khiếu nại; học phí đang giữ của các học viên khác vẫn được chi cho gia sư khi hết khiếu nại mở. Khiếu nại bị từ chối: booking trở lại `held`, chi trả bình thường. Lớp chỉ bị `withheld` khi không còn khoản nào để chi. |
| BR-17 | Mỗi booking chỉ được khiếu nại một lần: khiếu nại đang mở hoặc đã xử lý (kể cả bị từ chối) thì không mở lại được (409). Lý do ban đầu của học viên được giữ nguyên; ghi chú của admin lưu riêng. |
| BR-18 | Học viên tự hủy được khi booking `confirmed`, đã thanh toán, học phí đang giữ, không có khiếu nại, lớp `scheduled` và còn ít nhất 12 giờ trước giờ học. Hoàn 100% học phí qua payOS; sau mốc 12 giờ chỉ hỗ trợ qua hotline. |
| BR-19 | Không xóa được tài khoản khi: học viên còn booking chờ thanh toán, học phí đang giữ/tranh chấp hoặc khiếu nại mở; gia sư còn lớp `scheduled` hoặc lớp đã hoàn thành có học viên đang chờ chi trả (pending/processing/on_hold/failed). Admin không tự xóa trong app. |
| BR-20 | Mỗi lệnh chi qua payOS (chi trả gia sư, hoàn học phí, hoàn phí tạo lớp) có mã tham chiếu xác định theo đối tượng và số lần payOS đã từ chối rõ ràng. Lệnh bị lỗi mạng/không rõ kết quả hoặc request bị rollback thì lần sau gửi lại đúng mã đó, nên payOS không chuyển tiền hai lần. Job xử lý và commit từng lớp. |
| BR-21 | Số điện thoại (nếu người dùng đã nhập) chỉ hiện cho người cùng buổi học: học viên đã thanh toán thấy số gia sư, gia sư thấy số học viên của lớp mình; từ khi đăng ký đến 2 giờ sau giờ kết thúc. Tìm kiếm người dùng chỉ theo tên, không hiện tài khoản đã xóa và admin. |
| BR-15 | Chỗ trống được giải phóng khi một booking đã thanh toán được hoàn tiền trước giờ học mà lớp vẫn `scheduled`; khi đó hệ thống báo danh sách chờ theo thứ tự đăng ký chờ. Học viên tự hủy (BR-18) cũng giải phóng chỗ theo quy tắc này. |

## 5. Yêu cầu phi chức năng

| Mã | Nhóm | Yêu cầu |
|---|---|---|
| NFR-PERF-01 | Hiệu năng | API đọc thông thường trả trong ≤ 500 ms ở p95 khi tải bình thường (máy đã khởi động). Khởi động nguội Cloud Run có thể thêm 5–10 giây khi `min-instances=0`. |
| NFR-CAP-01 | Tải | Cấu hình hiện tại phục vụ vài trăm người dùng đồng thời; lộ trình nâng cấp ở `scaling-roadmap.md`. Luôn giữ `max-instances × (DB_POOL_SIZE + DB_MAX_OVERFLOW) < max_connections`. |
| NFR-AVL-01 | Sẵn sàng | Mục tiêu 99,5%/tháng. Health check `/health/ready`. |
| NFR-SEC-01 | Bảo mật | Mật khẩu băm bcrypt; JWT HS256 trong header `x-auth-token`; secret nằm ở Secret Manager, không nằm trong mã nguồn. |
| NFR-SEC-02 | Bảo mật | Ở production, khởi động bị từ chối nếu dùng secret mặc định, chế độ thanh toán giả lập hoặc CORS mở (`STRICT_STARTUP_VALIDATION`). |
| NFR-SEC-03 | Bảo mật | Webhook payOS được kiểm tra chữ ký; job định kỳ yêu cầu `x-job-secret`. |
| NFR-SEC-04 | Bảo mật | Người dùng chỉ xem giao dịch, booking, tổng quan thanh toán của chính mình (trừ admin). |
| NFR-PRIV-01 | Riêng tư | Số tài khoản ngân hàng chỉ hiển thị cho chính chủ và admin. Tuân thủ Nghị định 13/2023/NĐ-CP về bảo vệ dữ liệu cá nhân. |
| NFR-ACC-01 | Khả năng tiếp cận | Đạt WCAG 2.2 mức AA: tương phản chữ ≥ 4,5:1, viền ô nhập và icon ≥ 3:1 (kiểm tra tự động bằng `scripts/check_contrast.py` trong CI); vùng bấm ≥ 24×24; nút chỉ có icon có nhãn; không truyền thông tin chỉ bằng màu; chữ phóng to theo cài đặt hệ thống. |
| NFR-UX-01 | Giao diện | Theo chế độ sáng/tối của hệ thống, cho phép chọn thủ công và lưu lại. Hỗ trợ tiếng Việt và tiếng Anh. Thiết kế theo [`ui-design.md`](ui-design.md). |
| NFR-REL-01 | Tin cậy | Giao dịch tiền idempotent theo mã giao dịch; lỗi payOS không làm mất trạng thái, có retry. |
| NFR-MAINT-01 | Bảo trì | CI chạy test tích hợp backend, `dart analyze`, test Flutter, kiểm tra tương phản trên mọi push. |
| NFR-PORT-01 | Đa nền tảng | Một mã nguồn Flutter cho Android, iOS, web, Windows. |

## 6. Giao diện ngoài

| Hệ thống | Mục đích | Giao thức |
|---|---|---|
| payOS | Tạo link thanh toán, webhook kết quả, chi hộ, xác minh tài khoản nhận | HTTPS REST, chữ ký HMAC |
| Firebase Cloud Messaging | Push notification | HTTPS (Admin SDK) |
| Google Identity | Đăng nhập Google (ID token) | OAuth 2.0 / OpenID Connect |
| Google Cloud Storage | Lưu ảnh và tài liệu | HTTPS |
| Cloud Scheduler | Gọi job định kỳ | HTTPS POST + `x-job-secret` |

## 7. Truy vết

Ma trận yêu cầu ↔ tính năng ↔ ca kiểm thử nằm trong [`test-plan.md`](test-plan.md#5-ma-trận-truy-vết).
