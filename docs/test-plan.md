# Kế hoạch kiểm thử EConnect

Phiên bản 1.0 · 30/12/2026 · Kiểm chứng các yêu cầu trong [`srs.md`](srs.md) và tiêu chí nghiệm thu trong [`features/`](features/README.md).

## 1. Phạm vi và chiến lược

| Mức | Công cụ | Phạm vi | Chạy khi |
|---|---|---|---|
| Unit / widget (app) | `flutter test` | Viewmodel, mapper, màn hình (router giả, repository giả) | Mọi push (CI) |
| Phân tích tĩnh (app) | `dart analyze` (flutter_lints) | Toàn bộ `client/lib` | Mọi push (CI) |
| Tích hợp (server) | `pytest server/tests` trên PostgreSQL thật, thanh toán giả lập | API, quy tắc nghiệp vụ, job, thông báo | Mọi push (CI) |
| Kiểm tra cấu trúc | `compileall`, `scripts/check_backend_imports.py` | Server import được | Mọi push (CI) |
| Tương phản màu | `scripts/check_contrast.py` | 30 cặp màu WCAG AA | Mọi push (CI) |
| Kiểm thử hệ thống thủ công | Bản build Windows/APK + server production + dữ liệu demo | Luồng đầu-cuối, giao diện sáng/tối | Trước mỗi lần phát hành |
| Nghiệm thu (UAT) | Người dùng thật trên điện thoại | Tiêu chí AC trong `features/` | Trước khi lên store |

Không kiểm thử tự động với payOS thật (tiền thật); các luồng tiền thật được thử thủ công với số tiền nhỏ.

## 2. Môi trường

| Môi trường | Dữ liệu | Thanh toán |
|---|---|---|
| CI | Tạo mới mỗi test (drop/create toàn bộ bảng) | Giả lập |
| Local | `seed.py` (chỉ dùng local, có số tài khoản giả) | Giả lập hoặc payOS sandbox qua ngrok |
| Production | `seed_demo.py` (gia sư không có tài khoản ngân hàng) + tài khoản QA | payOS thật |

Tài khoản QA production: học viên `qa.test.*@example.com`, gia sư `qa.tutor.*@example.com`, gia sư demo `*.demo@example.com` (mật khẩu ở chủ dự án, không ghi vào tài liệu).

## 3. Tiêu chí vào/ra
- **Vào kiểm thử hệ thống:** CI xanh; bản build từ đúng commit; server production `/health/ready` = 200.
- **Ra (phát hành):** 100% ca P1 đạt; không còn lỗi mức Nghiêm trọng/Cao; mọi lỗi Trung bình có quyết định chấp nhận; [`production-checklist.md`](production-checklist.md) hoàn tất.

Mức lỗi: **Nghiêm trọng** (mất tiền, mất dữ liệu, lộ dữ liệu, crash luồng chính), **Cao** (không dùng được tính năng P1), **Trung bình** (sai lệch có cách khác), **Thấp** (giao diện, chữ).

## 4. Ca kiểm thử thủ công

| Mã | Tính năng | Bước | Kết quả mong đợi | Ưu tiên |
|---|---|---|---|---|
| TC-01 | F01 | Đăng ký học viên mới, đăng nhập | Vào trang chủ học viên | P1 |
| TC-02 | F01 | Tắt app, mở lại | Vào thẳng trang chủ | P1 |
| TC-03 | F01 | Đăng nhập Google trên Android | Vào trang chủ; tài khoản tạo nếu ở màn đăng ký | P2 |
| TC-04 | F01 | Mở bản Windows | Không có nút Google | P2 |
| TC-05 | F02 | Gia sư nhập tài khoản ngân hàng, payOS xác minh | Lưu được; sai tên chủ tài khoản thì không lưu | P1 |
| TC-06 | F02 | Vào màn thiết lập ngân hàng rồi bấm quay lại khi chưa nhập | Thoát được | P1 |
| TC-07 | F03 | Trang chủ học viên, chọn chip IELTS | Chỉ còn lớp IELTS | P1 |
| TC-08 | F03 | Tìm theo mã lớp | Mở đúng lớp | P1 |
| TC-09 | F04 | Học viên chưa có ngân hàng bấm đăng ký | Thẻ yêu cầu ngân hàng; không tạo giao dịch | P1 |
| TC-10 | F04 | Học viên đủ điều kiện thanh toán payOS (số tiền nhỏ) | Quay lại app thấy "Đăng ký thành công", lớp ở Lịch học | P1 |
| TC-11 | F05 | Gia sư chưa có ngân hàng bấm Tạo lớp | Màn "Cần tài khoản ngân hàng", quay lại được | P1 |
| TC-12 | F05 | Gia sư có ngân hàng tạo lớp, trả phí | Lớp hiện ở trang chủ học viên | P1 |
| TC-13 | F05 | Gia sư hủy lớp có học viên đã trả tiền | Học viên nhận thông báo hủy và hoàn tiền | P1 |
| TC-14 | F06 | Lớp chưa đủ tối thiểu, chờ đến còn 4 giờ | Lớp tự hủy | P1 |
| TC-15 | F06 | Lớp kết thúc + 2 giờ, không khiếu nại | Gia sư nhận payout | P1 |
| TC-16 | F06 | Học viên khiếu nại trong 2 giờ; admin xử lý | Chi trả tạm giữ đến khi xử lý | P1 |
| TC-29 | F06 | Học viên mở chi tiết lớp vừa học, bấm Gửi khiếu nại, nhập lý do | Thẻ chuyển "Đang xử lý"; gia sư nhận thông báo "Lớp có khiếu nại mới"; không gửi lại được | P1 |
| TC-30 | F06 | Admin ghi nhận khiếu nại qua hotline sau hạn 2 giờ, trước khi chi trả | Job không chi trả; học viên thấy "ghi nhận qua hotline" | P1 |
| TC-17 | F07 | Tạo sự kiện thông báo khi app mở | Số chưa đọc tăng ≤ 10 giây | P1 |
| TC-18 | F07 | Android nhận push khi app tắt | Có push | P2 |
| TC-19 | F08 | Học viên đã học đánh giá 4 sao | Điểm gia sư cập nhật | P2 |
| TC-20 | UI | Đổi Windows/Android sang chế độ tối, mở app | App theo hệ thống; chuyển thủ công được và giữ sau khi mở lại | P1 |
| TC-21 | UI | Bật TalkBack/VoiceOver ở trang chủ | Chuông, nút đổi giao diện, bộ lọc đọc được nhãn | P2 |
| TC-22 | UI | Phóng chữ hệ thống 150% | Không vỡ bố cục màn chính | P2 |
| TC-23 | F09 | Gọi job không có `x-job-secret` | Bị từ chối | P1 |
| TC-24 | F03 | Trang chủ: bấm chủ đề trong "Theo chủ đề" | Sang tab Buổi học, chip chủ đề đang bật | P1 |
| TC-25 | F03 | Tab Buổi học: Cuối tuần + bộ lọc Tối + Ẩn lớp đã đủ, cuộn tới cuối | Đúng điều kiện, nhóm theo ngày, tải thêm không lặp | P1 |
| TC-26 | F04 | Mở lớp đã đủ (chưa đăng ký) | "Lớp đã đủ x/x", nút Báo tôi khi có chỗ bật/tắt được | P1 |
| TC-27 | F04 | Hai máy cùng thanh toán chỗ cuối (sandbox/số tiền nhỏ) | Một người có chỗ; người kia thấy "Lớp vừa đủ học viên", nhận thông báo hoàn tiền | P1 |
| TC-28 | F04 | Bấm "Đăng ký và thanh toán" hai lần thật nhanh | Chỉ một giao dịch; không lỗi 500 | P1 |

## 5. Ma trận truy vết

| Yêu cầu | Tính năng | Test tự động (tiêu biểu) | Ca thủ công |
|---|---|---|---|
| FR-AUTH-01..02, 04 | F01 | `test_auth_integration.py`, `login_screen_test`, `signup_screen_test`, `app_router_test` | TC-01, TC-02 |
| FR-AUTH-03 | F01 | — | TC-03, TC-04 |
| FR-AUTH-07, FR-PROF-04 | F01, F02 | `app_router_test`, `login_screen_test` | TC-06 |
| FR-PROF-01..03, 05 | F02 | `test_profile_integration.py`, `edit_my_profile_screen_test`, `payout_bank_*_test` | TC-05 |
| FR-DISC-01..04 | F03 | `test_classes_integration.py`, `student_home_screen_test`, `class_search_screen_test`, `user_search_screen_test` | TC-07, TC-08 |
| FR-BOOK-01..05, BR-02..04 | F04 | `test_payment_integration.py`, `payment_flow_test`, `student_schedule_screen_test` | TC-09, TC-10 |
| FR-BOOK-06..08, BR-13..15 | F04 | `test_payment_race_integration.py` (2 luồng tranh chỗ cuối, phiên đọc dữ liệu cũ, xác nhận trùng, lớp đầy khi đăng ký, payout đúng số tiền), `test_class_discovery_integration.py::test_waitlist_*` | TC-26..28 |
| FR-DISC-05..08 | F03 | `test_class_discovery_integration.py`, `class_discovery_test.dart`, `class_search_screen_test`, `student_home_screen_test` | TC-24, TC-25 |
| FR-CLS-01..06, BR-01, 05..07 | F05 | `test_payment_integration.py::test_class_creation_requires_tutor_bank_account`, `create_class_*_test`, `teacher_bank_account_gate_test`, `tutor_*_test` | TC-11..13 |
| FR-LIFE-01..09, BR-08..10, BR-16 | F06 | `test_notification_integration.py`, `test_payout_integration.py`, `test_job_runner.py`, `test_complaint_payout_integration.py` (hợp lệ/bị từ chối/học viên duy nhất, số tiền chi và hoàn, chạy lại job không chi trùng, hạn 2 giờ, quyền), `test_complaint_flow_integration.py` (khung giờ, một lần, thông báo, admin mở thay, danh sách); app: `class_complaint_card_test.dart`, `payment_flow_test.dart` | TC-14..16, TC-29..30 |
| FR-NOTI-01..04 | F07 | `test_notification_integration.py`, `notifications/*_test` | TC-17, TC-18 |
| FR-REV-01..02 | F08 | `test_classes_integration.py` (review) | TC-19 |
| FR-ADM-01..04 | F09 | `test_learning_locations_integration.py`, `test_health_integration.py`, `test_runtime_checks.py` | TC-23 |
| NFR-ACC-01, NFR-UX-01 | UI | `scripts/check_contrast.py` | TC-20..22 |
| NFR-SEC-02 | — | `test_runtime_checks.py` | — |

## 6. Hiện trạng tự động hóa (30/12/2026)
- Server: 112 test tích hợp trong 21 file (cập nhật 01/01/2027; `test_payment_e2e_flows.py` đi hết vòng đời tiền của lớp qua API và đối soát tiền học viên trả = tiền chi gia sư + tiền hoàn + tiền đang giữ: chi trả bỏ học viên đã hủy, job chạy lặp/song song không chi hai lần, hoàn tiền lần 2 sau khi đăng ký lại, job đồng bộ khi payOS lỗi, hoàn phí tạo lớp lỗi hiện cho admin, link thanh toán bỏ dở, thanh toán xong sau khi lớp bị hủy, khiếu nại, làm tròn học phí, tự hủy và gia sư hủy cùng lúc; ngoài ra các test về tranh chấp chỗ cuối, xác nhận thanh toán trùng, khiếu nại, chi trả, chống chi trả trùng, đồng bộ thông tin lớp, tự hủy, xóa tài khoản, khóa token tài khoản đã xóa, sĩ số tối thiểu, số điện thoại, xác minh email, quên mật khẩu, trang pháp lý và khu vực admin). App: 108 test widget/unit trong 33 file (gồm kiểm tra màu chế độ tối, chọn nhiều/vuốt để xóa thông báo, và `accessibility_standards_test.dart` chạy bộ guideline của Flutter: vùng bấm Android 48 / iOS 44, nhãn nút, tương phản chữ, phóng chữ 200%).
- Chưa có: kiểm thử đầu-cuối tự động trên thiết bị (đề xuất `integration_test` + Firebase Test Lab), kiểm thử tải (k6/Locust, xem `scaling-roadmap.md`), kiểm thử với payOS sandbox trong CI.
