from datetime import datetime, timedelta, timezone
import hashlib
from decimal import Decimal
from html import escape
import logging
import os
import uuid
from typing import Optional
from urllib.parse import urlencode

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request
from fastapi.responses import HTMLResponse
from sqlalchemy import and_, func
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from database import get_db
from learning_location_service import get_active_learning_location_or_400
from middleware.auth_middleware import auth_middleware, optional_auth_middleware
from models.booking import Booking
from models.class_ import Class
from models.payment import Payment
from models.student_profile import StudentProfile
from models.teacher_profile import TeacherProfile
from models.user import User
from notification_service import (
    dispatch_class_ended_check_notifications,
    dispatch_due_class_starting_soon_notifications,
    notify_booking_cancelled_by_student,
    notify_class_cancelled,
    notify_dispute_opened,
    notify_dispute_resolved,
    notify_refund_issued,
    notify_student_tutor_already_confirmed,
    notify_students_tutor_confirmed,
    notify_tutor_creation_fee_refund_updated,
    notify_tutor_payout_updated,
    notify_tutor_minimum_reached,
    notify_waitlist_seat_available,
)
from payment_gateways import (
    PAYOS_PROVIDER,
    PaymentGatewayError,
    ProviderPayoutResult,
    confirm_provider_webhook,
    create_provider_payment_url,
    create_provider_payout,
    default_provider_webhook_url,
    fetch_provider_payout_balance,
    fetch_provider_payout_status,
    fetch_provider_payment_status,
    is_payment_mock_mode_enabled,
    verify_provider_callback,
)
from pydantic_schemas.notification import TutorTeachingConfirmationResponse
from pydantic_schemas.payment import (
    AdminComplaintItem,
    AdminPaymentIssueItem,
    CancelClassRequest,
    ComplaintRequest,
    ConfirmPayOSWebhookRequest,
    ConfirmPayOSWebhookResponse,
    CreateClassPaymentRequest,
    JoinClassPaymentRequest,
    PayOSPayoutBalanceResponse,
    PaymentCallbackRequest,
    PaymentResponse,
    PaymentSummaryResponse,
    PaymentTransactionStatusResponse,
    ResolveComplaintRequest,
    StudentComplaintStatusResponse,
    calculate_creation_fee,
    calculate_student_tuition,
)
from runtime_checks import cancel_underfilled_classes_hours
from topic_service import ensure_topic_record
from booking_policy import (
    SELF_CANCEL_REASON,
    build_student_booking_status,
    class_start_lead_block_reason,
    self_cancel_block_reason,
)
from class_code import build_class_code
from pydantic_schemas.class_response import StudentClassBookingStatusResponse

router = APIRouter()
logger = logging.getLogger(__name__)
JOB_SECRET = (os.getenv("JOB_SECRET", "") or "").strip()
CLASS_FULL_REFUND_REASON = "Lớp đã đủ học viên trước khi thanh toán của bạn được xác nhận"
LEGACY_CLASS_FULL_REFUND_REASON = "Lop da het cho, tu dong hoan tien oversell"
CLASS_FULL_DETAIL = "Lớp đã đủ học viên. Bạn có thể bật Báo tôi khi có chỗ."
CREATION_FEE_REFUND_PAYOUT_PAYMENT_TYPE = "creation_fee_refund_payout"
STUDENT_REFUND_PAYOUT_PAYMENT_TYPE = "refund_payout"
_PAYOUT_REFERENCE_PREFIX = {
    "payout": "OUT",
    STUDENT_REFUND_PAYOUT_PAYMENT_TYPE: "SRF",
    CREATION_FEE_REFUND_PAYOUT_PAYMENT_TYPE: "RFC",
}
EMPTY_CLASS_NO_STUDENT_REASON = "Khong co hoc vien dang ky cho buoi hoc"
COMPLAINT_WINDOW = timedelta(hours=2)
ECONNECT_HOTLINE = "0335837165"


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _build_class_code(cls) -> str:
    return build_class_code(cls)


def _safe_class_code(cls: Optional[Class]) -> Optional[str]:
    if cls is None:
        return None
    try:
        return _build_class_code(cls)
    except Exception:  # pragma: no cover - defensive logging helper
        return None


def _log_payment_failure(
    *,
    context: str,
    payment: Optional[Payment],
    cls: Optional[Class],
    booking: Optional[Booking] = None,
    reason: str,
) -> None:
    logger.error(
        "Payment failed | context=%s | payment_type=%s | transaction_ref=%s | provider_order_id=%s | class_id=%s | class_code=%s | booking_id=%s | amount=%s | status=%s | reason=%s",
        context,
        payment.payment_type if payment else None,
        payment.transaction_ref if payment else None,
        payment.provider_order_id if payment else None,
        cls.id if cls else None,
        _safe_class_code(cls),
        booking.id if booking else None,
        str(payment.amount) if payment else None,
        payment.status if payment else None,
        reason,
    )


def _log_payout_failure(
    *,
    kind: str,
    cls: Class,
    reason: str,
    payment: Optional[Payment] = None,
    booking: Optional[Booking] = None,
    amount: Optional[Decimal] = None,
) -> None:
    logger.error(
        "Payout failed | kind=%s | class_id=%s | class_code=%s | booking_id=%s | payment_id=%s | transaction_ref=%s | provider_order_id=%s | amount=%s | payout_status=%s | reason=%s",
        kind,
        cls.id,
        _safe_class_code(cls),
        booking.id if booking else None,
        payment.id if payment else None,
        payment.transaction_ref if payment else None,
        payment.provider_order_id if payment else None,
        str(amount if amount is not None else (payment.amount if payment else None)),
        payment.status if payment else cls.tutor_payout_status,
        reason,
    )


def _generate_transaction_ref(prefix: str) -> str:
    return f"{prefix}-{uuid.uuid4().hex[:16].upper()}"


def _payout_reference_id(
    db: Session,
    *,
    payment_type: str,
    subject_id: str,
    class_id: Optional[str] = None,
    booking_id: Optional[str] = None,
) -> str:
    """Ma gui payOS (reference_id + idempotency key) cho lan chi tiep theo.

    Ma chi phu thuoc loai lenh, doi tuong (subject_id) va so lan payOS da tu choi
    ro rang. Request loi/rollback sau khi payOS da nhan lenh, hoac loi mang khong
    ro ket qua, se dung lai dung ma nay o lan sau nen payOS khong chuyen tien hai lan.
    """
    query = db.query(func.count(Payment.id)).filter(
        Payment.payment_type == payment_type,
        Payment.status == "failed",
        Payment.provider_outcome_unknown.is_(False),
    )
    if booking_id:
        query = query.filter(Payment.booking_id == booking_id)
    else:
        query = query.filter(Payment.class_id == class_id)
    attempt = (query.scalar() or 0) + 1
    digest = hashlib.sha1(f"{payment_type}:{subject_id}".encode()).hexdigest()[:12].upper()
    return f"{_PAYOUT_REFERENCE_PREFIX[payment_type]}-{digest}-{attempt:02d}"


def _tuition_payment_id_for_booking(db: Session, booking_id: str) -> str:
    """Hoc phi goc cua lan dang ky gan nhat (booking co the duoc dang ky lai sau khi huy)."""
    tuition = (
        db.query(Payment.id)
        .filter(Payment.booking_id == booking_id, Payment.payment_type == "tuition")
        .order_by(Payment.created_at.desc())
        .first()
    )
    return tuition[0] if tuition else booking_id


def _format_cancel_underfilled_reason(hours: float) -> str:
    display = int(hours) if float(hours).is_integer() else hours
    return f"Không đủ học viên tối thiểu trước {display} giờ"


def _is_underfilled_cancellation_reason(reason: Optional[str]) -> bool:
    normalized = (reason or "").strip().lower()
    return "hoc vien toi thieu" in normalized or "học viên tối thiểu" in normalized


def _is_empty_class_cancellation_reason(reason: Optional[str]) -> bool:
    normalized = (reason or "").strip().lower()
    return (
        EMPTY_CLASS_NO_STUDENT_REASON.lower() in normalized
        or "khong co hoc vien dang ky" in normalized
    )


def _is_creation_fee_refund_eligible_cancellation_reason(reason: Optional[str]) -> bool:
    return _is_underfilled_cancellation_reason(reason) or _is_empty_class_cancellation_reason(reason)


def _get_user_or_404(db: Session, user_id: str) -> User:
    user = db.query(User).filter(User.id == user_id).first()
    if not user:
        raise HTTPException(status_code=404, detail="Không tìm thấy người dùng")
    return user


def _get_class_or_404(db: Session, class_id: str, for_update: bool = False) -> Class:
    query = db.query(Class).filter(Class.id == class_id)
    if for_update:
        # populate_existing: nap lai dong vua khoa, khong dung ban cu da co
        # trong session (neu khong, hai thanh toan dong thoi co the cung doc
        # si so cu va cung duoc nhan cho cuoi).
        query = query.with_for_update().populate_existing()
    cls = query.first()
    if not cls:
        raise HTTPException(status_code=404, detail="Khong tim thay lop hoc")
    return cls


def _lock_class_then_booking(db: Session, booking_id: str) -> tuple[Optional[Class], Optional[Booking]]:
    """Khoa theo cung thu tu voi xac nhan thanh toan (class -> booking) de tranh deadlock."""
    booking_ref = db.query(Booking.class_id).filter(Booking.id == booking_id).first()
    if not booking_ref:
        return None, None
    cls = _get_class_or_404(db, booking_ref.class_id, for_update=True)
    booking = (
        db.query(Booking)
        .filter(Booking.id == booking_id)
        .with_for_update()
        .populate_existing()
        .first()
    )
    return cls, booking


def _get_payment_by_reference_or_order_id(db: Session, reference: str) -> Optional[Payment]:
    payment = db.query(Payment).filter(Payment.transaction_ref == reference).first()
    if payment:
        return payment
    return db.query(Payment).filter(Payment.provider_order_id == reference).first()


def _get_teacher_profile_or_404(db: Session, teacher_id: str) -> TeacherProfile:
    teacher_profile = db.query(TeacherProfile).filter(TeacherProfile.user_id == teacher_id).first()
    if not teacher_profile:
        raise HTTPException(status_code=404, detail="Tutor chua co ho so giao vien")
    return teacher_profile


def _require_mock_payment_routes_enabled() -> None:
    if not is_payment_mock_mode_enabled():
        raise HTTPException(status_code=404, detail="Mock payment routes da bi tat trong moi truong nay")


def _refund_kind(payment: Payment) -> Optional[str]:
    if payment.status == "refunded" and (payment.failure_reason or "").startswith(
        (CLASS_FULL_REFUND_REASON, LEGACY_CLASS_FULL_REFUND_REASON)
    ):
        return "class_full"
    return None


def _serialize_payment(
    payment: Payment,
    cls: Optional[Class] = None,
    booking: Optional[Booking] = None,
    message: Optional[str] = None,
) -> PaymentResponse:
    return PaymentResponse(
        payment_id=payment.id,
        transaction_ref=payment.transaction_ref,
        provider=payment.provider,
        payment_type=payment.payment_type,
        amount=payment.amount,
        status=payment.status,
        redirect_url=payment.redirect_url,
        class_id=payment.class_id,
        booking_id=payment.booking_id,
        class_status=cls.status if cls else None,
        booking_status=booking.status if booking else None,
        escrow_status=booking.escrow_status if booking else None,
        message=message,
        paid_at=payment.paid_at,
        refund_kind=_refund_kind(payment),
    )


def _payment_status_message(payment: Payment) -> str:
    status_messages = {
        "pending": "Đang chờ kết quả thanh toán",
        "processing": "Giao dịch đang được xử lý",
        "paid": "Thanh toán thành công",
        "released": "Học phí đã được chuyển cho gia sư",
        "refunded": (
            CLASS_FULL_REFUND_REASON
            if _refund_kind(payment) == "class_full"
            else "Giao dịch đã được hoàn tiền. Tiền sẽ về tài khoản ngân hàng của bạn."
        ),
        "failed": payment.failure_reason or "Thanh toán không thành công",
        "disputed": "Học phí đang được giữ lại để xử lý khiếu nại",
    }
    return status_messages.get(payment.status, payment.status)


def _sync_transaction_status_with_provider(
    db: Session,
    payment: Payment,
) -> tuple[Payment, Optional[Class], Optional[Booking]]:
    cls = _get_class_or_404(db, payment.class_id) if payment.class_id else None
    booking = db.query(Booking).filter(Booking.id == payment.booking_id).first() if payment.booking_id else None

    if payment.provider != PAYOS_PROVIDER:
        return payment, cls, booking

    if payment.status not in {"pending", "processing"}:
        return payment, cls, booking

    provider_order_id = (payment.provider_order_id or "").strip()
    if not provider_order_id:
        return payment, cls, booking

    try:
        gateway_status = fetch_provider_payment_status(PAYOS_PROVIDER, provider_order_id)
    except PaymentGatewayError:
        return payment, cls, booking

    if gateway_status.raw_payload:
        payment.provider_payload = gateway_status.raw_payload

    provider_status = (gateway_status.provider_status or "").upper()
    if provider_status in {"PAID", "CANCELLED", "FAILED", "EXPIRED"}:
        processed_payment = _process_payment_result(
            db=db,
            transaction_ref=gateway_status.transaction_ref,
            is_success=provider_status == "PAID",
            provider_transaction_id=gateway_status.provider_transaction_id,
            message=gateway_status.message,
            raw_payload=gateway_status.raw_payload,
        )
        refreshed_payment = _get_payment_by_reference_or_order_id(
            db,
            processed_payment.transaction_ref,
        )
        if refreshed_payment:
            payment = refreshed_payment
            cls = _get_class_or_404(db, payment.class_id) if payment.class_id else None
            booking = (
                db.query(Booking).filter(Booking.id == payment.booking_id).first()
                if payment.booking_id
                else None
            )
        return payment, cls, booking

    if provider_status == "PROCESSING" and payment.status != "processing":
        payment.status = "processing"
        db.commit()
        db.refresh(payment)

    cls = _get_class_or_404(db, payment.class_id) if payment.class_id else None
    booking = db.query(Booking).filter(Booking.id == payment.booking_id).first() if payment.booking_id else None
    return payment, cls, booking


def _serialize_transaction_status(
    payment: Payment,
    cls: Optional[Class] = None,
    booking: Optional[Booking] = None,
) -> PaymentTransactionStatusResponse:
    return PaymentTransactionStatusResponse(
        payment_id=payment.id,
        transaction_ref=payment.transaction_ref,
        payment_type=payment.payment_type,
        provider=payment.provider,
        status=payment.status,
        amount=payment.amount,
        redirect_url=payment.redirect_url,
        booking_id=payment.booking_id,
        class_id=payment.class_id,
        booking_status=booking.status if booking else None,
        escrow_status=booking.escrow_status if booking else None,
        class_status=cls.status if cls else None,
        message=_payment_status_message(payment),
        paid_at=payment.paid_at,
        refund_kind=_refund_kind(payment),
    )


def _payment_return_deep_link(
    *,
    transaction_ref: str,
    status: str,
    provider_order_id: Optional[str] = None,
) -> str:
    scheme = (os.getenv("APP_DEEP_LINK_SCHEME", "econnect") or "econnect").strip()
    scheme = scheme.rstrip(":/") or "econnect"
    query_params = {
        "transaction_ref": transaction_ref,
        "status": status,
    }
    if provider_order_id:
        query_params["provider_order_id"] = provider_order_id
    return f"{scheme}:///payment-return?{urlencode(query_params)}"


def _render_payment_status_page(
    *,
    title: str,
    message: str,
    transaction_ref: str,
    status: str,
    provider_order_id: Optional[str] = None,
) -> str:
    app_deep_link = _payment_return_deep_link(
        transaction_ref=transaction_ref,
        status=status,
        provider_order_id=provider_order_id,
    )
    provider_order_html = (
        f"<p><strong>Provider order:</strong> {escape(provider_order_id)}</p>"
        if provider_order_id
        else ""
    )
    safe_title = escape(title)
    safe_message = escape(message)
    safe_transaction_ref = escape(transaction_ref)
    safe_status = escape(status)
    safe_app_deep_link = escape(app_deep_link, quote=True)
    return f"""
<!doctype html>
<html lang="vi">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>{safe_title}</title>
</head>
<body style="font-family: Arial, sans-serif; padding: 24px; background: #f5f7fb;">
  <div style="max-width: 560px; margin: 40px auto; background: white; border-radius: 16px; padding: 24px; box-shadow: 0 10px 40px rgba(19, 35, 72, 0.12);">
    <h1 style="margin-top: 0;">{safe_title}</h1>
    <p>{safe_message}</p>
    <p><strong>Transaction:</strong> {safe_transaction_ref}</p>
    {provider_order_html}
    <p><strong>Status:</strong> {safe_status}</p>
    <p>
      <a id="returnAppLink" href="{safe_app_deep_link}" style="display: inline-block; margin-top: 12px; padding: 12px 16px; border-radius: 10px; background: #2563eb; color: white; text-decoration: none; font-weight: 700;">
        Quay lại ứng dụng EConnect
      </a>
    </p>
    <p style="color: #5f6b7a; font-size: 14px;">Nếu ứng dụng không tự mở, hãy bấm nút phía trên.</p>
  </div>
  <script>
    window.setTimeout(function () {{
      window.location.href = document.getElementById('returnAppLink').href;
    }}, 350);
  </script>
</body>
</html>
"""


def _resolve_teacher_bank_bin(teacher_profile: TeacherProfile) -> Optional[str]:
    if teacher_profile.bank_bin and teacher_profile.bank_bin.strip():
        return teacher_profile.bank_bin.strip()
    bank_name = (teacher_profile.bank_name or "").strip()
    if bank_name.isdigit():
        return bank_name
    return None


def _require_teacher_payout_destination(teacher_profile: TeacherProfile) -> tuple[str, str]:
    bank_bin = _resolve_teacher_bank_bin(teacher_profile)
    account_number = (teacher_profile.bank_account_number or "").strip()

    missing_fields = []
    if not bank_bin:
        missing_fields.append("bank_bin")
    if not account_number:
        missing_fields.append("bank_account_number")

    if missing_fields:
        raise PaymentGatewayError(
            "Tutor chua cap nhat day du thong tin payout payOS: "
            + ", ".join(missing_fields)
        )

    return bank_bin, account_number


def _build_payout_description(cls: Class) -> str:
    return f"Payout {_build_class_code(cls)}"[:25]


def _ensure_class_ready_for_payout(cls: Class, *, now: datetime) -> None:
    if cls.status not in {"scheduled", "completed"}:
        raise HTTPException(status_code=400, detail="Lop hoc chua o trang thai co the payout")
    if cls.end_time > now - timedelta(hours=2):
        raise HTTPException(status_code=400, detail="Chua qua 2 gio sau khi lop ket thuc")
    if cls.has_active_dispute:
        raise HTTPException(status_code=400, detail="Lop hoc dang co khieu nai, chua the payout")


def _mark_bookings_released(
    booking_rows: list[tuple[Booking, Payment]],
    *,
    released_at: datetime,
) -> Decimal:
    released_amount = Decimal("0")
    for booking, payment in booking_rows:
        booking.status = "completed"
        booking.escrow_status = "released"
        payment.status = "released"
        payment.released_at = released_at
        released_amount += Decimal(payment.amount)
    return released_amount


def _serialize_payout_balance_response(
    account_number: str,
    account_name: str,
    currency: str,
    balance: Decimal,
) -> PayOSPayoutBalanceResponse:
    return PayOSPayoutBalanceResponse(
        account_number=account_number,
        account_name=account_name,
        currency=currency,
        balance=balance,
    )


def _sync_class_participants(db: Session, class_id: str) -> int:
    db.flush()
    active_count = (
        db.query(func.count(Booking.id))
        .filter(Booking.class_id == class_id, Booking.status.in_(["confirmed", "completed"]))
        .scalar()
    ) or 0
    cls = _get_class_or_404(db, class_id)
    cls.current_participants = active_count
    return active_count


def _count_open_disputes(db: Session, class_id: str) -> int:
    # Session tat autoflush: ghi thay doi complaint_status vua sua truoc khi dem,
    # neu khong khieu nai vua xu ly van bi tinh la dang mo (lop ket on_hold).
    db.flush()
    return (
        db.query(func.count(Booking.id))
        .filter(Booking.class_id == class_id, Booking.complaint_status == "open")
        .scalar()
    ) or 0


def _active_student_ids_for_class(db: Session, class_id: str) -> list[str]:
    db.flush()  # autoflush tat: doc ca thay doi chua ghi trong giao dich nay
    rows = (
        db.query(Booking.student_id)
        .filter(
            Booking.class_id == class_id,
            Booking.status.in_(["confirmed", "completed"]),
            Booking.payment_status == "paid",
        )
        .all()
    )
    return [student_id for student_id, in rows]


def _mark_minimum_participants_reached(db: Session, cls: Class) -> None:
    if cls.minimum_participants_reached or cls.current_participants < cls.min_participants:
        return

    cls.minimum_participants_reached = True
    cls.minimum_participants_reached_at = _now()
    if cls.tutor_confirmation_status == "waiting_minimum":
        cls.tutor_confirmation_status = "pending"

    notify_tutor_minimum_reached(db, cls=cls)


def _unmark_minimum_participants_if_below(cls: Class) -> None:
    """Si so tut duoi toi thieu (hoc vien huy) -> lop quay lai cho du hoc vien.

    Gia su phai xac nhan day lai khi lop du nguoi tro lai.
    """
    if cls.current_participants >= cls.min_participants:
        return
    cls.minimum_participants_reached = False
    cls.minimum_participants_reached_at = None
    if cls.tutor_confirmation_status in {"pending", "confirmed"}:
        cls.tutor_confirmation_status = "waiting_minimum"
        cls.tutor_confirmed_at = None


def _create_refund_payment(
    db: Session,
    *,
    payer_user_id: str,
    payee_user_id: str,
    class_id: Optional[str],
    booking_id: Optional[str],
    amount: Decimal,
    provider: str,
    reason: str,
) -> Payment:
    refund = Payment(
        id=str(uuid.uuid4()),
        booking_id=booking_id,
        class_id=class_id,
        payer_user_id=payer_user_id,
        payee_user_id=payee_user_id,
        payment_type="refund",
        provider=provider,
        amount=amount,
        status="refunded",
        transaction_ref=_generate_transaction_ref("REF"),
        provider_payload=reason,
        refunded_at=_now(),
    )
    db.add(refund)
    return refund


def _latest_refund_payment_for_booking(db: Session, booking_id: str) -> Optional[Payment]:
    return (
        db.query(Payment)
        .filter(
            Payment.booking_id == booking_id,
            Payment.payment_type == "refund",
        )
        .order_by(Payment.created_at.desc())
        .first()
    )


def _get_student_profile(db: Session, student_id: str) -> Optional[StudentProfile]:
    return db.query(StudentProfile).filter(StudentProfile.user_id == student_id).first()


def _resolve_student_bank_bin(student_profile: Optional[StudentProfile]) -> Optional[str]:
    if student_profile is None:
        return None
    if student_profile.bank_bin and student_profile.bank_bin.strip():
        return student_profile.bank_bin.strip()
    bank_name = (student_profile.bank_name or "").strip()
    if bank_name.isdigit():
        return bank_name
    return None


def _require_student_refund_destination(student_profile: Optional[StudentProfile]) -> tuple[str, str]:
    bank_bin = _resolve_student_bank_bin(student_profile)
    account_number = (student_profile.bank_account_number or "").strip() if student_profile else ""

    missing_fields = []
    if not bank_bin:
        missing_fields.append("bank_bin")
    if not account_number:
        missing_fields.append("bank_account_number")

    if missing_fields:
        raise PaymentGatewayError(
            "Hoc vien chua cap nhat day du thong tin nhan hoan tien: "
            + ", ".join(missing_fields)
        )

    return bank_bin, account_number


def _require_teacher_bank_account_for_class_creation(
    teacher_profile: Optional[TeacherProfile],
) -> None:
    bank_bin = _resolve_teacher_bank_bin(teacher_profile) if teacher_profile else None
    account_number = (
        (teacher_profile.bank_account_number or "").strip() if teacher_profile else ""
    )
    missing_fields = []
    if not bank_bin:
        missing_fields.append("bank_bin")
    if not account_number:
        missing_fields.append("bank_account_number")
    if missing_fields:
        raise HTTPException(
            status_code=400,
            detail=(
                "Gia su can cap nhat tai khoan ngan hang nhan tien "
                "truoc khi tao lop: "
                + ", ".join(missing_fields)
            ),
        )


def _require_student_bank_account_for_registration(
    student_profile: Optional[StudentProfile],
) -> None:
    bank_bin = _resolve_student_bank_bin(student_profile)
    account_number = (
        (student_profile.bank_account_number or "").strip() if student_profile else ""
    )
    account_holder = (
        (student_profile.bank_account_holder or "").strip() if student_profile else ""
    )
    bank_name = (student_profile.bank_name or "").strip() if student_profile else ""

    missing_fields = []
    if not bank_name:
        missing_fields.append("bank_name")
    if not bank_bin:
        missing_fields.append("bank_bin")
    if not account_number:
        missing_fields.append("bank_account_number")
    if not account_holder:
        missing_fields.append("bank_account_holder")

    if missing_fields:
        raise HTTPException(
            status_code=400,
            detail=(
                "Hoc vien can cap nhat day du thong tin tai khoan ngan hang "
                "truoc khi dang ky lop: "
                + ", ".join(missing_fields)
            ),
        )


def _build_student_refund_description(cls: Class) -> str:
    return f"Refund {_build_class_code(cls)}"[:25]


def _build_student_refund_payout_payment(
    *,
    booking: Booking,
    refund_payment: Payment,
    transaction_ref: str,
    provider: str,
    provider_order_id: Optional[str],
    raw_payload: Optional[str],
    status: str,
    processed_at: datetime,
    failure_reason: Optional[str] = None,
) -> Payment:
    payout_payment = Payment(
        id=str(uuid.uuid4()),
        booking_id=booking.id,
        class_id=booking.class_id,
        payer_user_id=booking.student_id,
        payee_user_id=booking.student_id,
        payment_type=STUDENT_REFUND_PAYOUT_PAYMENT_TYPE,
        provider=provider,
        amount=Decimal(refund_payment.amount),
        status=status,
        transaction_ref=transaction_ref,
        provider_order_id=provider_order_id,
        provider_payload=raw_payload,
        failure_reason=failure_reason,
    )
    if status == "released":
        payout_payment.released_at = processed_at
    return payout_payment


def _create_student_refund_payout_attempt(
    *,
    db: Session,
    cls: Class,
    booking: Booking,
    refund_payment: Payment,
    processed_at: datetime,
) -> Payment:
    transaction_ref = _generate_transaction_ref("SRF")
    reference_id = _payout_reference_id(
        db,
        payment_type=STUDENT_REFUND_PAYOUT_PAYMENT_TYPE,
        subject_id=_tuition_payment_id_for_booking(db, booking.id),
        booking_id=booking.id,
    )
    outcome_unknown = False

    try:
        student_profile = _get_student_profile(db, booking.student_id)
        bank_bin, bank_account_number = _require_student_refund_destination(student_profile)
        payout_result = create_provider_payout(
            provider=PAYOS_PROVIDER,
            reference_id=reference_id,
            amount=Decimal(refund_payment.amount),
            description=_build_student_refund_description(cls),
            to_bin=bank_bin,
            to_account_number=bank_account_number,
        )
        payout_payment = _build_student_refund_payout_payment(
            booking=booking,
            refund_payment=refund_payment,
            transaction_ref=transaction_ref,
            provider=PAYOS_PROVIDER,
            provider_order_id=payout_result.provider_order_id,
            raw_payload=payout_result.raw_payload,
            status=payout_result.local_status,
            processed_at=processed_at,
            failure_reason=(
                payout_result.message if payout_result.local_status == "failed" else None
            ),
        )
    except PaymentGatewayError as exc:
        outcome_unknown = exc.outcome_unknown
        payout_payment = _build_student_refund_payout_payment(
            booking=booking,
            refund_payment=refund_payment,
            transaction_ref=transaction_ref,
            provider=PAYOS_PROVIDER,
            provider_order_id=None,
            raw_payload=None,
            status="failed",
            processed_at=processed_at,
            failure_reason=str(exc),
        )
    payout_payment.provider_reference_id = reference_id
    payout_payment.provider_outcome_unknown = outcome_unknown

    if payout_payment.status == "failed":
        _log_payout_failure(
            kind="student_refund",
            cls=cls,
            booking=booking,
            payment=payout_payment,
            amount=Decimal(refund_payment.amount),
            reason=payout_payment.failure_reason or "Unknown student refund payout failure",
        )

    db.add(payout_payment)
    return payout_payment


def _released_student_refund_payout_for_booking(
    db: Session,
    booking_id: str,
    *,
    since: Optional[datetime] = None,
) -> Optional[Payment]:
    """Lenh hoan da chuyen xong. `since`: chi tinh lenh cua lan hoan hien tai
    (booking dang ky lai sau khi tu huy co nhieu lan hoan)."""
    db.flush()
    query = db.query(Payment).filter(
        Payment.booking_id == booking_id,
        Payment.payment_type == STUDENT_REFUND_PAYOUT_PAYMENT_TYPE,
        Payment.provider == PAYOS_PROVIDER,
        Payment.status == "released",
    )
    if since is not None:
        query = query.filter(Payment.created_at >= since)
    return query.order_by(Payment.created_at.desc()).first()


def _latest_student_refund_payout_for_booking(db: Session, booking_id: str) -> Optional[Payment]:
    return (
        db.query(Payment)
        .filter(
            Payment.booking_id == booking_id,
            Payment.payment_type == STUDENT_REFUND_PAYOUT_PAYMENT_TYPE,
            Payment.provider == PAYOS_PROVIDER,
        )
        .order_by(Payment.created_at.desc())
        .first()
    )


def _notify_student_refund_payout_updated(
    *,
    db: Session,
    cls: Class,
    booking: Booking,
    refund_amount: Decimal,
    refund_reason: str,
    payout_payment: Payment,
) -> None:
    notify_refund_issued(
        db,
        cls=cls,
        student_user_id=booking.student_id,
        amount=refund_amount,
        reason=refund_reason,
        booking_id=booking.id,
        refund_status=payout_payment.status,
        transaction_ref=payout_payment.transaction_ref,
        provider_order_id=payout_payment.provider_order_id,
        message=payout_payment.failure_reason,
    )


def _start_student_refund_payout(
    *,
    db: Session,
    cls: Class,
    booking: Booking,
    refund_payment: Payment,
    refund_reason: str,
    processed_at: datetime,
) -> Payment:
    refund_payout = _create_student_refund_payout_attempt(
        db=db,
        cls=cls,
        booking=booking,
        refund_payment=refund_payment,
        processed_at=processed_at,
    )
    _notify_student_refund_payout_updated(
        db=db,
        cls=cls,
        booking=booking,
        refund_amount=Decimal(refund_payment.amount),
        refund_reason=refund_reason,
        payout_payment=refund_payout,
    )
    return refund_payout


def _refund_booking(
    db: Session,
    booking: Booking,
    payment: Payment,
    reason: str,
    *,
    cls: Optional[Class] = None,
) -> None:
    processed_at = _now()
    booking_was_holding_seat = (
        booking.status in {"confirmed", "completed"} and booking.payment_status == "paid"
    )
    booking.status = "refunded"
    booking.payment_status = "refunded"
    booking.escrow_status = "refunded"
    booking.cancelled_at = processed_at
    booking.cancel_reason = reason

    payment.status = "refunded"
    payment.refunded_at = processed_at
    payment.failure_reason = reason

    refund_payment = _create_refund_payment(
        db,
        payer_user_id=payment.payer_user_id,
        payee_user_id=booking.student_id,
        class_id=booking.class_id,
        booking_id=booking.id,
        amount=payment.amount,
        provider=payment.provider,
        reason=reason,
    )

    target_class = cls or _get_class_or_404(db, booking.class_id)
    _start_student_refund_payout(
        db=db,
        cls=target_class,
        booking=booking,
        refund_payment=refund_payment,
        refund_reason=reason,
        processed_at=processed_at,
    )
    # Hoan tien cho booking dang chiem cho cua lop con sap dien ra -> co cho trong
    if (
        booking_was_holding_seat
        and target_class.status == "scheduled"
        and target_class.start_time > processed_at
    ):
        target_class.current_participants = _sync_class_participants(db, target_class.id)
        _unmark_minimum_participants_if_below(target_class)
        notify_waitlist_seat_available(db, cls=target_class)


def _require_role(user: User, allowed_roles: set[str]) -> None:
    if user.role not in allowed_roles:
        raise HTTPException(status_code=403, detail="Ban khong co quyen thuc hien thao tac nay")


def _require_payment_access(user: User, payment: Payment) -> None:
    if user.role == "admin":
        return
    if user.id in {payment.payer_user_id, payment.payee_user_id}:
        return
    raise HTTPException(status_code=403, detail="Ban khong co quyen xem giao dich nay")


def _require_class_summary_access(db: Session, user: User, cls: Class) -> None:
    if user.role == "admin":
        return
    if user.role == "teacher" and cls.teacher_id == user.id:
        return
    raise HTTPException(status_code=403, detail="Ban khong co quyen xem tong quan thanh toan cua lop nay")


def _require_admin_or_job_secret(
    db: Session,
    *,
    user_dict: Optional[dict],
    x_job_secret: Optional[str],
) -> None:
    if user_dict is not None:
        user = _get_user_or_404(db, user_dict["uid"])
        _require_role(user, {"admin"})
        return

    if JOB_SECRET and x_job_secret == JOB_SECRET:
        return

    if JOB_SECRET:
        raise HTTPException(status_code=401, detail="Can x-job-secret hop le hoac token admin")
    raise HTTPException(status_code=401, detail="Can token admin de goi job endpoint")


def _process_payment_result(
    *,
    db: Session,
    transaction_ref: str,
    is_success: bool,
    provider_transaction_id: Optional[str] = None,
    message: Optional[str] = None,
    raw_payload: Optional[str] = None,
) -> PaymentResponse:
    payment = _get_payment_by_reference_or_order_id(db, transaction_ref)
    if not payment:
        raise HTTPException(status_code=404, detail="Khong tim thay giao dich")
    payment = (
        db.query(Payment)
        .filter(Payment.id == payment.id)
        .with_for_update()
        .populate_existing()
        .first()
    )

    cls = _get_class_or_404(db, payment.class_id) if payment.class_id else None
    booking = db.query(Booking).filter(Booking.id == payment.booking_id).first() if payment.booking_id else None

    if raw_payload:
        payment.provider_payload = raw_payload

    if payment.status in {"paid", "refunded", "failed", "released"}:
        db.commit()
        return _serialize_payment(payment, cls=cls, booking=booking, message="Giao dịch đã được xử lý trước đó")

    if not is_success:
        payment.status = "failed"
        payment.failure_reason = message or "Cổng thanh toán báo giao dịch không thành công"
        if payment.payment_type == "class_creation" and cls:
            cls.creation_payment_status = "unpaid"
        if booking:
            booking.status = "cancelled"
            booking.payment_status = "failed"
            booking.cancelled_at = _now()
            booking.cancel_reason = payment.failure_reason
        _log_payment_failure(
            context="process_payment_result",
            payment=payment,
            cls=cls,
            booking=booking,
            reason=payment.failure_reason,
        )
        db.commit()
        return _serialize_payment(payment, cls=cls, booking=booking, message="Thanh toán không thành công")

    payment.status = "paid"
    if provider_transaction_id and not payment.provider_order_id:
        payment.provider_order_id = provider_transaction_id
    payment.paid_at = _now()

    if payment.payment_type == "class_creation":
        if not cls:
            raise HTTPException(status_code=500, detail="Lop hoc lien ket khong ton tai")
        cls.creation_payment_status = "paid"
        cls.creation_paid_at = payment.paid_at
        cls.status = "scheduled"
        cls.creation_payment_reference = payment.transaction_ref
        db.commit()
        db.refresh(cls)
        db.refresh(payment)
        return _serialize_payment(payment, cls=cls, message="Thanh toán thành công, lớp học đã được tạo")

    if payment.payment_type == "tuition":
        if not booking or not cls:
            raise HTTPException(status_code=500, detail="Booking thanh toan khong hop le")

        locked_class = _get_class_or_404(db, cls.id, for_update=True)
        locked_booking = db.query(Booking).filter(Booking.id == booking.id).with_for_update().populate_existing().first()
        if not locked_booking:
            raise HTTPException(status_code=500, detail="Booking khong ton tai")

        if locked_booking.status in {"confirmed", "completed", "refunded"}:
            db.commit()
            return _serialize_payment(payment, cls=locked_class, booking=locked_booking, message="Đăng ký đã được xử lý trước đó")

        if locked_class.status != "scheduled":
            _refund_booking(
                db,
                locked_booking,
                payment,
                "Lớp học không còn nhận đăng ký (đã hủy hoặc đã kết thúc)",
                cls=locked_class,
            )
            db.commit()
            return _serialize_payment(payment, cls=locked_class, booking=locked_booking, message="Đã hoàn tiền vì lớp học không còn nhận đăng ký")

        if locked_class.creation_payment_status != "paid":
            _refund_booking(
                db,
                locked_booking,
                payment,
                "Lớp học chưa được kích hoạt",
                cls=locked_class,
            )
            db.commit()
            return _serialize_payment(payment, cls=locked_class, booking=locked_booking, message="Đã hoàn tiền vì lớp học chưa được kích hoạt")

        if locked_class.current_participants >= locked_class.max_participants:
            _refund_booking(
                db,
                locked_booking,
                payment,
                CLASS_FULL_REFUND_REASON,
                cls=locked_class,
            )
            db.commit()
            return _serialize_payment(payment, cls=locked_class, booking=locked_booking, message=CLASS_FULL_REFUND_REASON)

        locked_class.current_participants += 1
        locked_booking.status = "confirmed"
        locked_booking.payment_status = "paid"
        locked_booking.escrow_status = "held"
        locked_booking.escrow_held_at = payment.paid_at
        _mark_minimum_participants_reached(db, locked_class)
        if locked_class.tutor_confirmation_status == "confirmed":
            notify_student_tutor_already_confirmed(
                db,
                cls=locked_class,
                student_user_id=locked_booking.student_id,
            )
        db.commit()
        db.refresh(locked_class)
        db.refresh(locked_booking)
        db.refresh(payment)
        return _serialize_payment(payment, cls=locked_class, booking=locked_booking, message="Thanh toán thành công, bạn đã được giữ chỗ")

    raise HTTPException(status_code=400, detail="Loai giao dich khong duoc ho tro cho callback")


@router.post("/class-creation/request", response_model=PaymentResponse, status_code=201)
def create_class_payment_request(
    body: CreateClassPaymentRequest,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    teacher = _get_user_or_404(db, user_dict["uid"])
    _require_role(teacher, {"teacher"})
    _require_teacher_bank_account_for_class_creation(
        db.query(TeacherProfile).filter(TeacherProfile.user_id == teacher.id).first()
    )

    class_data = body.class_payload
    lead_block = class_start_lead_block_reason(class_data.start_time, _now())
    if lead_block:
        raise HTTPException(status_code=400, detail=lead_block)
    resolved_topic = ensure_topic_record(db, class_data.topic)
    selected_location = get_active_learning_location_or_400(db, class_data.location_id)

    creation_fee = calculate_creation_fee(class_data.price)
    new_class = Class(
        id=str(uuid.uuid4()),
        teacher_id=teacher.id,
        topic_id=resolved_topic.id,
        topic=resolved_topic.name,
        title=class_data.title,
        description=class_data.description,
        level=class_data.level,
        location_name=selected_location.name,
        location_address=selected_location.address,
        location_notes=selected_location.notes,
        latitude=selected_location.latitude,
        longitude=selected_location.longitude,
        start_time=class_data.start_time,
        end_time=class_data.end_time,
        min_participants=class_data.min_participants,
        max_participants=class_data.max_participants,
        current_participants=0,
        price=class_data.price,
        creation_fee_amount=creation_fee,
        creation_payment_status="pending",
        thumbnail_url=class_data.thumbnail_url,
        material_url=class_data.material_url,
        material_file_name=class_data.material_file_name,
        status="draft",
        tutor_payout_status="pending",
        tutor_payout_amount=Decimal("0"),
        minimum_participants_reached=False,
        tutor_confirmation_status="waiting_minimum",
    )

    payment = Payment(
        id=str(uuid.uuid4()),
        class_id=new_class.id,
        payer_user_id=teacher.id,
        payee_user_id=None,
        payment_type="class_creation",
        provider=PAYOS_PROVIDER,
        amount=creation_fee,
        status="pending",
        transaction_ref=_generate_transaction_ref("CRF"),
        provider_payload=class_data.model_dump_json(),
    )

    try:
        provider_result = create_provider_payment_url(
            provider=PAYOS_PROVIDER,
            transaction_ref=payment.transaction_ref,
            amount=creation_fee,
            order_info=f"Thanh toan phi tao lop {class_data.title}",
            extra_data={
                "class_id": new_class.id,
                "payment_type": "class_creation",
                "buyer_name": teacher.full_name,
                "buyer_email": teacher.email,
                "buyer_phone": teacher.phone,
            },
        )
    except PaymentGatewayError as exc:
        _log_payment_failure(
            context="create_class_payment_request",
            payment=payment,
            cls=new_class,
            reason=str(exc),
        )
        raise HTTPException(status_code=400, detail=str(exc)) from exc

    payment.redirect_url = provider_result.redirect_url
    payment.provider_order_id = provider_result.provider_order_id
    payment.provider_payload = provider_result.provider_payload or payment.provider_payload
    new_class.creation_payment_reference = payment.transaction_ref

    db.add(new_class)
    db.add(payment)
    db.commit()
    db.refresh(payment)
    db.refresh(new_class)

    return _serialize_payment(payment, cls=new_class, message="Thanh toan phi tao lop de kich hoat lop hoc")


@router.post("/classes/{class_id}/join/request", response_model=PaymentResponse, status_code=201)
def create_join_payment_request(
    class_id: str,
    _: JoinClassPaymentRequest,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    student = _get_user_or_404(db, user_dict["uid"])
    _require_role(student, {"student"})

    cls = _get_class_or_404(db, class_id)
    if cls.status != "scheduled" or cls.creation_payment_status != "paid":
        raise HTTPException(status_code=400, detail="Lớp học chưa mở đăng ký")
    if cls.start_time <= _now():
        raise HTTPException(status_code=400, detail="Lớp học đã bắt đầu, không thể đăng ký")
    if cls.teacher_id == student.id:
        raise HTTPException(status_code=400, detail="Tutor khong the tu dang ky lop cua minh")
    if cls.current_participants >= cls.max_participants:
        raise HTTPException(status_code=409, detail=CLASS_FULL_DETAIL)

    existing_booking = db.query(Booking).filter(Booking.class_id == class_id, Booking.student_id == student.id).first()
    if existing_booking and existing_booking.status == "payment_pending":
        # Hoc vien bo do trang thanh toan: link payOS het han sau 15 phut nhung
        # payOS khong gui webhook cho link het han. Hoi payOS de giai phong booking.
        pending_payment = (
            db.query(Payment)
            .filter(
                Payment.booking_id == existing_booking.id,
                Payment.payment_type == "tuition",
                Payment.status.in_(["pending", "processing"]),
            )
            .order_by(Payment.created_at.desc())
            .first()
        )
        if pending_payment is not None:
            _sync_transaction_status_with_provider(db, pending_payment)
            db.refresh(existing_booking)
            cls = _get_class_or_404(db, class_id)
            if cls.current_participants >= cls.max_participants:
                raise HTTPException(status_code=409, detail=CLASS_FULL_DETAIL)
    if existing_booking and existing_booking.status in {"confirmed", "completed", "payment_pending"}:
        raise HTTPException(status_code=409, detail="Bạn đang có một giao dịch chưa hoàn tất với lớp này. Hãy mở lại link thanh toán hoặc thử lại sau 15 phút.")

    student_profile = _get_student_profile(db, student.id)
    _require_student_bank_account_for_registration(student_profile)

    tuition = calculate_student_tuition(cls.price, cls.max_participants)
    if existing_booking:
        booking = existing_booking
        booking.status = "payment_pending"
        booking.payment_status = "pending"
        booking.payment_method = PAYOS_PROVIDER
        booking.tuition_amount = tuition
        booking.escrow_status = "pending"
        booking.cancelled_at = None
        booking.cancel_reason = None
    else:
        booking = Booking(
            id=str(uuid.uuid4()),
            class_id=cls.id,
            student_id=student.id,
            status="payment_pending",
            payment_status="pending",
            payment_method=PAYOS_PROVIDER,
            tuition_amount=tuition,
            escrow_status="pending",
        )
    payment = Payment(
        id=str(uuid.uuid4()),
        booking_id=booking.id,
        class_id=cls.id,
        payer_user_id=student.id,
        payee_user_id=cls.teacher_id,
        payment_type="tuition",
        provider=PAYOS_PROVIDER,
        amount=tuition,
        status="pending",
        transaction_ref=_generate_transaction_ref("TUI"),
    )

    try:
        provider_result = create_provider_payment_url(
            provider=PAYOS_PROVIDER,
            transaction_ref=payment.transaction_ref,
            amount=tuition,
            order_info=f"Thanh toan hoc phi lop {cls.title}",
            extra_data={
                "class_id": cls.id,
                "booking_id": booking.id,
                "payment_type": "tuition",
                "buyer_name": student.full_name,
                "buyer_email": student.email,
                "buyer_phone": student.phone,
            },
        )
    except PaymentGatewayError as exc:
        _log_payment_failure(
            context="create_join_payment_request",
            payment=payment,
            cls=cls,
            booking=booking,
            reason=str(exc),
        )
        raise HTTPException(status_code=400, detail=str(exc)) from exc

    payment.redirect_url = provider_result.redirect_url
    payment.provider_order_id = provider_result.provider_order_id
    payment.provider_payload = provider_result.provider_payload
    booking.payment_reference = payment.transaction_ref

    db.add(booking)
    db.add(payment)
    try:
        db.commit()
    except IntegrityError as exc:
        # Hai request dang ky cung luc cua cung hoc vien: request sau dung lai
        db.rollback()
        raise HTTPException(
            status_code=409,
            detail="Bạn đang có một giao dịch chưa hoàn tất với lớp này. Hãy mở lại link thanh toán hoặc thử lại sau 15 phút.",
        ) from exc
    db.refresh(payment)
    db.refresh(booking)

    return _serialize_payment(payment, cls=cls, booking=booking, message="Thanh toan hoc phi, tien se duoc giu escrow")


@router.post("/callback", response_model=PaymentResponse)
def handle_payment_callback(
    body: PaymentCallbackRequest,
    db: Session = Depends(get_db),
):
    _require_mock_payment_routes_enabled()
    return _process_payment_result(
        db=db,
        transaction_ref=body.transaction_ref,
        is_success=body.status == "success",
        provider_transaction_id=body.provider_transaction_id,
        message=body.failure_reason,
    )


@router.get("/transactions/{transaction_ref}", response_model=PaymentTransactionStatusResponse)
def get_transaction_status(
    transaction_ref: str,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    payment = db.query(Payment).filter(Payment.transaction_ref == transaction_ref).first()
    if not payment:
        raise HTTPException(status_code=404, detail="Khong tim thay giao dich")

    user = _get_user_or_404(db, user_dict["uid"])
    _require_payment_access(user, payment)
    payment, cls, booking = _sync_transaction_status_with_provider(db, payment)
    return _serialize_transaction_status(payment, cls=cls, booking=booking)


@router.get("/mock/checkout/{transaction_ref}", response_class=HTMLResponse)
def mock_checkout_page(
    transaction_ref: str,
    provider: str,
    amount: int,
    orderInfo: str,
):
    _require_mock_payment_routes_enabled()
    safe_order_info = orderInfo.replace("<", "&lt;").replace(">", "&gt;")
    return f"""
<!doctype html>
<html lang="vi">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>Mock {provider.upper()} Checkout</title>
  <style>
    body {{ font-family: Arial, sans-serif; background: #f5f7fb; color: #172033; padding: 24px; }}
    .card {{ max-width: 560px; margin: 40px auto; background: white; border-radius: 16px; padding: 24px; box-shadow: 0 10px 40px rgba(19, 35, 72, 0.12); }}
    .badge {{ display: inline-block; padding: 6px 10px; border-radius: 999px; background: #e8efff; color: #1d4ed8; font-weight: 700; }}
    h1 {{ margin: 16px 0 12px; }}
    p {{ color: #4b5563; line-height: 1.6; }}
    .row {{ display: flex; justify-content: space-between; margin: 10px 0; }}
    .actions {{ display: flex; gap: 12px; margin-top: 24px; }}
    a {{ text-decoration: none; text-align: center; padding: 14px 18px; border-radius: 12px; font-weight: 700; flex: 1; }}
    .success {{ background: #111827; color: white; }}
    .fail {{ background: #fee2e2; color: #b91c1c; }}
  </style>
</head>
<body>
  <div class="card">
    <span class="badge">Mock {provider.upper()}</span>
    <h1>Gia lap cong thanh toan</h1>
    <p>Trang nay duoc dung de test end-to-end khi chua co sandbox credential hoac callback cong khai.</p>
    <div class="row"><strong>Transaction</strong><span>{transaction_ref}</span></div>
    <div class="row"><strong>So tien</strong><span>{amount} VND</span></div>
    <div class="row"><strong>Noi dung</strong><span>{safe_order_info}</span></div>
    <div class="actions">
      <a class="success" href="/payments/mock/complete/{transaction_ref}?status=success&provider={provider}">Thanh toan thanh cong</a>
      <a class="fail" href="/payments/mock/complete/{transaction_ref}?status=failed&provider={provider}">Thanh toan that bai</a>
    </div>
  </div>
</body>
</html>
"""


@router.get("/mock/complete/{transaction_ref}", response_class=HTMLResponse)
def mock_complete_payment(
    transaction_ref: str,
    provider: str,
    status: str,
    db: Session = Depends(get_db),
):
    _require_mock_payment_routes_enabled()
    result = verify_provider_callback(
        "mock",
        {
            "transaction_ref": transaction_ref,
            "status": status,
            "provider_transaction_id": f"{provider.upper()}-MOCK-{uuid.uuid4().hex[:10]}",
            "message": "Mock PSP completed",
        },
    )
    payment_result = _process_payment_result(
        db=db,
        transaction_ref=result.transaction_ref,
        is_success=result.is_success,
        provider_transaction_id=result.provider_transaction_id,
        message=result.message,
        raw_payload=result.raw_payload,
    )
    return _render_payment_status_page(
        title=payment_result.message or "Ket qua thanh toan",
        message="Ban co the quay lai app. Ung dung se tu dong poll va cap nhat trang thai.",
        transaction_ref=payment_result.transaction_ref,
        status=payment_result.status,
    )


@router.get("/providers/payos/return", response_class=HTMLResponse)
async def payos_return(
    request: Request,
    db: Session = Depends(get_db),
):
    provider_order_id = request.query_params.get("orderCode") or request.query_params.get("order_code")
    if not provider_order_id:
        raise HTTPException(status_code=400, detail="Thieu orderCode tu payOS")

    payment = _get_payment_by_reference_or_order_id(db, provider_order_id)
    if not payment:
        raise HTTPException(status_code=404, detail="Khong tim thay giao dich payOS")

    cls = _get_class_or_404(db, payment.class_id) if payment.class_id else None
    booking = db.query(Booking).filter(Booking.id == payment.booking_id).first() if payment.booking_id else None

    if payment.status in {"paid", "released", "refunded", "failed"}:
        current_status = _serialize_transaction_status(payment, cls=cls, booking=booking)
        return _render_payment_status_page(
            title=current_status.message or "Trang thai giao dich",
            message="Ban co the quay lai app. Ung dung se tiep tuc poll trang thai giao dich.",
            transaction_ref=current_status.transaction_ref,
            status=current_status.status,
            provider_order_id=payment.provider_order_id,
        )

    try:
        gateway_status = fetch_provider_payment_status("payos", provider_order_id)
    except PaymentGatewayError as exc:
        _log_payment_failure(
            context="payos_return_status_fetch",
            payment=payment,
            cls=cls,
            booking=booking,
            reason=str(exc),
        )
        raise HTTPException(status_code=400, detail=str(exc)) from exc

    if gateway_status.provider_status in {"PAID", "CANCELLED", "FAILED", "EXPIRED"}:
        payment_result = _process_payment_result(
            db=db,
            transaction_ref=gateway_status.transaction_ref,
            is_success=gateway_status.provider_status == "PAID",
            provider_transaction_id=gateway_status.provider_transaction_id,
            message=gateway_status.message,
            raw_payload=gateway_status.raw_payload,
        )
        return _render_payment_status_page(
            title=payment_result.message or "Ket qua thanh toan",
            message="Ban co the quay lai app. Ung dung se tu dong cap nhat trang thai moi nhat.",
            transaction_ref=payment_result.transaction_ref,
            status=payment_result.status,
            provider_order_id=payment.provider_order_id,
        )

    return _render_payment_status_page(
        title="Dang cho payOS xac nhan",
        message="Ban co the quay lai app. Backend dang cho webhook hoac trang thai cuoi tu payOS.",
        transaction_ref=payment.transaction_ref,
        status=payment.status,
        provider_order_id=payment.provider_order_id,
    )


@router.post("/providers/payos/webhook")
async def payos_webhook(
    request: Request,
    db: Session = Depends(get_db),
):
    raw_payload = await request.body()
    try:
        result = verify_provider_callback("payos", raw_payload)
    except PaymentGatewayError as exc:
        logger.error("Payment callback verification failed | provider=payos | reason=%s", str(exc))
        return {"code": "01", "desc": str(exc)}

    if not _get_payment_by_reference_or_order_id(db, result.transaction_ref):
        return {"code": "00", "desc": "Webhook hop le, khong co giao dich noi bo can xu ly"}

    try:
        _process_payment_result(
            db=db,
            transaction_ref=result.transaction_ref,
            is_success=result.is_success,
            provider_transaction_id=result.provider_transaction_id,
            message=result.message,
            raw_payload=result.raw_payload,
        )
    except HTTPException as exc:
        logger.error(
            "Payment webhook processing failed | provider=payos | transaction_ref=%s | status_code=%s | reason=%s",
            result.transaction_ref,
            exc.status_code,
            exc.detail,
        )
        return {"code": str(exc.status_code), "desc": exc.detail}

    return {"code": "00", "desc": "Success"}


@router.post("/providers/payos/confirm-webhook", response_model=ConfirmPayOSWebhookResponse)
def confirm_payos_webhook(
    body: ConfirmPayOSWebhookRequest,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    admin = _get_user_or_404(db, user_dict["uid"])
    _require_role(admin, {"admin"})

    webhook_url = body.webhook_url or default_provider_webhook_url("payos")
    try:
        confirmation = confirm_provider_webhook("payos", webhook_url)
    except PaymentGatewayError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc

    return ConfirmPayOSWebhookResponse(
        webhook_url=confirmation.webhook_url,
        account_name=confirmation.account_name,
        account_number=confirmation.account_number,
        name=confirmation.name,
        short_name=confirmation.short_name,
    )


@router.get("/providers/payos/payout-account/balance", response_model=PayOSPayoutBalanceResponse)
def get_payos_payout_balance(
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    admin = _get_user_or_404(db, user_dict["uid"])
    _require_role(admin, {"admin"})

    try:
        balance = fetch_provider_payout_balance(PAYOS_PROVIDER)
    except PaymentGatewayError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc

    return _serialize_payout_balance_response(
        account_number=balance.account_number,
        account_name=balance.account_name,
        currency=balance.currency,
        balance=balance.balance,
    )


@router.post("/classes/{class_id}/retry-payout")
def retry_class_payout(
    class_id: str,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    admin = _get_user_or_404(db, user_dict["uid"])
    _require_role(admin, {"admin"})

    now = _now()
    cls = _get_class_or_404(db, class_id, for_update=True)
    _ensure_class_ready_for_payout(cls, now=now)

    booking_rows = _held_booking_rows_for_class(db, cls.id)
    if not booking_rows:
        if cls.tutor_payout_status == "paid":
            return {
                "class_id": cls.id,
                "status": cls.tutor_payout_status,
                "amount": str(cls.tutor_payout_amount),
                "provider_order_id": None,
                "message": "Payout đã hoàn tất trước đó",
            }
        raise HTTPException(status_code=400, detail="Khong co escrow dang giu de retry payout")

    existing_payout = _active_payout_payment_for_class(db, cls.id)
    if existing_payout and existing_payout.status in {"pending", "processing"}:
        try:
            payout_result = _sync_existing_payout(
                db=db,
                cls=cls,
                payout_payment=existing_payout,
                processed_at=now,
            )
        except PaymentGatewayError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
        db.commit()
        return {
            "class_id": cls.id,
            "status": cls.tutor_payout_status,
            "amount": str(cls.tutor_payout_amount),
            "provider_order_id": existing_payout.provider_order_id,
            "provider_status": payout_result.provider_status,
            "message": "Da dong bo lai trang thai payout dang xu ly",
        }

    if existing_payout and existing_payout.status == "released":
        db.commit()
        return {
            "class_id": cls.id,
            "status": cls.tutor_payout_status,
            "amount": str(cls.tutor_payout_amount),
            "provider_order_id": existing_payout.provider_order_id,
            "message": "Payout đã hoàn tất trước đó",
        }

    cls.tutor_payout_status = "pending"
    try:
        payout_payment = _create_payout_attempt(
            db=db,
            cls=cls,
            booking_rows=booking_rows,
            processed_at=now,
        )
    except PaymentGatewayError as exc:
        cls.tutor_payout_status = "failed"
        db.commit()
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    db.commit()

    return {
        "class_id": cls.id,
        "status": cls.tutor_payout_status,
        "amount": str(cls.tutor_payout_amount),
        "provider_order_id": payout_payment.provider_order_id,
        "message": "Da tao lai lenh payout qua payOS",
    }


@router.post("/classes/{class_id}/retry-creation-fee-refund")
def retry_creation_fee_refund(
    class_id: str,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    admin = _get_user_or_404(db, user_dict["uid"])
    _require_role(admin, {"admin"})

    now = _now()
    cls = _get_class_or_404(db, class_id, for_update=True)
    now = _now()
    if cls.status != "cancelled":
        raise HTTPException(status_code=400, detail="Chi co the retry hoan phi tao lop cho lop da bi huy")
    if not _is_creation_fee_refund_eligible_cancellation_reason(cls.cancellation_reason):
        raise HTTPException(
            status_code=400,
            detail=(
                "Chi ho tro retry hoan phi tao lop cho lop bi huy do khong du hoc vien "
                "hoac khong co hoc vien dang ky"
            ),
        )
    if Decimal(cls.creation_fee_amount) <= 0:
        raise HTTPException(status_code=400, detail="Lop hoc nay khong co phi tao lop de hoan")

    existing_refund = _active_creation_fee_refund_payout_for_class(db, cls.id)
    if existing_refund and existing_refund.status in {"pending", "processing"}:
        try:
            payout_result = _sync_existing_creation_fee_refund_payout(
                db=db,
                cls=cls,
                refund_payment=existing_refund,
                processed_at=now,
            )
        except PaymentGatewayError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
        db.commit()
        return {
            "class_id": cls.id,
            "status": cls.creation_payment_status,
            "amount": str(cls.creation_fee_amount),
            "provider_order_id": existing_refund.provider_order_id,
            "provider_status": payout_result.provider_status,
            "message": "Da dong bo lai trang thai hoan phi tao lop dang xu ly",
        }

    if existing_refund and existing_refund.status == "released":
        db.commit()
        return {
            "class_id": cls.id,
            "status": cls.creation_payment_status,
            "amount": str(cls.creation_fee_amount),
            "provider_order_id": existing_refund.provider_order_id,
            "message": "Hoan phi tao lop da hoan tat truoc do",
        }

    try:
        refund_payment = _create_creation_fee_refund_payout_attempt(
            db=db,
            cls=cls,
            processed_at=now,
        )
    except PaymentGatewayError as exc:
        cls.creation_payment_status = "refund_failed"
        db.commit()
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    db.commit()

    return {
        "class_id": cls.id,
        "status": cls.creation_payment_status,
        "amount": str(cls.creation_fee_amount),
        "provider_order_id": refund_payment.provider_order_id,
        "message": "Da tao lai lenh chuyen khoan hoan phi tao lop qua payOS",
    }


@router.post("/bookings/{booking_id}/retry-refund")
def retry_student_refund_payout(
    booking_id: str,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    admin = _get_user_or_404(db, user_dict["uid"])
    _require_role(admin, {"admin"})

    now = _now()
    cls, booking = _lock_class_then_booking(db, booking_id)
    if not booking or not cls:
        raise HTTPException(status_code=404, detail="Khong tim thay booking")

    refund_reason = booking.cancel_reason or cls.cancellation_reason or "Lop hoc bi huy"
    if booking.status != "refunded" or booking.escrow_status != "refunded":
        raise HTTPException(
            status_code=400,
            detail="Chi co the retry hoan tien cho booking da duoc danh dau hoan tien",
        )

    refund_payment = _latest_refund_payment_for_booking(db, booking.id)
    if not refund_payment:
        tuition_payment = (
            db.query(Payment)
            .filter(
                Payment.booking_id == booking.id,
                Payment.payment_type == "tuition",
            )
            .order_by(Payment.created_at.desc())
            .first()
        )
        if not tuition_payment:
            raise HTTPException(status_code=400, detail="Khong tim thay giao dich hoc phi goc de retry hoan tien")
        refund_payment = _create_refund_payment(
            db,
            payer_user_id=tuition_payment.payer_user_id,
            payee_user_id=booking.student_id,
            class_id=booking.class_id,
            booking_id=booking.id,
            amount=Decimal(tuition_payment.amount),
            provider=tuition_payment.provider,
            reason=refund_reason,
        )
        db.flush()
        db.refresh(refund_payment)  # lay created_at (server_default) de loc lenh hoan

    released_refund = _released_student_refund_payout_for_booking(
        db, booking.id, since=refund_payment.created_at
    )
    if released_refund:
        db.commit()
        return {
            "booking_id": booking.id,
            "class_id": cls.id,
            "status": released_refund.status,
            "amount": str(refund_payment.amount),
            "provider_order_id": released_refund.provider_order_id,
            "message": "Hoan tien hoc vien da hoan tat truoc do",
        }

    existing_refund = _latest_student_refund_payout_for_booking(db, booking.id)
    if existing_refund and existing_refund.status in {"pending", "processing"}:
        try:
            payout_result = _sync_existing_student_refund_payout(
                db=db,
                cls=cls,
                booking=booking,
                payout_payment=existing_refund,
                processed_at=now,
            )
        except PaymentGatewayError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
        db.commit()
        return {
            "booking_id": booking.id,
            "class_id": cls.id,
            "status": existing_refund.status,
            "amount": str(refund_payment.amount),
            "provider_order_id": existing_refund.provider_order_id,
            "provider_status": payout_result.provider_status,
            "message": "Da dong bo lai trang thai lenh hoan tien hoc vien dang xu ly",
        }

    try:
        payout_payment = _start_student_refund_payout(
            db=db,
            cls=cls,
            booking=booking,
            refund_payment=refund_payment,
            refund_reason=refund_reason,
            processed_at=now,
        )
    except PaymentGatewayError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    db.commit()

    message = "Da tao lai lenh chuyen khoan hoan tien cho hoc vien qua payOS"
    if payout_payment.status == "failed":
        message = payout_payment.failure_reason or "payOS tra ve that bai cho lenh hoan tien hoc vien"

    return {
        "booking_id": booking.id,
        "class_id": cls.id,
        "status": payout_payment.status,
        "amount": str(refund_payment.amount),
        "provider_order_id": payout_payment.provider_order_id,
        "message": message,
    }


@router.post("/classes/{class_id}/cancel", response_model=PaymentSummaryResponse)
def cancel_class_by_tutor(
    class_id: str,
    body: CancelClassRequest,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    tutor = _get_user_or_404(db, user_dict["uid"])
    _require_role(tutor, {"teacher"})
    cls = _get_class_or_404(db, class_id, for_update=True)
    now = _now()

    if cls.teacher_id != tutor.id:
        raise HTTPException(status_code=403, detail="Ban khong so huu lop hoc nay")
    if cls.status == "cancelled":
        return _build_class_payment_summary(db, class_id)
    if cls.status != "scheduled":
        raise HTTPException(status_code=400, detail="Chi co the huy buoi hoc dang scheduled")
    if cls.start_time <= now:
        raise HTTPException(status_code=400, detail="Khong the huy buoi hoc da bat dau")

    cls.status = "cancelled"
    cls.cancelled_at = now
    default_tutor_cancel_reason = "Tutor chu dong huy lop"
    cls.cancellation_reason = (body.reason or "").strip() or default_tutor_cancel_reason

    booking_rows = (
        db.query(Booking, Payment)
        .join(Payment, Payment.booking_id == Booking.id)
        .filter(Booking.class_id == class_id, Payment.payment_type == "tuition", Payment.status == "paid")
        .all()
    )
    student_user_ids = list({booking.student_id for booking, _ in booking_rows})
    for booking, payment in booking_rows:
        _refund_booking(db, booking, payment, cls.cancellation_reason, cls=cls)

    cls.current_participants = 0
    cls.tutor_payout_status = "withheld"
    cls.tutor_payout_amount = Decimal("0")
    notify_class_cancelled(
        db,
        cls=cls,
        student_user_ids=student_user_ids,
        reason=cls.cancellation_reason,
        cancelled_by="teacher",
    )
    db.commit()

    return _build_class_payment_summary(db, class_id)


def _complaint_block_reason(
    db: Session,
    cls: Class,
    booking: Booking,
    *,
    enforce_window: bool,
    now: datetime,
) -> Optional[str]:
    """Ly do khong mo duoc khieu nai (None = mo duoc). Dung chung cho kiem tra va hien thi."""
    if booking.complaint_status == "open":
        return "Bạn đã gửi khiếu nại cho buổi học này, EConnect đang xử lý."
    if booking.complaint_status in {"resolved_valid", "resolved_rejected"}:
        return "Khiếu nại của buổi học này đã được xử lý. Mỗi buổi học chỉ khiếu nại một lần."
    if booking.escrow_status != "held":
        return "Buổi học này không còn khoản thanh toán đang giữ để khiếu nại."
    if cls.status not in {"scheduled", "completed"}:
        return "Buổi học đã bị hủy, học phí được hoàn tự động."
    if enforce_window:
        if now < cls.start_time:
            return "Bạn chỉ có thể khiếu nại khi buổi học đã bắt đầu."
        if now > cls.end_time + COMPLAINT_WINDOW:
            return "Đã quá 2 giờ sau khi buổi học kết thúc, không thể gửi khiếu nại."
    payout = _active_payout_payment_for_class(db, cls.id)
    if payout and payout.status in {"pending", "processing", "released"}:
        return "Lớp đã được chi trả cho gia sư."
    return None


def _open_complaint(
    db: Session,
    cls: Class,
    booking: Booking,
    *,
    reason: str,
    opened_by: str,
) -> None:
    now = _now()
    block = _complaint_block_reason(db, cls, booking, enforce_window=opened_by == "student", now=now)
    if block:
        raise HTTPException(status_code=409 if booking.complaint_status != "none" else 400, detail=block)

    booking.complaint_status = "open"
    booking.complaint_reason = reason
    booking.complaint_opened_at = now
    booking.complaint_opened_by = opened_by
    booking.complaint_resolution_note = None
    booking.complaint_resolved_at = None
    booking.escrow_status = "disputed"
    cls.has_active_dispute = True
    cls.tutor_payout_status = "on_hold"
    cls.complaint_deadline = cls.end_time + COMPLAINT_WINDOW

    payment = db.query(Payment).filter(Payment.booking_id == booking.id, Payment.payment_type == "tuition").first()
    if payment and payment.status == "paid":
        payment.status = "disputed"

    notify_dispute_opened(
        db, cls=cls, booking_id=booking.id, recipient_user_id=cls.teacher_id,
        recipient_role="teacher", opened_by=opened_by,
    )
    notify_dispute_opened(
        db, cls=cls, booking_id=booking.id, recipient_user_id=booking.student_id,
        recipient_role="student", opened_by=opened_by,
    )
    for (admin_id,) in db.query(User.id).filter(User.role == "admin").all():
        notify_dispute_opened(
            db, cls=cls, booking_id=booking.id, recipient_user_id=admin_id,
            recipient_role="admin", opened_by=opened_by,
        )


def _student_complaint_status(
    db: Session,
    cls: Class,
    booking: Optional[Booking],
) -> StudentComplaintStatusResponse:
    deadline = cls.end_time + COMPLAINT_WINDOW
    if booking is None or booking.payment_status not in {"paid", "refunded"}:
        return StudentComplaintStatusResponse(
            class_id=cls.id,
            deadline=deadline,
            unavailable_reason="Bạn cần đăng ký và thanh toán buổi học này trước khi khiếu nại.",
            hotline=ECONNECT_HOTLINE,
        )
    block = _complaint_block_reason(db, cls, booking, enforce_window=True, now=_now())
    return StudentComplaintStatusResponse(
        class_id=cls.id,
        booking_id=booking.id,
        status=booking.complaint_status or "none",
        can_complain=block is None,
        reason=booking.complaint_reason,
        opened_at=booking.complaint_opened_at,
        opened_by=booking.complaint_opened_by,
        resolution_note=booking.complaint_resolution_note,
        resolved_at=booking.complaint_resolved_at,
        deadline=deadline,
        unavailable_reason=block,
        hotline=ECONNECT_HOTLINE,
    )


@router.post("/bookings/{booking_id}/cancel", response_model=StudentClassBookingStatusResponse)
def cancel_my_booking(
    booking_id: str,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    """Hoc vien tu huy dang ky truoc gio hoc it nhat 12 gio, hoan 100% hoc phi (BR-18)."""
    student = _get_user_or_404(db, user_dict["uid"])
    _require_role(student, {"student"})

    # Thu tu khoa giong xac nhan thanh toan: payment -> class -> booking.
    tuition_payment = (
        db.query(Payment)
        .filter(
            Payment.booking_id == booking_id,
            Payment.payment_type == "tuition",
            Payment.status == "paid",
        )
        .with_for_update()
        .populate_existing()
        .first()
    )
    cls, booking = _lock_class_then_booking(db, booking_id)
    if not booking or not cls or booking.student_id != student.id:
        raise HTTPException(status_code=404, detail="Không tìm thấy đăng ký")

    block = self_cancel_block_reason(cls, booking, _now())
    if block:
        raise HTTPException(status_code=400, detail=block)
    if tuition_payment is None:
        raise HTTPException(status_code=400, detail="Không tìm thấy giao dịch học phí để hoàn tiền")

    _refund_booking(db, booking, tuition_payment, SELF_CANCEL_REASON, cls=cls)
    db.flush()
    notify_booking_cancelled_by_student(db, cls=cls, booking_id=booking.id)
    db.commit()
    return build_student_booking_status(db, cls=cls, student_id=student.id)


@router.get("/classes/{class_id}/my-complaint", response_model=StudentComplaintStatusResponse)
def get_my_complaint(
    class_id: str,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    student = _get_user_or_404(db, user_dict["uid"])
    _require_role(student, {"student"})
    cls = _get_class_or_404(db, class_id)
    booking = (
        db.query(Booking)
        .filter(Booking.class_id == cls.id, Booking.student_id == student.id)
        .first()
    )
    return _student_complaint_status(db, cls, booking)


@router.post("/bookings/{booking_id}/complaints", response_model=StudentComplaintStatusResponse)
def create_complaint(
    booking_id: str,
    body: ComplaintRequest,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    student = _get_user_or_404(db, user_dict["uid"])
    _require_role(student, {"student"})

    cls, booking = _lock_class_then_booking(db, booking_id)
    if not booking or not cls:
        raise HTTPException(status_code=404, detail="Khong tim thay booking")
    if booking.student_id != student.id:
        raise HTTPException(status_code=403, detail="Ban khong the khieu nai booking nay")

    _open_complaint(db, cls, booking, reason=body.reason, opened_by="student")
    db.commit()
    return _student_complaint_status(db, cls, booking)


@router.post("/admin/bookings/{booking_id}/complaints", response_model=PaymentSummaryResponse)
def admin_open_complaint(
    booking_id: str,
    body: ComplaintRequest,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    """Admin ghi nhan khieu nai thay hoc vien (vd. hoc vien goi hotline).

    Khong ap han 2 gio, nhung chi mo duoc khi tien con dang giu (chua chi cho gia su).
    """
    admin = _get_user_or_404(db, user_dict["uid"])
    _require_role(admin, {"admin"})

    cls, booking = _lock_class_then_booking(db, booking_id)
    if not booking or not cls:
        raise HTTPException(status_code=404, detail="Khong tim thay booking")

    _open_complaint(db, cls, booking, reason=body.reason, opened_by="admin")
    db.commit()
    return _build_class_payment_summary(db, cls.id)


@router.get("/admin/complaints", response_model=list[AdminComplaintItem])
def list_complaints(
    status: str = Query(default="open", pattern="^(open|resolved_valid|resolved_rejected|all)$"),
    limit: int = Query(default=50, ge=1, le=200),
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    admin = _get_user_or_404(db, user_dict["uid"])
    _require_role(admin, {"admin"})

    query = (
        db.query(Booking, Class, User)
        .join(Class, Class.id == Booking.class_id)
        .join(User, User.id == Booking.student_id)
    )
    if status == "all":
        query = query.filter(Booking.complaint_status != "none")
    else:
        query = query.filter(Booking.complaint_status == status)
    rows = query.order_by(Booking.complaint_opened_at.asc()).limit(limit).all()
    return [
        AdminComplaintItem(
            booking_id=booking.id,
            class_id=cls.id,
            class_code=_build_class_code(cls),
            class_title=cls.title,
            teacher_id=cls.teacher_id,
            student_id=booking.student_id,
            student_name=student.full_name,
            student_email=student.email,
            tuition_amount=booking.tuition_amount,
            status=booking.complaint_status,
            reason=booking.complaint_reason,
            opened_at=booking.complaint_opened_at,
            opened_by=booking.complaint_opened_by,
            resolution_note=booking.complaint_resolution_note,
            resolved_at=booking.complaint_resolved_at,
            class_end_time=cls.end_time,
        )
        for booking, cls, student in rows
    ]


_ISSUE_KIND_BY_PAYMENT_TYPE = {
    "payout": "tutor_payout",
    STUDENT_REFUND_PAYOUT_PAYMENT_TYPE: "student_refund",
    CREATION_FEE_REFUND_PAYOUT_PAYMENT_TYPE: "creation_fee_refund",
}


@router.get("/admin/payment-issues", response_model=list[AdminPaymentIssueItem])
def list_admin_payment_issues(
    limit: int = Query(default=100, ge=1, le=500),
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    """Lenh chi tra gia su / hoan tien that bai ma chua co lan thu lai thanh cong."""
    admin = _get_user_or_404(db, user_dict["uid"])
    _require_role(admin, {"admin"})

    failed = (
        db.query(Payment)
        .filter(
            Payment.payment_type.in_(list(_ISSUE_KIND_BY_PAYMENT_TYPE)),
            Payment.status == "failed",
        )
        .order_by(Payment.created_at.desc())
        .limit(limit)
        .all()
    )
    items: list[AdminPaymentIssueItem] = []
    seen: set[tuple[str, str]] = set()
    for payment in failed:
        target = payment.booking_id or payment.class_id
        key = (payment.payment_type, target)
        if key in seen or not payment.class_id:
            continue
        seen.add(key)
        newer = db.query(Payment.id).filter(
            Payment.payment_type == payment.payment_type,
            Payment.created_at > payment.created_at,
            Payment.status != "failed",
        )
        newer = (
            newer.filter(Payment.booking_id == payment.booking_id)
            if payment.booking_id
            else newer.filter(Payment.class_id == payment.class_id)
        )
        if newer.first():
            continue
        cls = db.get(Class, payment.class_id)
        payee = db.get(User, payment.payee_user_id) if payment.payee_user_id else None
        if cls is None:
            continue
        items.append(
            AdminPaymentIssueItem(
                kind=_ISSUE_KIND_BY_PAYMENT_TYPE[payment.payment_type],
                class_id=cls.id,
                class_code=_build_class_code(cls),
                class_title=cls.title,
                booking_id=payment.booking_id,
                user_id=payment.payee_user_id or cls.teacher_id,
                user_name=payee.full_name if payee else None,
                amount=payment.amount,
                reason=payment.failure_reason,
                failed_at=payment.updated_at or payment.created_at,
            )
        )

    # Chi tra loi truoc khi tao duoc lenh (vd. gia su thieu tai khoan ngan hang)
    flagged = {item.class_id for item in items if item.kind == "tutor_payout"}
    for cls in db.query(Class).filter(Class.tutor_payout_status == "failed").limit(limit).all():
        if cls.id in flagged:
            continue
        teacher = db.get(User, cls.teacher_id)
        items.append(
            AdminPaymentIssueItem(
                kind="tutor_payout",
                class_id=cls.id,
                class_code=_build_class_code(cls),
                class_title=cls.title,
                user_id=cls.teacher_id,
                user_name=teacher.full_name if teacher else None,
                amount=cls.tutor_payout_amount or Decimal("0"),
                reason="Chưa tạo được lệnh chi trả",
                failed_at=cls.updated_at,
            )
        )

    # Hoan phi tao lop loi truoc khi tao duoc lenh (vd. gia su thieu tai khoan ngan hang)
    flagged_fee = {item.class_id for item in items if item.kind == "creation_fee_refund"}
    for cls in (
        db.query(Class).filter(Class.creation_payment_status == "refund_failed").limit(limit).all()
    ):
        if cls.id in flagged_fee:
            continue
        teacher = db.get(User, cls.teacher_id)
        items.append(
            AdminPaymentIssueItem(
                kind="creation_fee_refund",
                class_id=cls.id,
                class_code=_build_class_code(cls),
                class_title=cls.title,
                user_id=cls.teacher_id,
                user_name=teacher.full_name if teacher else None,
                amount=cls.creation_fee_amount or Decimal("0"),
                reason="Chưa tạo được lệnh hoàn phí tạo lớp (kiểm tra tài khoản ngân hàng của gia sư)",
                failed_at=cls.updated_at,
            )
        )
    return items


@router.post("/complaints/resolve", response_model=PaymentSummaryResponse)
def resolve_complaint(
    body: ResolveComplaintRequest,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    admin = _get_user_or_404(db, user_dict["uid"])
    _require_role(admin, {"admin"})

    cls, booking = _lock_class_then_booking(db, body.booking_id)
    if not booking or not cls:
        raise HTTPException(status_code=404, detail="Khong tim thay booking")
    if booking.complaint_status != "open":
        raise HTTPException(status_code=400, detail="Booking nay khong co khieu nai dang mo")

    payment = db.query(Payment).filter(Payment.booking_id == booking.id, Payment.payment_type == "tuition").first()

    booking.complaint_resolution_note = (body.note or "").strip() or None
    booking.complaint_resolved_at = _now()
    if body.is_valid:
        booking.complaint_status = "resolved_valid"
        if payment:
            _refund_booking(
                db,
                booking,
                payment,
                body.note or "Admin xac nhan khieu nai hop le",
                cls=cls,
            )
    else:
        booking.complaint_status = "resolved_rejected"
        booking.escrow_status = "held"
        if payment and payment.status == "disputed":
            payment.status = "paid"

    open_disputes = _count_open_disputes(db, cls.id)
    cls.has_active_dispute = open_disputes > 0
    if open_disputes == 0 and cls.tutor_payout_status == "on_hold":
        # Khieu nai hop le chi hoan tien booking do; hoc phi con giu cua cac hoc
        # vien khac van chi cho gia su. Khong con gi de chi -> withheld.
        cls.tutor_payout_status = "pending" if _held_booking_rows_for_class(db, cls.id) else "withheld"

    _sync_class_participants(db, cls.id)
    resolution_note = booking.complaint_resolution_note
    notify_dispute_resolved(
        db,
        cls=cls,
        recipient_user_id=booking.student_id,
        recipient_role="student",
        is_valid=body.is_valid,
        note=resolution_note,
    )
    notify_dispute_resolved(
        db,
        cls=cls,
        recipient_user_id=cls.teacher_id,
        recipient_role="teacher",
        is_valid=body.is_valid,
        note=resolution_note,
    )
    db.commit()
    return _build_class_payment_summary(db, cls.id)


def _active_payout_payment_for_class(db: Session, class_id: str) -> Optional[Payment]:
    db.flush()  # autoflush tat: doc ca thay doi chua ghi trong giao dich nay
    return (
        db.query(Payment)
        .filter(
            Payment.class_id == class_id,
            Payment.payment_type == "payout",
            Payment.provider == PAYOS_PROVIDER,
            Payment.status.in_(["pending", "processing", "released"]),
        )
        .order_by(Payment.created_at.desc())
        .first()
    )


def _processing_payout_rows(db: Session) -> list[tuple[Payment, Class]]:
    return (
        db.query(Payment, Class)
        .join(Class, Class.id == Payment.class_id)
        .filter(
            Payment.payment_type == "payout",
            Payment.provider == PAYOS_PROVIDER,
            Payment.status.in_(["pending", "processing"]),
        )
        .all()
    )


def _held_booking_rows_for_class(db: Session, class_id: str) -> list[tuple[Booking, Payment]]:
    db.flush()  # autoflush tat: doc ca thay doi chua ghi trong giao dich nay
    return (
        db.query(Booking, Payment)
        .join(
            Payment,
            and_(
                Payment.booking_id == Booking.id,
                Payment.transaction_ref == Booking.payment_reference,
            ),
        )
        .filter(
            Booking.class_id == class_id,
            Booking.status.in_(["confirmed", "completed"]),
            Booking.payment_status == "paid",
            Booking.escrow_status == "held",
            Payment.payment_type == "tuition",
            Payment.status == "paid",
        )
        .all()
    )


def _record_failed_payout_attempt(
    db: Session,
    *,
    exc: PaymentGatewayError,
    payment_type: str,
    cls: Class,
    amount: Decimal,
    transaction_ref: str,
    reference_id: str,
) -> None:
    """Luu lan chi gia su/hoan phi tao lop bi loi de lan thu lai chon dung ma payOS."""
    db.add(
        Payment(
            id=str(uuid.uuid4()),
            class_id=cls.id,
            payer_user_id=cls.teacher_id,
            payee_user_id=cls.teacher_id,
            booking_id=None,
            payment_type=payment_type,
            provider=PAYOS_PROVIDER,
            amount=amount,
            status="failed",
            transaction_ref=transaction_ref,
            provider_reference_id=reference_id,
            provider_outcome_unknown=exc.outcome_unknown,
            failure_reason=str(exc),
        )
    )


def _build_payout_payment(
    *,
    cls: Class,
    transaction_ref: str,
    amount: Decimal,
    payout_result: ProviderPayoutResult,
    processed_at: datetime,
) -> Payment:
    payout_payment = Payment(
        id=str(uuid.uuid4()),
        class_id=cls.id,
        payer_user_id=cls.teacher_id,
        payee_user_id=cls.teacher_id,
        booking_id=None,
        payment_type="payout",
        provider=PAYOS_PROVIDER,
        amount=amount,
        status=payout_result.local_status,
        transaction_ref=transaction_ref,
        provider_order_id=payout_result.provider_order_id,
        provider_payload=payout_result.raw_payload,
        failure_reason=payout_result.message if payout_result.local_status == "failed" else None,
    )
    if payout_result.local_status == "released":
        payout_payment.released_at = processed_at
    return payout_payment


def _refresh_teacher_session_count(db: Session, teacher_id: str) -> None:
    """total_sessions = so lop da hoan thanh co hoc vien (hien thi "N buoi day")."""
    db.flush()
    count = (
        db.query(func.count(Class.id))
        .filter(
            Class.teacher_id == teacher_id,
            Class.status == "completed",
            Class.current_participants > 0,
        )
        .scalar()
    ) or 0
    teacher_profile = (
        db.query(TeacherProfile).filter(TeacherProfile.user_id == teacher_id).first()
    )
    if teacher_profile:
        teacher_profile.total_sessions = int(count)


def _apply_class_payout_state(
    *,
    cls: Class,
    booking_rows: list[tuple[Booking, Payment]],
    payout_payment: Payment,
    payout_result: ProviderPayoutResult,
    processed_at: datetime,
) -> None:
    cls.status = "completed"
    cls.complaint_deadline = cls.end_time + timedelta(hours=2)
    cls.tutor_payout_amount = Decimal(payout_payment.amount)

    if payout_result.local_status == "released":
        released_amount = _mark_bookings_released(booking_rows, released_at=processed_at)
        cls.tutor_payout_status = "paid"
        cls.tutor_payout_amount = released_amount
        cls.tutor_paid_at = processed_at
        payout_payment.released_at = processed_at
        payout_payment.failure_reason = None
    elif payout_result.local_status == "failed":
        cls.tutor_payout_status = "failed"
        cls.tutor_paid_at = None
        payout_payment.failure_reason = payout_result.message
    else:
        cls.tutor_payout_status = "processing"
        cls.tutor_paid_at = None
        payout_payment.failure_reason = None


def _create_payout_attempt(
    *,
    db: Session,
    cls: Class,
    booking_rows: list[tuple[Booking, Payment]],
    processed_at: datetime,
) -> Payment:
    teacher_profile = _get_teacher_profile_or_404(db, cls.teacher_id)
    bank_bin, bank_account_number = _require_teacher_payout_destination(teacher_profile)
    payout_amount = sum((Decimal(payment.amount) for _, payment in booking_rows), Decimal("0"))
    transaction_ref = _generate_transaction_ref("OUT")
    reference_id = _payout_reference_id(
        db, payment_type="payout", subject_id=cls.id, class_id=cls.id
    )

    try:
        payout_result = create_provider_payout(
            provider=PAYOS_PROVIDER,
            reference_id=reference_id,
            amount=payout_amount,
            description=_build_payout_description(cls),
            to_bin=bank_bin,
            to_account_number=bank_account_number,
        )
    except PaymentGatewayError as exc:
        _record_failed_payout_attempt(
            db,
            exc=exc,
            payment_type="payout",
            cls=cls,
            amount=payout_amount,
            transaction_ref=transaction_ref,
            reference_id=reference_id,
        )
        raise

    payout_payment = _build_payout_payment(
        cls=cls,
        transaction_ref=transaction_ref,
        amount=payout_amount,
        payout_result=payout_result,
        processed_at=processed_at,
    )
    payout_payment.provider_reference_id = reference_id
    _apply_class_payout_state(
        cls=cls,
        booking_rows=booking_rows,
        payout_payment=payout_payment,
        payout_result=payout_result,
        processed_at=processed_at,
    )
    _refresh_teacher_session_count(db, cls.teacher_id)
    if payout_result.local_status == "failed":
        _log_payout_failure(
            kind="tutor_payout",
            cls=cls,
            payment=payout_payment,
            amount=payout_amount,
            reason=payout_result.message or "Unknown tutor payout failure",
        )
    db.add(payout_payment)
    notify_tutor_payout_updated(
        db,
        cls=cls,
        amount=payout_amount,
        payout_status=cls.tutor_payout_status,
        transaction_ref=transaction_ref,
        provider_order_id=payout_result.provider_order_id,
        message=payout_result.message,
    )
    return payout_payment


def _sync_existing_payout(
    *,
    db: Session,
    cls: Class,
    payout_payment: Payment,
    processed_at: datetime,
) -> ProviderPayoutResult:
    if not payout_payment.provider_order_id:
        raise PaymentGatewayError("Lenh chi payOS khong co provider_order_id de dong bo")

    previous_status = payout_payment.status
    payout_result = fetch_provider_payout_status(PAYOS_PROVIDER, payout_payment.provider_order_id)
    payout_payment.provider_payload = payout_result.raw_payload
    payout_payment.failure_reason = payout_result.message if payout_result.local_status == "failed" else None
    payout_payment.status = payout_result.local_status

    if payout_result.local_status == "released":
        booking_rows = _held_booking_rows_for_class(db, cls.id)
        _apply_class_payout_state(
            cls=cls,
            booking_rows=booking_rows,
            payout_payment=payout_payment,
            payout_result=payout_result,
            processed_at=processed_at,
        )
    elif payout_result.local_status == "failed":
        cls.tutor_payout_status = "failed"
        cls.tutor_payout_amount = Decimal(payout_payment.amount)
        cls.tutor_paid_at = None
    else:
        cls.tutor_payout_status = "processing"
        cls.tutor_payout_amount = Decimal(payout_payment.amount)
        cls.tutor_paid_at = None

    if payout_result.local_status != previous_status:
        if payout_result.local_status == "failed":
            _log_payout_failure(
                kind="tutor_payout_sync",
                cls=cls,
                payment=payout_payment,
                amount=Decimal(payout_payment.amount),
                reason=payout_result.message or "Unknown tutor payout sync failure",
            )
        notify_tutor_payout_updated(
            db,
            cls=cls,
            amount=Decimal(payout_payment.amount),
            payout_status=cls.tutor_payout_status,
            transaction_ref=payout_payment.transaction_ref,
            provider_order_id=payout_payment.provider_order_id,
            message=payout_result.message,
        )

    return payout_result


def _processing_student_refund_payout_rows(db: Session) -> list[tuple[Payment, Class, Booking]]:
    return (
        db.query(Payment, Class, Booking)
        .join(Class, Class.id == Payment.class_id)
        .join(Booking, Booking.id == Payment.booking_id)
        .filter(
            Payment.payment_type == STUDENT_REFUND_PAYOUT_PAYMENT_TYPE,
            Payment.provider == PAYOS_PROVIDER,
            Payment.status.in_(["pending", "processing"]),
        )
        .all()
    )


def _sync_existing_student_refund_payout(
    *,
    db: Session,
    cls: Class,
    booking: Booking,
    payout_payment: Payment,
    processed_at: datetime,
) -> ProviderPayoutResult:
    if not payout_payment.provider_order_id:
        raise PaymentGatewayError("Lenh chi hoan tien hoc vien khong co provider_order_id de dong bo")

    previous_status = payout_payment.status
    payout_result = fetch_provider_payout_status(PAYOS_PROVIDER, payout_payment.provider_order_id)
    payout_payment.provider_payload = payout_result.raw_payload
    payout_payment.failure_reason = payout_result.message if payout_result.local_status == "failed" else None
    payout_payment.status = payout_result.local_status
    if payout_result.local_status == "released":
        payout_payment.released_at = processed_at

    if payout_result.local_status != previous_status:
        if payout_result.local_status == "failed":
            _log_payout_failure(
                kind="student_refund_sync",
                cls=cls,
                booking=booking,
                payment=payout_payment,
                amount=Decimal(payout_payment.amount),
                reason=payout_result.message or "Unknown student refund payout sync failure",
            )
        notify_refund_issued(
            db,
            cls=cls,
            student_user_id=booking.student_id,
            amount=Decimal(payout_payment.amount),
            reason=booking.cancel_reason or "Lop hoc bi huy",
            booking_id=booking.id,
            refund_status=payout_payment.status,
            transaction_ref=payout_payment.transaction_ref,
            provider_order_id=payout_payment.provider_order_id,
            message=payout_result.message,
        )

    return payout_result


def _active_creation_fee_refund_payout_for_class(
    db: Session,
    class_id: str,
) -> Optional[Payment]:
    return (
        db.query(Payment)
        .filter(
            Payment.class_id == class_id,
            Payment.payment_type == CREATION_FEE_REFUND_PAYOUT_PAYMENT_TYPE,
            Payment.provider == PAYOS_PROVIDER,
            Payment.status.in_(["pending", "processing", "released"]),
        )
        .order_by(Payment.created_at.desc())
        .first()
    )


def _processing_creation_fee_refund_payout_rows(db: Session) -> list[tuple[Payment, Class]]:
    return (
        db.query(Payment, Class)
        .join(Class, Class.id == Payment.class_id)
        .filter(
            Payment.payment_type == CREATION_FEE_REFUND_PAYOUT_PAYMENT_TYPE,
            Payment.provider == PAYOS_PROVIDER,
            Payment.status.in_(["pending", "processing"]),
        )
        .all()
    )


def _build_creation_fee_refund_description(cls: Class) -> str:
    return f"Refund {_build_class_code(cls)}"[:25]


def _auto_cancel_empty_finished_class(
    *,
    db: Session,
    cls: Class,
    processed_at: datetime,
    reason: str,
) -> None:
    cls.status = "cancelled"
    cls.cancelled_at = processed_at
    cls.cancellation_reason = reason
    cls.current_participants = 0
    cls.tutor_payout_status = "withheld"
    cls.tutor_payout_amount = Decimal("0")
    cls.tutor_paid_at = None

    if cls.creation_payment_status == "paid":
        try:
            _create_creation_fee_refund_payout_attempt(
                db=db,
                cls=cls,
                processed_at=processed_at,
            )
        except (HTTPException, PaymentGatewayError) as exc:
            cls.creation_payment_status = "refund_failed"
            notify_tutor_creation_fee_refund_updated(
                db,
                cls=cls,
                amount=Decimal(cls.creation_fee_amount),
                reason=reason,
                refund_status=cls.creation_payment_status,
                message=exc.detail if isinstance(exc, HTTPException) else str(exc),
            )

    notify_class_cancelled(
        db,
        cls=cls,
        student_user_ids=[],
        reason=reason,
        cancelled_by="system",
        notify_teacher=True,
    )


def _cancel_finished_empty_classes(
    *,
    db: Session,
    now: datetime,
) -> list[dict[str, str]]:
    finished_classes = (
        db.query(Class)
        .filter(
            Class.status.in_(["scheduled", "completed"]),
            Class.end_time <= now,
            Class.has_active_dispute.is_(False),
        )
        .all()
    )

    cancelled = []
    for cls in finished_classes:
        active_count = _sync_class_participants(db, cls.id)
        if active_count != 0:
            continue
        if _held_booking_rows_for_class(db, cls.id):
            continue

        existing_payout = _active_payout_payment_for_class(db, cls.id)
        if existing_payout:
            continue

        _auto_cancel_empty_finished_class(
            db=db,
            cls=cls,
            processed_at=now,
            reason=EMPTY_CLASS_NO_STUDENT_REASON,
        )
        cancelled.append(
            {
                "class_id": cls.id,
                "status": "cancelled",
                "reason": EMPTY_CLASS_NO_STUDENT_REASON,
            }
        )
        db.commit()

    return cancelled


def _build_creation_fee_refund_payout_payment(
    *,
    cls: Class,
    transaction_ref: str,
    amount: Decimal,
    payout_result: ProviderPayoutResult,
    processed_at: datetime,
) -> Payment:
    refund_payment = Payment(
        id=str(uuid.uuid4()),
        class_id=cls.id,
        payer_user_id=cls.teacher_id,
        payee_user_id=cls.teacher_id,
        booking_id=None,
        payment_type=CREATION_FEE_REFUND_PAYOUT_PAYMENT_TYPE,
        provider=PAYOS_PROVIDER,
        amount=amount,
        status=payout_result.local_status,
        transaction_ref=transaction_ref,
        provider_order_id=payout_result.provider_order_id,
        provider_payload=payout_result.raw_payload,
        failure_reason=payout_result.message if payout_result.local_status == "failed" else None,
    )
    if payout_result.local_status == "released":
        refund_payment.released_at = processed_at
    return refund_payment


def _apply_creation_fee_refund_payout_state(
    *,
    cls: Class,
    refund_payment: Payment,
    payout_result: ProviderPayoutResult,
    processed_at: datetime,
) -> None:
    if payout_result.local_status == "released":
        cls.creation_payment_status = "refunded"
        refund_payment.released_at = processed_at
        refund_payment.failure_reason = None
    elif payout_result.local_status == "failed":
        cls.creation_payment_status = "refund_failed"
        refund_payment.failure_reason = payout_result.message
    else:
        cls.creation_payment_status = "refund_processing"
        refund_payment.failure_reason = None


def _create_creation_fee_refund_payout_attempt(
    *,
    db: Session,
    cls: Class,
    processed_at: datetime,
) -> Payment:
    teacher_profile = _get_teacher_profile_or_404(db, cls.teacher_id)
    bank_bin, bank_account_number = _require_teacher_payout_destination(teacher_profile)
    refund_amount = Decimal(cls.creation_fee_amount)
    transaction_ref = _generate_transaction_ref("RFC")
    reference_id = _payout_reference_id(
        db,
        payment_type=CREATION_FEE_REFUND_PAYOUT_PAYMENT_TYPE,
        subject_id=cls.id,
        class_id=cls.id,
    )

    try:
        payout_result = create_provider_payout(
            provider=PAYOS_PROVIDER,
            reference_id=reference_id,
            amount=refund_amount,
            description=_build_creation_fee_refund_description(cls),
            to_bin=bank_bin,
            to_account_number=bank_account_number,
        )
    except PaymentGatewayError as exc:
        _record_failed_payout_attempt(
            db,
            exc=exc,
            payment_type=CREATION_FEE_REFUND_PAYOUT_PAYMENT_TYPE,
            cls=cls,
            amount=refund_amount,
            transaction_ref=transaction_ref,
            reference_id=reference_id,
        )
        raise

    refund_payment = _build_creation_fee_refund_payout_payment(
        cls=cls,
        transaction_ref=transaction_ref,
        amount=refund_amount,
        payout_result=payout_result,
        processed_at=processed_at,
    )
    refund_payment.provider_reference_id = reference_id
    _apply_creation_fee_refund_payout_state(
        cls=cls,
        refund_payment=refund_payment,
        payout_result=payout_result,
        processed_at=processed_at,
    )
    if payout_result.local_status == "failed":
        _log_payout_failure(
            kind="creation_fee_refund",
            cls=cls,
            payment=refund_payment,
            amount=refund_amount,
            reason=payout_result.message or "Unknown creation fee refund payout failure",
        )
    db.add(refund_payment)
    notify_tutor_creation_fee_refund_updated(
        db,
        cls=cls,
        amount=refund_amount,
        reason=cls.cancellation_reason or "Lớp học bị hủy",
        refund_status=cls.creation_payment_status,
        transaction_ref=transaction_ref,
        provider_order_id=payout_result.provider_order_id,
        message=payout_result.message,
    )
    return refund_payment


def _sync_existing_creation_fee_refund_payout(
    *,
    db: Session,
    cls: Class,
    refund_payment: Payment,
    processed_at: datetime,
) -> ProviderPayoutResult:
    if not refund_payment.provider_order_id:
        raise PaymentGatewayError("Lenh chi hoan phi tao lop khong co provider_order_id de dong bo")

    previous_status = refund_payment.status
    payout_result = fetch_provider_payout_status(PAYOS_PROVIDER, refund_payment.provider_order_id)
    refund_payment.provider_payload = payout_result.raw_payload
    refund_payment.failure_reason = payout_result.message if payout_result.local_status == "failed" else None
    refund_payment.status = payout_result.local_status
    _apply_creation_fee_refund_payout_state(
        cls=cls,
        refund_payment=refund_payment,
        payout_result=payout_result,
        processed_at=processed_at,
    )

    if payout_result.local_status != previous_status:
        if payout_result.local_status == "failed":
            _log_payout_failure(
                kind="creation_fee_refund_sync",
                cls=cls,
                payment=refund_payment,
                amount=Decimal(refund_payment.amount),
                reason=payout_result.message or "Unknown creation fee refund payout sync failure",
            )
        notify_tutor_creation_fee_refund_updated(
            db,
            cls=cls,
            amount=Decimal(refund_payment.amount),
            reason=cls.cancellation_reason or "Lớp học bị hủy",
            refund_status=cls.creation_payment_status,
            transaction_ref=refund_payment.transaction_ref,
            provider_order_id=refund_payment.provider_order_id,
            message=payout_result.message,
        )

    return payout_result


def _build_class_payment_summary(db: Session, class_id: str) -> PaymentSummaryResponse:
    cls = _get_class_or_404(db, class_id)
    total_escrow_held = (
        db.query(func.coalesce(func.sum(Booking.tuition_amount), 0))
        .filter(Booking.class_id == class_id, Booking.escrow_status.in_(["held", "disputed"]))
        .scalar()
    ) or 0
    return PaymentSummaryResponse(
        class_id=cls.id,
        class_status=cls.status,
        creation_payment_status=cls.creation_payment_status,
        creation_fee_amount=cls.creation_fee_amount,
        min_participants=cls.min_participants,
        max_participants=cls.max_participants,
        current_participants=cls.current_participants,
        minimum_participants_reached=cls.minimum_participants_reached,
        tutor_confirmation_status=cls.tutor_confirmation_status,
        tutor_confirmed_at=cls.tutor_confirmed_at,
        tutor_payout_status=cls.tutor_payout_status,
        tutor_payout_amount=cls.tutor_payout_amount,
        total_escrow_held=Decimal(total_escrow_held),
        active_disputes=_count_open_disputes(db, class_id),
    )


@router.get("/classes/{class_id}/summary", response_model=PaymentSummaryResponse)
def get_class_payment_summary(
    class_id: str,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    cls = _get_class_or_404(db, class_id)
    user = _get_user_or_404(db, user_dict["uid"])
    _require_class_summary_access(db, user, cls)
    notified = dispatch_due_class_starting_soon_notifications(db, target_user_id=user.id)
    if notified:
        db.commit()
    else:
        db.rollback()
    return _build_class_payment_summary(db, class_id)


@router.get("/classes/by-code/{class_code}/summary", response_model=PaymentSummaryResponse)
def get_class_payment_summary_by_code(
    class_code: str,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    normalized_code = class_code.strip().upper()
    if not normalized_code:
        raise HTTPException(status_code=400, detail="Mã lớp không hợp lệ")

    user = _get_user_or_404(db, user_dict["uid"])
    classes = db.query(Class).all()
    for cls in classes:
        if _build_class_code(cls).upper() == normalized_code:
            _require_class_summary_access(db, user, cls)
            notified = dispatch_due_class_starting_soon_notifications(db, target_user_id=user.id)
            if notified:
                db.commit()
            else:
                db.rollback()
            return _build_class_payment_summary(db, cls.id)

    raise HTTPException(status_code=404, detail="Khong tim thay lop hoc voi ma nay")


@router.post("/classes/{class_id}/confirm-teaching", response_model=TutorTeachingConfirmationResponse)
def confirm_class_teaching(
    class_id: str,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    tutor = _get_user_or_404(db, user_dict["uid"])
    _require_role(tutor, {"teacher"})

    cls = _get_class_or_404(db, class_id, for_update=True)
    if cls.teacher_id != tutor.id:
        raise HTTPException(status_code=403, detail="Ban khong so huu lop hoc nay")
    if cls.status != "scheduled":
        raise HTTPException(status_code=400, detail="Chi co the xac nhan day voi lop dang scheduled")
    if not cls.minimum_participants_reached or cls.current_participants < cls.min_participants:
        raise HTTPException(status_code=400, detail="Lop hoc chua dat nguong hoc vien toi thieu")
    if cls.tutor_confirmation_status == "confirmed":
        return TutorTeachingConfirmationResponse(
            class_id=cls.id,
            tutor_confirmation_status=cls.tutor_confirmation_status,
            minimum_participants_reached=cls.minimum_participants_reached,
            tutor_confirmed_at=cls.tutor_confirmed_at,
            notified_students=0,
            message="Tutor đã xác nhận dạy từ trước",
        )

    cls.tutor_confirmation_status = "confirmed"
    cls.tutor_confirmed_at = _now()
    student_user_ids = _active_student_ids_for_class(db, cls.id)
    notify_students_tutor_confirmed(db, cls=cls, student_user_ids=student_user_ids)

    db.commit()
    return TutorTeachingConfirmationResponse(
        class_id=cls.id,
        tutor_confirmation_status=cls.tutor_confirmation_status,
        minimum_participants_reached=cls.minimum_participants_reached,
        tutor_confirmed_at=cls.tutor_confirmed_at,
        notified_students=len(student_user_ids),
        message="Đã xác nhận dạy và gửi thông báo cho học viên đã đăng ký",
    )


@router.post("/jobs/notify-classes-starting-soon")
def notify_classes_starting_soon(
    db: Session = Depends(get_db),
    user_dict: Optional[dict] = Depends(optional_auth_middleware),
    x_job_secret: Optional[str] = Header(default=None),
):
    _require_admin_or_job_secret(db, user_dict=user_dict, x_job_secret=x_job_secret)
    now = _now()
    notified = dispatch_due_class_starting_soon_notifications(db, now=now)
    # Cung job (5 phut/lan): hoi hoc vien sau buoi hoc de khieu nai kip truoc khi chi tra.
    ended_checks = dispatch_class_ended_check_notifications(db, now=now)
    db.commit()
    return {"notified": notified, "count": len(notified), "ended_checks": ended_checks}


@router.post("/jobs/cancel-underfilled-classes")
def cancel_underfilled_classes(
    db: Session = Depends(get_db),
    user_dict: Optional[dict] = Depends(optional_auth_middleware),
    x_job_secret: Optional[str] = Header(default=None),
):
    _require_admin_or_job_secret(db, user_dict=user_dict, x_job_secret=x_job_secret)
    now = _now()
    hours_before_start = cancel_underfilled_classes_hours()
    deadline = now + timedelta(hours=hours_before_start)
    classes = (
        db.query(Class)
        .filter(Class.status == "scheduled", Class.start_time <= deadline, Class.start_time > now)
        .all()
    )

    cancelled = []
    for candidate in classes:
        # Khoa lop: thanh toan dang xac nhan cung luc phai cho job xu ly xong.
        cls = _get_class_or_404(db, candidate.id, for_update=True)
        if cls.status != "scheduled" or cls.start_time <= now:
            db.commit()
            continue
        active_count = _sync_class_participants(db, cls.id)
        if active_count >= cls.min_participants:
            db.commit()
            continue

        cls.status = "cancelled"
        cls.cancelled_at = now
        cls.cancellation_reason = _format_cancel_underfilled_reason(hours_before_start)

        booking_rows = (
            db.query(Booking, Payment)
            .join(Payment, Payment.booking_id == Booking.id)
            .filter(Booking.class_id == cls.id, Payment.payment_type == "tuition", Payment.status == "paid")
            .all()
        )
        student_user_ids = list({booking.student_id for booking, _ in booking_rows})
        for booking, payment in booking_rows:
            _refund_booking(db, booking, payment, cls.cancellation_reason, cls=cls)

        # Recompute after refunding bookings so creation fee refunds use
        # the final participant state instead of the stale pre-refund count.
        remaining_active_count = _sync_class_participants(db, cls.id)
        if remaining_active_count == 0 and cls.creation_payment_status == "paid":
            try:
                _create_creation_fee_refund_payout_attempt(
                    db=db,
                    cls=cls,
                    processed_at=now,
                )
            except (HTTPException, PaymentGatewayError) as exc:
                cls.creation_payment_status = "refund_failed"
                _log_payout_failure(
                    kind="cancel_underfilled_creation_fee_refund",
                    cls=cls,
                    amount=Decimal(cls.creation_fee_amount),
                    reason=exc.detail if isinstance(exc, HTTPException) else str(exc),
                )
                notify_tutor_creation_fee_refund_updated(
                    db,
                    cls=cls,
                    amount=Decimal(cls.creation_fee_amount),
                    reason=cls.cancellation_reason,
                    refund_status=cls.creation_payment_status,
                    message=exc.detail if isinstance(exc, HTTPException) else str(exc),
                )

        cls.current_participants = remaining_active_count
        cls.tutor_payout_status = "withheld"
        notify_class_cancelled(
            db,
            cls=cls,
            student_user_ids=student_user_ids,
            reason=cls.cancellation_reason,
            cancelled_by="system",
            notify_teacher=True,
        )
        cancelled.append(cls.id)
        # Commit tung lop: loi o lop sau khong lam mat ghi nhan lenh hoan tien da gui payOS.
        db.commit()

    db.commit()
    return {"cancelled_class_ids": cancelled, "count": len(cancelled)}


@router.post("/jobs/release-eligible-payouts")
def release_eligible_payouts(
    db: Session = Depends(get_db),
    user_dict: Optional[dict] = Depends(optional_auth_middleware),
    x_job_secret: Optional[str] = Header(default=None),
):
    _require_admin_or_job_secret(db, user_dict=user_dict, x_job_secret=x_job_secret)
    now = _now()
    released = _cancel_finished_empty_classes(db=db, now=now)
    db.commit()
    eligible_classes = (
        db.query(Class)
        .filter(
            Class.status.in_(["scheduled", "completed"]),
            Class.end_time <= now - timedelta(hours=2),
            Class.has_active_dispute.is_(False),
        )
        .all()
    )
    for eligible in eligible_classes:
        # Commit lop truoc (tung lop mot): loi o lop sau khong xoa ghi nhan lenh chi da gui payOS.
        db.commit()
        # Khoa lop va doc lai: khieu nai co the vua mo sau khi truy van danh sach.
        cls = _get_class_or_404(db, eligible.id, for_update=True)
        if cls.has_active_dispute or cls.tutor_payout_status not in {"pending", "processing"}:
            continue

        active_count = _sync_class_participants(db, cls.id)
        existing_payout = _active_payout_payment_for_class(db, cls.id)
        if existing_payout and existing_payout.status in {"pending", "processing"}:
            released.append(
                {
                    "class_id": cls.id,
                    "status": existing_payout.status,
                    "amount": str(existing_payout.amount),
                }
            )
            continue
        if existing_payout and existing_payout.status == "released":
            continue

        booking_rows = _held_booking_rows_for_class(db, cls.id)
        if not booking_rows:
            if active_count == 0:
                _auto_cancel_empty_finished_class(
                    db=db,
                    cls=cls,
                    processed_at=now,
                    reason=EMPTY_CLASS_NO_STUDENT_REASON,
                )
                released.append(
                    {
                        "class_id": cls.id,
                        "status": "cancelled",
                        "reason": EMPTY_CLASS_NO_STUDENT_REASON,
                    }
                )
            elif cls.status == "scheduled":
                cls.status = "completed"
                _refresh_teacher_session_count(db, cls.teacher_id)
            continue

        try:
            payout_payment = _create_payout_attempt(
                db=db,
                cls=cls,
                booking_rows=booking_rows,
                processed_at=now,
            )
            released.append(
                {
                    "class_id": cls.id,
                    "status": cls.tutor_payout_status,
                    "amount": str(cls.tutor_payout_amount),
                    "provider_order_id": payout_payment.provider_order_id,
                }
            )
        except (HTTPException, PaymentGatewayError) as exc:
            payout_amount = sum((Decimal(payment.amount) for _, payment in booking_rows), Decimal("0"))
            cls.status = "completed"
            cls.tutor_payout_status = "failed"
            cls.tutor_payout_amount = payout_amount
            cls.tutor_paid_at = None
            _refresh_teacher_session_count(db, cls.teacher_id)
            _log_payout_failure(
                kind="release_eligible_payouts",
                cls=cls,
                amount=payout_amount,
                reason=exc.detail if isinstance(exc, HTTPException) else str(exc),
            )
            notify_tutor_payout_updated(
                db,
                cls=cls,
                amount=payout_amount,
                payout_status=cls.tutor_payout_status,
                message=exc.detail if isinstance(exc, HTTPException) else str(exc),
            )
            released.append(
                {
                    "class_id": cls.id,
                    "status": "failed",
                    "amount": str(payout_amount),
                    "error": exc.detail if isinstance(exc, HTTPException) else str(exc),
                }
            )

    db.commit()
    return {"released": released, "count": len(released)}


@router.post("/jobs/sync-payout-statuses")
def sync_payout_statuses(
    db: Session = Depends(get_db),
    user_dict: Optional[dict] = Depends(optional_auth_middleware),
    x_job_secret: Optional[str] = Header(default=None),
):
    _require_admin_or_job_secret(db, user_dict=user_dict, x_job_secret=x_job_secret)
    now = _now()
    synced = []

    for payout_payment, cls in _processing_payout_rows(db):
        try:
            payout_result = _sync_existing_payout(
                db=db,
                cls=cls,
                payout_payment=payout_payment,
                processed_at=now,
            )
            synced.append(
                {
                    "class_id": cls.id,
                    "payout_id": payout_payment.id,
                    "status": cls.tutor_payout_status,
                    "provider_status": payout_result.provider_status,
                }
            )
        except PaymentGatewayError as exc:
            _log_payout_failure(
                kind="sync_payout_statuses",
                cls=cls,
                payment=payout_payment,
                amount=Decimal(payout_payment.amount),
                reason=str(exc),
            )
            synced.append(
                {
                    "class_id": cls.id,
                    "payout_id": payout_payment.id,
                    "status": "error",
                    "error": str(exc),
                }
            )

    for payout_payment, cls, booking in _processing_student_refund_payout_rows(db):
        try:
            payout_result = _sync_existing_student_refund_payout(
                db=db,
                cls=cls,
                booking=booking,
                payout_payment=payout_payment,
                processed_at=now,
            )
            synced.append(
                {
                    "class_id": cls.id,
                    "booking_id": booking.id,
                    "payout_id": payout_payment.id,
                    "status": payout_payment.status,
                    "kind": "student_refund",
                    "provider_status": payout_result.provider_status,
                }
            )
        except PaymentGatewayError as exc:
            _log_payout_failure(
                kind="sync_student_refund_payout_statuses",
                cls=cls,
                booking=booking,
                payment=payout_payment,
                amount=Decimal(payout_payment.amount),
                reason=str(exc),
            )
            synced.append(
                {
                    "class_id": cls.id,
                    "booking_id": booking.id,
                    "payout_id": payout_payment.id,
                    "status": "error",
                    "kind": "student_refund",
                    "error": str(exc),
                }
            )

    for refund_payment, cls in _processing_creation_fee_refund_payout_rows(db):
        try:
            payout_result = _sync_existing_creation_fee_refund_payout(
                db=db,
                cls=cls,
                refund_payment=refund_payment,
                processed_at=now,
            )
            synced.append(
                {
                    "class_id": cls.id,
                    "payout_id": refund_payment.id,
                    "status": cls.creation_payment_status,
                    "kind": "creation_fee_refund",
                    "provider_status": payout_result.provider_status,
                }
            )
        except PaymentGatewayError as exc:
            _log_payout_failure(
                kind="sync_creation_fee_refund_statuses",
                cls=cls,
                payment=refund_payment,
                amount=Decimal(refund_payment.amount),
                reason=str(exc),
            )
            synced.append(
                {
                    "class_id": cls.id,
                    "payout_id": refund_payment.id,
                    "status": "error",
                    "kind": "creation_fee_refund",
                    "error": str(exc),
                }
            )

    db.commit()
    return {"synced": synced, "count": len(synced)}
