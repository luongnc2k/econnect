"""Ma 6 so qua email cho xac minh email (FR-AUTH-09) va dat lai mat khau (FR-AUTH-10)."""
import hashlib
import hmac
import secrets
import uuid
from datetime import datetime, timedelta, timezone

from fastapi import HTTPException
from sqlalchemy.orm import Session

from email_service import EmailDeliveryError, send_email
from middleware.auth_middleware import JWT_SECRET
from models.email_code import EmailCode
from models.user import User

PURPOSE_EMAIL_VERIFY = "email_verify"
PURPOSE_PASSWORD_RESET = "password_reset"

CODE_TTL = timedelta(minutes=15)
RESEND_COOLDOWN = timedelta(seconds=60)
MAX_ATTEMPTS = 5

INVALID_CODE_DETAIL = "Mã không đúng hoặc đã hết hạn"

_EMAIL_CONTENT = {
    PURPOSE_EMAIL_VERIFY: (
        "Mã xác minh email EConnect",
        "Xin chào {name},\n\nMã xác minh email EConnect của bạn là: {code}\n"
        "Mã có hiệu lực trong 15 phút.\n\n"
        "Nếu bạn không đăng ký tài khoản EConnect, hãy bỏ qua email này.",
    ),
    PURPOSE_PASSWORD_RESET: (
        "Mã đặt lại mật khẩu EConnect",
        "Xin chào {name},\n\nMã đặt lại mật khẩu EConnect của bạn là: {code}\n"
        "Mã có hiệu lực trong 15 phút.\n\n"
        "Nếu bạn không yêu cầu đặt lại mật khẩu, hãy bỏ qua email này; mật khẩu hiện tại vẫn giữ nguyên.",
    ),
}


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _as_utc(value: datetime) -> datetime:
    return value if value.tzinfo else value.replace(tzinfo=timezone.utc)


def _hash_code(*, user_id: str, purpose: str, code: str) -> str:
    message = f"{purpose}:{user_id}:{code}".encode()
    return hmac.new(JWT_SECRET.encode(), message, hashlib.sha256).hexdigest()


def _latest_open_code(db: Session, user_id: str, purpose: str) -> EmailCode | None:
    return (
        db.query(EmailCode)
        .filter(
            EmailCode.user_id == user_id,
            EmailCode.purpose == purpose,
            EmailCode.consumed_at.is_(None),
        )
        .order_by(EmailCode.created_at.desc())
        .with_for_update()
        .first()
    )


def issue_code(db: Session, user: User, purpose: str) -> None:
    """Tao ma moi (vo hieu ma cu) va gui email. Goi xong thi commit."""
    now = _now()
    previous = _latest_open_code(db, user.id, purpose)
    if previous is not None:
        if now - _as_utc(previous.created_at) < RESEND_COOLDOWN:
            raise HTTPException(
                status_code=429,
                detail="Vui lòng đợi 60 giây trước khi gửi lại mã",
            )
        previous.consumed_at = now

    code = f"{secrets.randbelow(1_000_000):06d}"
    db.add(
        EmailCode(
            id=str(uuid.uuid4()),
            user_id=user.id,
            purpose=purpose,
            code_hash=_hash_code(user_id=user.id, purpose=purpose, code=code),
            attempts=0,
            expires_at=now + CODE_TTL,
            created_at=now,
        )
    )
    subject, body = _EMAIL_CONTENT[purpose]
    try:
        send_email(to=user.email, subject=subject, body=body.format(name=user.full_name, code=code))
    except EmailDeliveryError as exc:
        db.rollback()
        raise HTTPException(status_code=503, detail=str(exc)) from exc
    db.commit()


def consume_code(db: Session, user: User | None, purpose: str, code: str) -> None:
    """Kiem tra ma; sai thi tang so lan thu (toi da MAX_ATTEMPTS) va bao loi."""
    normalized = (code or "").strip()
    if user is None or not normalized:
        raise HTTPException(status_code=400, detail=INVALID_CODE_DETAIL)
    record = _latest_open_code(db, user.id, purpose)
    if record is None or _as_utc(record.expires_at) < _now():
        raise HTTPException(status_code=400, detail=INVALID_CODE_DETAIL)
    if record.attempts >= MAX_ATTEMPTS:
        raise HTTPException(
            status_code=400,
            detail="Bạn đã nhập sai quá nhiều lần, vui lòng gửi lại mã mới",
        )
    expected = _hash_code(user_id=user.id, purpose=purpose, code=normalized)
    if not hmac.compare_digest(expected, record.code_hash):
        record.attempts += 1
        db.commit()
        raise HTTPException(status_code=400, detail=INVALID_CODE_DETAIL)
    record.consumed_at = _now()
