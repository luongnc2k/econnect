"""Chong chi tra trung, khoa token tai khoan da xoa, si so toi thieu, lien lac, email."""
import uuid
from datetime import datetime, timedelta, timezone
from decimal import Decimal

import pytest

import email_service
import routes.payments as payments_routes
from models.class_ import Class
from models.notification import Notification
from models.payment import Payment
from models.user import User
from payment_gateways import PaymentGatewayError
from tests.helpers import (
    auth_headers,
    create_admin_user,
    create_learning_location,
    login_user,
    seed_paid_class_with_held_bookings,
    seed_teacher_profile,
    seed_user,
    signup_user,
)


def _token(client, user):
    response = login_user(client, email=user.email)
    assert response.status_code == 200, response.text
    return response.json()["token"]


def _admin_token(client):
    payload, response = create_admin_user(client)
    assert response.status_code == 201, response.text
    return login_user(client, email=payload["email"], password=payload["password"]).json()["token"]


def _future_class(db_session, *, hours_until_start: float = 48, student_count: int = 2):
    start = datetime.now(timezone.utc) + timedelta(hours=hours_until_start)
    return seed_paid_class_with_held_bookings(
        db_session,
        student_count=student_count,
        start_time=start,
        end_time=start + timedelta(hours=1),
    )


def test_refund_retry_reuses_payos_reference_when_outcome_unknown(client, db_session, monkeypatch):
    seed = _future_class(db_session, student_count=1)
    booking = seed["bookings"][0]
    student = seed["students"][0]
    sent: list[str] = []
    outcomes = iter(["unknown", "rejected", "ok"])
    real_create = payments_routes.create_provider_payout

    def fake_create(**kwargs):
        sent.append(kwargs["reference_id"])
        outcome = next(outcomes)
        if outcome == "unknown":
            raise PaymentGatewayError("timeout", outcome_unknown=True)
        if outcome == "rejected":
            raise PaymentGatewayError("payOS tu choi")
        return real_create(**kwargs)

    monkeypatch.setattr(payments_routes, "create_provider_payout", fake_create)

    cancel = client.post(f"/payments/bookings/{booking.id}/cancel", headers=auth_headers(_token(client, student)))
    assert cancel.status_code == 200, cancel.text
    admin = auth_headers(_admin_token(client))
    for _ in range(2):
        client.post(f"/payments/bookings/{booking.id}/retry-refund", headers=admin)

    # Loi khong ro ket qua -> lan sau gui lai dung ma (payOS chan chuyen trung);
    # payOS tu choi ro rang -> lan sau dung ma moi.
    assert sent[0] == sent[1]
    assert sent[2] != sent[1]
    db_session.expire_all()
    rows = (
        db_session.query(Payment)
        .filter(Payment.booking_id == booking.id, Payment.payment_type == "refund_payout")
        .order_by(Payment.created_at.asc())
        .all()
    )
    assert [r.provider_outcome_unknown for r in rows[:2]] == [True, False]
    assert rows[-1].status != "failed"


def test_deleted_account_token_is_rejected(client, db_session):
    student = seed_user(db_session, role="student")
    token = _token(client, student)
    assert client.get("/classes/registered", headers=auth_headers(token)).status_code == 200
    assert client.delete("/profile/me", headers=auth_headers(token)).status_code == 200
    assert client.get("/classes/registered", headers=auth_headers(token)).status_code == 401


def test_user_search_hides_inactive_admin_and_phone(client, db_session):
    viewer = seed_user(db_session, role="student")
    active = seed_user(db_session, role="teacher", full_name="Tran Search Active")
    active.phone = "0912345678"
    seed_user(db_session, role="teacher", full_name="Tran Search Locked", is_active=False)
    seed_user(db_session, role="admin", full_name="Tran Search Admin")
    db_session.commit()
    headers = auth_headers(_token(client, viewer))

    names = [u["full_name"] for u in client.get("/users/search", params={"q": "Tran Search"}, headers=headers).json()]
    assert names == ["Tran Search Active"]
    assert client.get("/users/search", params={"q": "0912345"}, headers=headers).json() == []


def test_google_only_account_password_login_is_friendly(client, db_session):
    user = seed_user(db_session, role="student")
    user.password_hash = None
    db_session.commit()
    response = login_user(client, email=user.email)
    assert response.status_code == 400
    assert "Google" in response.json()["detail"]


def _class_payload(db_session, *, start_in: timedelta, price: str = "200000", max_participants: int = 4):
    location = create_learning_location(db_session, name=f"Cafe {uuid.uuid4().hex[:6]}", address="Q1")
    start = datetime.now(timezone.utc) + start_in
    return {
        "class_payload": {
            "topic": "Speaking",
            "title": "Lop kiem tra",
            "level": "beginner",
            "location_id": location.id,
            "start_time": start.isoformat(),
            "end_time": (start + timedelta(hours=1)).isoformat(),
            "min_participants": 1,
            "max_participants": max_participants,
            "price": price,
        }
    }


def test_class_creation_rejects_start_inside_underfilled_window_and_tiny_tuition(client, db_session):
    teacher = seed_user(db_session, role="teacher")
    seed_teacher_profile(db_session, teacher_id=teacher.id, bank_account_holder=teacher.full_name)
    headers = auth_headers(_token(client, teacher))

    soon = client.post(
        "/payments/class-creation/request",
        json=_class_payload(db_session, start_in=timedelta(hours=3)),
        headers=headers,
    )
    assert soon.status_code == 400 and "tự hủy" in soon.json()["detail"]

    tiny = client.post(
        "/payments/class-creation/request",
        json=_class_payload(db_session, start_in=timedelta(days=2), price="30000", max_participants=4),
        headers=headers,
    )
    assert tiny.status_code == 422


def test_minimum_flag_resets_when_student_cancels(client, db_session):
    seed = _future_class(db_session, student_count=2)
    cls: Class = seed["class"]
    cls.min_participants = 2
    cls.minimum_participants_reached = True
    cls.tutor_confirmation_status = "confirmed"
    cls.tutor_confirmed_at = datetime.now(timezone.utc)
    db_session.commit()

    student = seed["students"][0]
    booking = seed["bookings"][0]
    response = client.post(f"/payments/bookings/{booking.id}/cancel", headers=auth_headers(_token(client, student)))
    assert response.status_code == 200, response.text

    db_session.expire_all()
    refreshed = db_session.get(Class, cls.id)
    assert refreshed.current_participants == 1
    assert refreshed.minimum_participants_reached is False
    assert refreshed.tutor_confirmation_status == "waiting_minimum"
    assert refreshed.tutor_confirmed_at is None


def test_phone_visible_only_to_class_members(client, db_session):
    seed = _future_class(db_session, student_count=1)
    cls: Class = seed["class"]
    teacher: User = seed["teacher"]
    student: User = seed["students"][0]
    teacher.phone = "0901111222"
    student.phone = "0903333444"
    db_session.commit()
    outsider = seed_user(db_session, role="student")

    registered = client.get(f"/classes/{cls.id}/view", headers=auth_headers(_token(client, student))).json()
    assert registered["teacher_phone"] == "0901111222"
    assert registered["underfilled_cancel_at"]
    other = client.get(f"/classes/{cls.id}/view", headers=auth_headers(_token(client, outsider))).json()
    assert other["teacher_phone"] is None

    detail = client.get(f"/classes/{cls.id}", headers=auth_headers(_token(client, teacher))).json()
    assert [s["phone"] for s in detail["enrolled_students"]] == ["0903333444"]


def test_students_are_asked_after_class_ends_once(client, db_session):
    now = datetime.now(timezone.utc)
    seed = seed_paid_class_with_held_bookings(
        db_session,
        student_count=1,
        start_time=now - timedelta(hours=1, minutes=30),
        end_time=now - timedelta(minutes=30),
    )
    student = seed["students"][0]

    for _ in range(2):
        response = client.post(
            "/payments/jobs/notify-classes-starting-soon",
            headers={"x-job-secret": "test-job-secret"},
        )
        assert response.status_code == 200, response.text

    notes = (
        db_session.query(Notification)
        .filter(Notification.user_id == student.id, Notification.type == "class_ended_check")
        .all()
    )
    assert len(notes) == 1


@pytest.fixture
def memory_email(monkeypatch):
    monkeypatch.setenv("EMAIL_DELIVERY_MODE", "memory")
    email_service.SENT_EMAILS.clear()
    yield email_service.SENT_EMAILS
    email_service.SENT_EMAILS.clear()


def _last_code(emails, to):
    body = [e for e in emails if e["to"] == to][-1]["body"]
    return next(token for token in body.replace(".", " ").split() if token.isdigit() and len(token) == 6)


def test_signup_requires_email_verification_when_email_is_configured(client, memory_email):
    payload, response = signup_user(client, role="student")
    assert response.status_code == 201, response.text
    assert response.json()["email_verified"] is False

    blocked = login_user(client, email=payload["email"], password=payload["password"])
    assert blocked.status_code == 428

    wrong = client.post("/auth/email-verification/confirm", json={"email": payload["email"], "code": "000000"})
    if _last_code(memory_email, payload["email"]) != "000000":
        assert wrong.status_code == 400
    code = _last_code(memory_email, payload["email"])
    ok = client.post("/auth/email-verification/confirm", json={"email": payload["email"], "code": code})
    assert ok.status_code == 200, ok.text
    assert login_user(client, email=payload["email"], password=payload["password"]).status_code == 200


def test_password_reset_with_email_code(client, db_session, memory_email):
    user = seed_user(db_session, role="teacher")
    unknown = client.post("/auth/password-reset/request", json={"email": "nobody@example.com"})
    assert unknown.status_code == 200 and memory_email == []

    sent = client.post("/auth/password-reset/request", json={"email": user.email})
    assert sent.status_code == 200
    again = client.post("/auth/password-reset/request", json={"email": user.email})
    assert again.status_code == 429

    code = _last_code(memory_email, user.email)
    reset = client.post(
        "/auth/password-reset/confirm",
        json={"email": user.email, "code": code, "new_password": "matkhaumoi123"},
    )
    assert reset.status_code == 200, reset.text
    assert login_user(client, email=user.email, password="matkhaumoi123").status_code == 200
    reused = client.post(
        "/auth/password-reset/confirm",
        json={"email": user.email, "code": code, "new_password": "matkhaukhac123"},
    )
    assert reused.status_code == 400


def test_password_reset_needs_email_setup(client, db_session, monkeypatch):
    monkeypatch.delenv("EMAIL_DELIVERY_MODE", raising=False)
    monkeypatch.delenv("SMTP_USERNAME", raising=False)
    monkeypatch.delenv("SMTP_PASSWORD", raising=False)
    user = seed_user(db_session, role="student")
    response = client.post("/auth/password-reset/request", json={"email": user.email})
    assert response.status_code == 503 and "hotline" in response.json()["detail"]
