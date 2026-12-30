from datetime import datetime
from decimal import Decimal, ROUND_HALF_UP
from typing import Literal, Optional

from pydantic import BaseModel, field_validator

from pydantic_schemas.class_create import ClassCreate


def calculate_creation_fee(session_price: Decimal) -> Decimal:
    return (session_price * Decimal("0.10")).quantize(Decimal("1"), rounding=ROUND_HALF_UP)


def calculate_student_tuition(session_price: Decimal, max_participants: int) -> Decimal:
    return (session_price / Decimal(max_participants)).quantize(
        Decimal("1"),
        rounding=ROUND_HALF_UP,
    )


class CreateClassPaymentRequest(BaseModel):
    class_payload: ClassCreate


class JoinClassPaymentRequest(BaseModel):
    pass


class PaymentCallbackRequest(BaseModel):
    transaction_ref: str
    status: Literal["success", "failed"]
    provider_transaction_id: Optional[str] = None
    failure_reason: Optional[str] = None


class CancelClassRequest(BaseModel):
    reason: Optional[str] = None


COMPLAINT_REASON_MAX_LENGTH = 1000


class ComplaintRequest(BaseModel):
    reason: str

    @field_validator("reason")
    @classmethod
    def reason_not_blank(cls, value: str) -> str:
        normalized = value.strip()
        if not normalized:
            raise ValueError("reason khong duoc de trong")
        if len(normalized) > COMPLAINT_REASON_MAX_LENGTH:
            raise ValueError(f"reason khong duoc vuot qua {COMPLAINT_REASON_MAX_LENGTH} ky tu")
        return normalized


class StudentComplaintStatusResponse(BaseModel):
    """Trang thai khieu nai cua hoc vien dang nhap cho mot lop."""

    class_id: str
    booking_id: Optional[str] = None
    status: str = "none"  # none | open | resolved_valid | resolved_rejected
    can_complain: bool = False
    reason: Optional[str] = None
    opened_at: Optional[datetime] = None
    opened_by: Optional[str] = None
    resolution_note: Optional[str] = None
    resolved_at: Optional[datetime] = None
    deadline: Optional[datetime] = None
    unavailable_reason: Optional[str] = None
    hotline: str


class AdminComplaintItem(BaseModel):
    booking_id: str
    class_id: str
    class_code: str
    class_title: str
    teacher_id: str
    student_id: str
    student_name: Optional[str] = None
    student_email: Optional[str] = None
    tuition_amount: Decimal
    status: str
    reason: Optional[str] = None
    opened_at: Optional[datetime] = None
    opened_by: Optional[str] = None
    resolution_note: Optional[str] = None
    resolved_at: Optional[datetime] = None
    class_end_time: datetime


class AdminPaymentIssueItem(BaseModel):
    """Khoan chi tra/hoan tien that bai can admin thu lai."""

    kind: str  # tutor_payout | student_refund | creation_fee_refund
    class_id: str
    class_code: str
    class_title: str
    booking_id: Optional[str] = None
    user_id: str
    user_name: Optional[str] = None
    amount: Decimal
    reason: Optional[str] = None
    failed_at: Optional[datetime] = None


class ResolveComplaintRequest(BaseModel):
    booking_id: str
    is_valid: bool
    note: Optional[str] = None


class ConfirmPayOSWebhookRequest(BaseModel):
    webhook_url: Optional[str] = None

    @field_validator("webhook_url")
    @classmethod
    def normalize_webhook_url(cls, value: Optional[str]) -> Optional[str]:
        if value is None:
            return None
        normalized = value.strip()
        return normalized or None


class ConfirmPayOSWebhookResponse(BaseModel):
    webhook_url: str
    account_name: str
    account_number: str
    name: str
    short_name: str


class PayOSPayoutBalanceResponse(BaseModel):
    account_number: str
    account_name: str
    currency: str
    balance: Decimal


class PaymentResponse(BaseModel):
    payment_id: str
    transaction_ref: str
    provider: str
    payment_type: str
    amount: Decimal
    status: str
    redirect_url: Optional[str] = None
    class_id: Optional[str] = None
    booking_id: Optional[str] = None
    class_status: Optional[str] = None
    booking_status: Optional[str] = None
    escrow_status: Optional[str] = None
    message: Optional[str] = None
    paid_at: Optional[datetime] = None
    # "class_full" khi hoc phi duoc hoan vi lop da du luc payOS xac nhan
    refund_kind: Optional[str] = None


class PaymentSummaryResponse(BaseModel):
    class_id: str
    class_status: str
    creation_payment_status: str
    creation_fee_amount: Decimal
    min_participants: int
    max_participants: int
    current_participants: int
    minimum_participants_reached: bool
    tutor_confirmation_status: str
    tutor_confirmed_at: Optional[datetime] = None
    tutor_payout_status: str
    tutor_payout_amount: Decimal
    total_escrow_held: Decimal
    active_disputes: int


class PaymentTransactionStatusResponse(BaseModel):
    payment_id: str
    transaction_ref: str
    payment_type: str
    provider: str
    status: str
    amount: Decimal
    redirect_url: Optional[str] = None
    booking_id: Optional[str] = None
    class_id: Optional[str] = None
    booking_status: Optional[str] = None
    escrow_status: Optional[str] = None
    class_status: Optional[str] = None
    message: Optional[str] = None
    paid_at: Optional[datetime] = None
    refund_kind: Optional[str] = None
