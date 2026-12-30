"""Gui email qua SMTP (Gmail App Password) cho ma xac minh email va dat lai mat khau.

Bat khi co SMTP_USERNAME va SMTP_PASSWORD. Chua cau hinh thi tai khoan moi
khong can xac minh email va "Quen mat khau" bao goi hotline.
Trong test (EMAIL_DELIVERY_MODE=memory) email duoc giu trong SENT_EMAILS.
"""
import logging
import os
import smtplib
from email.message import EmailMessage
from typing import Optional

logger = logging.getLogger(__name__)

SENT_EMAILS: list[dict[str, str]] = []


class EmailDeliveryError(Exception):
    pass


def _env(name: str, default: Optional[str] = None) -> Optional[str]:
    value = os.getenv(name, default)
    if value is None:
        return None
    value = value.strip()
    return value or default


def _delivery_mode() -> str:
    return (_env("EMAIL_DELIVERY_MODE", "smtp") or "smtp").lower()


def is_email_configured() -> bool:
    if _delivery_mode() == "memory":
        return True
    return bool(_env("SMTP_USERNAME") and _env("SMTP_PASSWORD"))


def send_email(*, to: str, subject: str, body: str) -> None:
    if _delivery_mode() == "memory":
        SENT_EMAILS.append({"to": to, "subject": subject, "body": body})
        return
    username = _env("SMTP_USERNAME")
    password = _env("SMTP_PASSWORD")
    if not username or not password:
        raise EmailDeliveryError("Chua cau hinh gui email")

    message = EmailMessage()
    message["From"] = _env("SMTP_FROM", f"EConnect <{username}>")
    message["To"] = to
    message["Subject"] = subject
    message.set_content(body)

    host = _env("SMTP_HOST", "smtp.gmail.com")
    port = int(_env("SMTP_PORT", "587") or "587")
    try:
        with smtplib.SMTP(host, port, timeout=15) as smtp:
            smtp.starttls()
            smtp.login(username, password)
            smtp.send_message(message)
    except (smtplib.SMTPException, OSError) as exc:
        logger.warning("Gui email that bai toi %s: %s", to, exc)
        raise EmailDeliveryError("Khong gui duoc email, vui long thu lai sau") from exc
