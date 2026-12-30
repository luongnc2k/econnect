"""Tinh nang can truoc khi phat hanh: hoc vien tu huy, xoa tai khoan, trang phap ly, man admin."""
import uuid
from datetime import datetime, timedelta, timezone
from decimal import Decimal

from models.booking import Booking
from models.class_ import Class
from models.notification import Notification
from models.payment import Payment
from models.student_profile import StudentProfile
from models.user import User
from tests.helpers import (
    auth_headers,
    create_admin_user,
    login_user,
    seed_paid_class_with_held_bookings,
    seed_user,
)


def _token(client, user):
    response = login_user(client, email=user.email)
    assert response.status_code == 200, response.text
    return response.json()["token"]


def _future_class(db_session, *, hours_until_start: float, student_count: int = 2):
    start = datetime.now(timezone.utc) + timedelta(hours=hours_until_start)
    return seed_paid_class_with_held_bookings(
        db_session,
        student_count=student_count,
        start_time=start,
        end_time=start + timedelta(hours=1),
    )


def test_student_self_cancel_refunds_and_frees_seat(client, db_session):
    seed = _future_class(db_session, hours_until_start=48)
    cls: Class = seed["class"]
    student = seed["students"][0]
    booking: Booking = seed["bookings"][0]
    token = _token(client, student)

    status = client.get(f"/classes/{cls.id}/my-booking-status", headers=auth_headers(token)).json()
    assert status["can_self_cancel"] is True and status["self_cancel_deadline"]

    response = client.post(f"/payments/bookings/{booking.id}/cancel", headers=auth_headers(token))
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["is_registered"] is False and body["booking_status"] == "refunded"

    db_session.expire_all()
    assert db_session.get(Class, cls.id).current_participants == 1
    refunds = (
        db_session.query(Payment)
        .filter(Payment.booking_id == booking.id, Payment.payment_type == "refund_payout")
        .all()
    )
    assert len(refunds) == 1 and Decimal(refunds[0].amount) == Decimal(booking.tuition_amount)
    teacher_notes = (
        db_session.query(Notification)
        .filter(Notification.user_id == cls.teacher_id, Notification.type == "booking_cancelled")
        .all()
    )
    assert len(teacher_notes) == 1

    again = client.post(f"/payments/bookings/{booking.id}/cancel", headers=auth_headers(token))
    assert again.status_code == 400


def test_student_self_cancel_blocked_inside_12_hours_and_for_other_students(client, db_session):
    seed = _future_class(db_session, hours_until_start=6)
    cls: Class = seed["class"]
    first, second = seed["students"]
    booking: Booking = seed["bookings"][0]

    status = client.get(
        f"/classes/{cls.id}/my-booking-status", headers=auth_headers(_token(client, first))
    ).json()
    assert status["can_self_cancel"] is False
    assert "12 giờ" in status["self_cancel_unavailable_reason"]

    late = client.post(f"/payments/bookings/{booking.id}/cancel", headers=auth_headers(_token(client, first)))
    assert late.status_code == 400

    other = client.post(f"/payments/bookings/{booking.id}/cancel", headers=auth_headers(_token(client, second)))
    assert other.status_code == 404


def test_account_deletion_blocked_with_active_booking_then_anonymizes(client, db_session):
    seed = _future_class(db_session, hours_until_start=48, student_count=1)
    student: User = seed["students"][0]
    booking: Booking = seed["bookings"][0]
    token = _token(client, student)

    blocked = client.delete("/profile/me", headers=auth_headers(token))
    assert blocked.status_code == 400

    assert client.post(f"/payments/bookings/{booking.id}/cancel", headers=auth_headers(token)).status_code == 200
    deleted = client.delete("/profile/me", headers=auth_headers(token))
    assert deleted.status_code == 200, deleted.text

    db_session.expire_all()
    user = db_session.get(User, student.id)
    assert user.is_active is False and user.full_name == "Tài khoản đã xóa"
    assert user.email.endswith("@deleted.econnect.invalid") and user.password_hash is None
    profile = db_session.query(StudentProfile).filter(StudentProfile.user_id == student.id).first()
    assert profile.bank_account_number is None
    # Lich su giao dich van con
    assert db_session.query(Payment).filter(Payment.booking_id == booking.id).count() >= 2
    assert login_user(client, email=student.email).status_code != 200


def test_teacher_with_upcoming_class_cannot_delete_account(client, db_session):
    seed = _future_class(db_session, hours_until_start=48, student_count=1)
    response = client.delete("/profile/me", headers=auth_headers(_token(client, seed["teacher"])))
    assert response.status_code == 400


def test_legal_pages_are_public(client):
    for path in ("/legal/terms", "/legal/privacy", "/legal/account-deletion"):
        response = client.get(path)
        assert response.status_code == 200
        assert "EConnect" in response.text


def test_class_view_by_id_for_student(client, db_session):
    seed = _future_class(db_session, hours_until_start=48, student_count=1)
    cls: Class = seed["class"]
    outsider = seed_user(db_session, role="student")
    registered = client.get(f"/classes/{cls.id}/view", headers=auth_headers(_token(client, seed["students"][0])))
    assert registered.status_code == 200 and registered.json()["is_registered"] is True
    other = client.get(f"/classes/{cls.id}/view", headers=auth_headers(_token(client, outsider)))
    assert other.status_code == 200 and other.json()["is_registered"] is False
    assert client.get(f"/classes/{uuid.uuid4()}/view", headers=auth_headers(_token(client, outsider))).status_code == 404


def test_admin_payment_issues_lists_latest_failed_refund_only(client, db_session):
    seed = _future_class(db_session, hours_until_start=48, student_count=2)
    cls: Class = seed["class"]
    first, second = seed["bookings"]
    now = datetime.now(timezone.utc)
    for booking, statuses in ((first, ["failed"]), (second, ["failed", "released"])):
        for offset, status in enumerate(statuses):
            db_session.add(
                Payment(
                    id=str(uuid.uuid4()),
                    booking_id=booking.id,
                    class_id=cls.id,
                    payer_user_id=cls.teacher_id,
                    payee_user_id=booking.student_id,
                    payment_type="refund_payout",
                    provider="payos",
                    amount=booking.tuition_amount,
                    status=status,
                    transaction_ref=f"RPO-{uuid.uuid4().hex[:10]}",
                    failure_reason="Sai so tai khoan" if status == "failed" else None,
                    created_at=now + timedelta(seconds=offset),
                )
            )
    db_session.commit()

    admin_payload, admin_response = create_admin_user(client)
    assert admin_response.status_code == 201
    admin_token = login_user(client, email=admin_payload["email"], password=admin_payload["password"]).json()["token"]
    response = client.get("/payments/admin/payment-issues", headers=auth_headers(admin_token))
    assert response.status_code == 200, response.text
    items = response.json()
    assert [(i["kind"], i["booking_id"]) for i in items] == [("student_refund", first.id)]
    assert items[0]["reason"] == "Sai so tai khoan"

    student_token = _token(client, seed["students"][0])
    assert client.get("/payments/admin/payment-issues", headers=auth_headers(student_token)).status_code == 403
