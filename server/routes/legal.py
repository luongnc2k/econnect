"""Trang phap ly cong khai: dieu khoan, chinh sach bao mat, huong dan xoa tai khoan.

App va Google Play tro toi cac URL nay. Thong tin don vi van hanh ben duoi
hien cong khai tren ca 3 trang.
"""
from html import escape

from fastapi import APIRouter
from fastapi.responses import HTMLResponse

router = APIRouter()

OPERATOR_NAME = "Nguyễn Cao Lương"
OPERATOR_ADDRESS = "132 Nghi Tân, Đông Mai, Quảng Yên, Quảng Ninh"
OPERATOR_EMAIL = "econnectedu2k@gmail.com"
HOTLINE = "0335837165"
EFFECTIVE_DATE = "30/12/2026"

_STYLE = """
:root { color-scheme: light dark; --fg:#13233A; --muted:#4A5A70; --bg:#FFFFFF; --line:#D9E1EC; --accent:#1E5EDB; }
@media (prefers-color-scheme: dark) { :root { --fg:#E8EEF7; --muted:#A9B6C8; --bg:#0F1A2B; --line:#26354D; --accent:#7AA7FF; } }
* { box-sizing: border-box; }
body { margin:0; background:var(--bg); color:var(--fg); font:16px/1.65 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; }
main { max-width: 760px; margin: 0 auto; padding: 32px 16px 64px; }
h1 { font-size: 1.6rem; margin: 0 0 4px; }
h2 { font-size: 1.15rem; margin: 28px 0 8px; }
p, li { color: var(--fg); }
.meta { color: var(--muted); font-size: .9rem; margin-bottom: 24px; }
a { color: var(--accent); }
nav { display:flex; gap:16px; flex-wrap:wrap; padding-bottom:16px; border-bottom:1px solid var(--line); margin-bottom:24px; font-size:.95rem; }
"""


def _page(title: str, body: str) -> HTMLResponse:
    html = f"""<!doctype html>
<html lang="vi"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{escape(title)} · EConnect</title><style>{_STYLE}</style></head>
<body><main>
<nav><a href="terms">Điều khoản sử dụng</a><a href="privacy">Chính sách bảo mật</a><a href="account-deletion">Xóa tài khoản</a></nav>
<h1>{escape(title)}</h1>
<div class="meta">EConnect · Hiệu lực từ {EFFECTIVE_DATE}</div>
{body}
<h2>Liên hệ</h2>
<p>{OPERATOR_NAME}, {OPERATOR_ADDRESS}. Email: {OPERATOR_EMAIL}. Hotline: {HOTLINE}.</p>
</main></body></html>"""
    return HTMLResponse(html)


@router.get("/terms", response_class=HTMLResponse)
def terms_of_use():
    return _page(
        "Điều khoản sử dụng",
        f"""
<p>EConnect là nền tảng kết nối gia sư và học viên cho các buổi học tiếng Anh trực tiếp, do {OPERATOR_NAME} vận hành.
Khi tạo tài khoản hoặc sử dụng ứng dụng, bạn đồng ý với các điều khoản dưới đây.</p>

<h2>1. Tài khoản</h2>
<ul>
<li>Bạn cung cấp thông tin chính xác và tự bảo mật mật khẩu. Mỗi người chỉ dùng một tài khoản.</li>
<li>Gia sư chịu trách nhiệm về nội dung lớp học, bằng cấp và thông tin tự giới thiệu.</li>
<li>EConnect có thể khóa tài khoản vi phạm điều khoản, gian lận thanh toán hoặc gây hại cho người dùng khác.</li>
</ul>

<h2>2. Lớp học và thanh toán</h2>
<ul>
<li>Gia sư trả phí tạo lớp bằng 10% giá buổi học. Phí tạo lớp không hoàn lại khi gia sư tự hủy lớp.</li>
<li>Học phí mỗi học viên bằng giá buổi học chia cho sĩ số tối đa, tối thiểu 10.000đ. Thanh toán qua payOS.</li>
<li>Mỗi lớp có sĩ số tối thiểu do gia sư đặt. Lớp chưa đủ sĩ số tối thiểu khi còn 4 giờ trước giờ học sẽ tự hủy; học viên được hoàn 100% học phí, gia sư được hoàn phí tạo lớp nếu không còn học viên nào.</li>
<li>EConnect giữ học phí đến khi buổi học kết thúc ít nhất 2 giờ và không có khiếu nại đang mở, sau đó chuyển cho gia sư.</li>
<li>Chỗ trong lớp thuộc về thanh toán được xác nhận trước. Nếu lớp đã đủ khi thanh toán của bạn được xác nhận, học phí được hoàn đầy đủ.</li>
</ul>

<h2>3. Hủy lớp và hoàn tiền</h2>
<ul>
<li>Học viên tự hủy đăng ký trong ứng dụng trước giờ học ít nhất 12 giờ thì được hoàn 100% học phí. Sau mốc này, vui lòng gọi hotline.</li>
<li>Gia sư hủy lớp, hoặc lớp bị hệ thống hủy do không đủ sĩ số tối thiểu: học viên được hoàn 100% học phí và nhận thông báo. Gia sư tự hủy lớp thì không được hoàn phí tạo lớp.</li>
<li>Tiền hoàn được chuyển về tài khoản ngân hàng học viên đã khai báo. Thời gian nhận tiền phụ thuộc ngân hàng.</li>
</ul>

<h2>4. Khiếu nại</h2>
<ul>
<li>Học viên gửi khiếu nại trong ứng dụng từ lúc buổi học bắt đầu đến 2 giờ sau khi kết thúc, hoặc gọi hotline trước khi lớp được chi trả.</li>
<li>Mỗi buổi học chỉ khiếu nại một lần. Khiếu nại được chấp nhận thì học viên đó được hoàn học phí.</li>
</ul>

<h2>5. Hành vi không được phép</h2>
<ul>
<li>Thỏa thuận thanh toán ngoài ứng dụng cho lớp tạo trên EConnect, đăng nội dung sai sự thật, quấy rối người dùng khác.</li>
</ul>

<h2>6. Giới hạn trách nhiệm</h2>
<p>EConnect là bên trung gian kết nối và giữ thanh toán. Gia sư chịu trách nhiệm về chất lượng buổi học; địa điểm học do hai bên lựa chọn từ danh sách trong ứng dụng.</p>

<h2>7. Thay đổi điều khoản</h2>
<p>Khi điều khoản thay đổi, EConnect thông báo trong ứng dụng. Tiếp tục sử dụng nghĩa là bạn đồng ý với điều khoản mới.</p>
""",
    )


@router.get("/privacy", response_class=HTMLResponse)
def privacy_policy():
    return _page(
        "Chính sách bảo mật",
        f"""
<p>Chính sách này mô tả dữ liệu EConnect thu thập, cách sử dụng và quyền của bạn.</p>

<h2>1. Dữ liệu chúng tôi thu thập</h2>
<ul>
<li><b>Tài khoản:</b> họ tên, email, số điện thoại, ảnh đại diện, mật khẩu (lưu dạng mã hóa một chiều) hoặc định danh Google khi đăng nhập bằng Google.</li>
<li><b>Hồ sơ gia sư:</b> giới thiệu, kinh nghiệm, chứng chỉ và tài liệu xác minh bạn tải lên.</li>
<li><b>Ngân hàng:</b> tên ngân hàng, số tài khoản, tên chủ tài khoản, dùng để chuyển học phí cho gia sư và hoàn tiền cho học viên.</li>
<li><b>Giao dịch:</b> lớp đã tạo, lớp đã đăng ký, số tiền, trạng thái thanh toán, khiếu nại và đánh giá.</li>
<li><b>Thiết bị:</b> mã thông báo đẩy (push token) để gửi thông báo.</li>
</ul>

<h2>2. Mục đích sử dụng</h2>
<ul>
<li>Vận hành tài khoản, hiển thị lớp học, xử lý thanh toán, chi trả, hoàn tiền và khiếu nại.</li>
<li>Gửi thông báo về lớp học và giao dịch; gửi mã xác minh email và mã đặt lại mật khẩu qua email.</li>
<li>Phòng chống gian lận và đáp ứng nghĩa vụ kế toán, pháp luật.</li>
</ul>

<h2>3. Chia sẻ dữ liệu</h2>
<ul>
<li><b>payOS</b> (cổng thanh toán): thông tin giao dịch và tài khoản ngân hàng nhận tiền.</li>
<li><b>Google Cloud</b>: lưu trữ dữ liệu và tệp; <b>Firebase Cloud Messaging</b>: gửi thông báo đẩy; <b>Google Sign-In</b> khi bạn chọn đăng nhập bằng Google.</li>
<li>Người dùng khác chỉ thấy tên, ảnh đại diện và hồ sơ công khai; không thấy email hay thông tin ngân hàng của bạn.</li>
<li><b>Số điện thoại</b> (nếu bạn đã nhập) chỉ hiện cho người cùng buổi học để liên lạc khi cần: học viên đã thanh toán thấy số của gia sư, gia sư thấy số của học viên trong lớp. Số chỉ hiện từ khi đăng ký đến 2 giờ sau giờ kết thúc buổi học. Muốn ẩn, hãy xóa số điện thoại trong Hồ sơ.</li>
<li>EConnect không bán dữ liệu cá nhân.</li>
</ul>

<h2>4. Lưu trữ và bảo mật</h2>
<p>Dữ liệu được lưu trên Google Cloud tại khu vực châu Á - Thái Bình Dương, truyền qua HTTPS. Chỉ người vận hành được cấp quyền mới truy cập dữ liệu thanh toán.</p>

<h2>5. Thời gian lưu</h2>
<p>Dữ liệu tài khoản được lưu đến khi bạn xóa tài khoản. Lịch sử giao dịch được giữ theo thời hạn pháp luật về kế toán, ở dạng không còn gắn với họ tên, email, số điện thoại của bạn.</p>

<h2>6. Quyền của bạn</h2>
<ul>
<li>Xem và sửa thông tin trong mục Hồ sơ của ứng dụng.</li>
<li>Xóa tài khoản trong ứng dụng hoặc theo hướng dẫn tại trang <a href="account-deletion">Xóa tài khoản</a>.</li>
<li>Liên hệ {OPERATOR_EMAIL} để yêu cầu bản sao dữ liệu hoặc khiếu nại về dữ liệu cá nhân.</li>
</ul>
""",
    )


@router.get("/account-deletion", response_class=HTMLResponse)
def account_deletion():
    return _page(
        "Xóa tài khoản EConnect",
        f"""
<h2>Cách xóa trong ứng dụng</h2>
<ol>
<li>Mở EConnect và đăng nhập.</li>
<li>Vào <b>Hồ sơ</b>, kéo xuống cuối và chọn <b>Xóa tài khoản</b>.</li>
<li>Đọc lưu ý và xác nhận.</li>
</ol>

<h2>Không mở được ứng dụng?</h2>
<p>Gửi email tới {OPERATOR_EMAIL} từ địa chỉ email đã đăng ký, tiêu đề "Xóa tài khoản EConnect". Chúng tôi xử lý trong vòng 7 ngày làm việc.</p>

<h2>Điều kiện</h2>
<ul>
<li>Học viên: không còn lớp đã đăng ký chưa diễn ra, khoản học phí đang giữ hoặc khiếu nại đang mở.</li>
<li>Gia sư: không còn lớp sắp dạy, lớp đang chờ chi trả hoặc khiếu nại đang mở.</li>
</ul>

<h2>Dữ liệu bị xóa và được giữ lại</h2>
<ul>
<li><b>Xóa ngay:</b> họ tên, email, số điện thoại, ảnh đại diện, mật khẩu, liên kết Google, hồ sơ, thông tin ngân hàng, tài liệu xác minh, mã thông báo đẩy.</li>
<li><b>Giữ lại ở dạng ẩn danh:</b> lịch sử giao dịch và lớp học, theo nghĩa vụ kế toán; không còn gắn với thông tin nhận dạng của bạn.</li>
</ul>
""",
    )
