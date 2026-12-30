"""Quy tac hoc vien tu huy dang ky (FR-BOOK-09, BR-18) va trang thai dang ky cua hoc vien."""
from datetime import datetime, timedelta, timezone
from typing import Optional

from sqlalchemy.orm import Session

from models.booking import Booking
from models.class_ import Class
from pydantic_schemas.class_response import StudentClassBookingStatusResponse
from runtime_checks import cancel_underfilled_classes_hours

# Hoc vien tu huy trong app truoc gio hoc it nhat 12 gio thi duoc hoan 100%.
SELF_CANCEL_NOTICE = timedelta(hours=12)
SELF_CANCEL_REASON = "Học viên tự hủy đăng ký"

# Thoi gian toi thieu de hoc vien kip dang ky truoc moc tu huy lop thieu hoc vien.
MIN_REGISTRATION_WINDOW = timedelta(hours=1)
# Hoc vien/gia su thay SĐT cua nhau tu khi dang ky den 2 gio sau gio ket thuc.
CONTACT_WINDOW_AFTER_END = timedelta(hours=2)


def underfilled_cancel_at(cls) -> datetime:
    """Moc he thong tu huy lop neu chua du hoc vien toi thieu (FR-LIFE-03)."""
    return cls.start_time - timedelta(hours=cancel_underfilled_classes_hours())


def minimum_class_lead() -> timedelta:
    return timedelta(hours=cancel_underfilled_classes_hours()) + MIN_REGISTRATION_WINDOW


def class_start_lead_block_reason(start_time: datetime, now: datetime) -> Optional[str]:
    """Lop bat dau qua som se bi tu huy ngay vi chua kip co hoc vien."""
    normalized = start_time if start_time.tzinfo else start_time.replace(tzinfo=timezone.utc)
    lead = minimum_class_lead()
    if normalized - now < lead:
        hours = cancel_underfilled_classes_hours()
        lead_hours = lead.total_seconds() / 3600
        return (
            f"Giờ bắt đầu phải cách hiện tại ít nhất {lead_hours:g} giờ: lớp chưa đủ học viên "
            f"tối thiểu sẽ tự hủy trước giờ học {hours:g} giờ, cần thời gian để học viên đăng ký."
        )
    return None


def contact_window_open(cls, now: Optional[datetime] = None) -> bool:
    now = now or datetime.now(timezone.utc)
    if cls.status not in {"scheduled", "completed"}:
        return False
    return now <= cls.end_time + CONTACT_WINDOW_AFTER_END


def self_cancel_deadline(cls) -> datetime:
    return cls.start_time - SELF_CANCEL_NOTICE


def self_cancel_block_reason(cls, booking, now: datetime) -> Optional[str]:
    """Ly do khong tu huy duoc (None = huy duoc). Dung chung cho kiem tra va hien thi."""
    if booking is None or booking.status not in {"confirmed"} or booking.payment_status != "paid":
        return "Bạn chưa có đăng ký đã thanh toán cho buổi học này."
    if booking.escrow_status != "held" or (booking.complaint_status or "none") != "none":
        return "Đăng ký này đang được xử lý, vui lòng gọi hotline."
    if cls.status != "scheduled":
        return "Buổi học không còn ở trạng thái mở."
    if now >= self_cancel_deadline(cls):
        return "Đã quá hạn tự hủy (12 giờ trước giờ học). Vui lòng gọi hotline nếu cần hỗ trợ."
    return None


def build_student_booking_status(
    db: Session,
    *,
    cls: Class,
    student_id: str,
) -> StudentClassBookingStatusResponse:
    booking = (
        db.query(Booking)
        .filter(Booking.class_id == cls.id, Booking.student_id == student_id)
        .first()
    )
    is_registered = bool(
        booking
        and booking.status in {"confirmed", "completed"}
        and booking.payment_status == "paid"
    )
    cancel_block = (
        self_cancel_block_reason(cls, booking, datetime.now(timezone.utc))
        if is_registered
        else None
    )
    return StudentClassBookingStatusResponse(
        class_id=cls.id,
        has_booking=booking is not None,
        is_registered=is_registered,
        booking_id=booking.id if booking else None,
        booking_status=booking.status if booking else None,
        payment_status=booking.payment_status if booking else None,
        escrow_status=booking.escrow_status if booking else None,
        payment_reference=booking.payment_reference if booking else None,
        tuition_amount=booking.tuition_amount if booking else None,
        booked_at=booking.booked_at if booking else None,
        can_self_cancel=is_registered and cancel_block is None,
        self_cancel_deadline=self_cancel_deadline(cls) if is_registered else None,
        self_cancel_unavailable_reason=cancel_block,
    )
