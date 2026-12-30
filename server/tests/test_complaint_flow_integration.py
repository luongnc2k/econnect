"""Luong khieu nai: hoc vien gui trong app, admin ghi nhan thay, moi booking chi khieu nai mot lan."""
from models.booking import Booking
from models.class_ import Class
from models.notification import Notification
from models.payment import Payment
from models.user import User
from tests.helpers import auth_headers, seed_student_profile, seed_user, login_user
from tests.test_complaint_payout_integration import (
    JOB_HEADERS,
    _admin_token,
    _bookings,
    _finish_class,
    _payouts,
    _student_token,
)
from tests.test_payment_race_integration import _seed_class


def _status(client, token, cls):
    response = client.get(f"/payments/classes/{cls.id}/my-complaint", headers=auth_headers(token))
    assert response.status_code == 200, response.text
    return response.json()


def _notifications(db, user_id, kind="dispute_opened"):
    db.expire_all()
    return db.query(Notification).filter(Notification.user_id == user_id, Notification.type == kind).all()


def test_student_complaint_status_follows_class_timeline(client, db_session):
    cls, _ = _seed_class(db_session, max_participants=2, confirmed=1)
    booking = _bookings(db_session, cls)[0]
    token = _student_token(client, db_session, booking)

    before = _status(client, token, cls)
    assert before["booking_id"] == booking.id
    assert before["status"] == "none" and before["can_complain"] is False
    assert "đã bắt đầu" in before["unavailable_reason"]
    early = client.post(
        f"/payments/bookings/{booking.id}/complaints",
        headers=auth_headers(token),
        json={"reason": "Chua hoc"},
    )
    assert early.status_code == 400

    _finish_class(db_session, cls, ended_minutes_ago=30)
    during = _status(client, token, cls)
    assert during["can_complain"] is True and during["unavailable_reason"] is None
    assert during["hotline"]

    _finish_class(db_session, cls, ended_minutes_ago=125)
    late = _status(client, token, cls)
    assert late["can_complain"] is False and "quá 2 giờ" in late["unavailable_reason"]


def test_unregistered_student_cannot_complain(client, db_session):
    cls, _ = _seed_class(db_session, max_participants=2, confirmed=1)
    outsider = seed_user(db_session, role="student")
    seed_student_profile(db_session, student_id=outsider.id)
    token = login_user(client, email=outsider.email).json()["token"]
    _finish_class(db_session, cls, ended_minutes_ago=10)

    status = _status(client, token, cls)
    assert status["booking_id"] is None and status["can_complain"] is False


def test_open_complaint_notifies_tutor_admin_and_blocks_second_complaint(client, db_session):
    admin_token = _admin_token(client)
    cls, teacher = _seed_class(db_session, max_participants=2, confirmed=2)
    _finish_class(db_session, cls, ended_minutes_ago=20)
    booking = _bookings(db_session, cls)[0]
    token = _student_token(client, db_session, booking)

    opened = client.post(
        f"/payments/bookings/{booking.id}/complaints",
        headers=auth_headers(token),
        json={"reason": "  Gia su khong den  "},
    )
    assert opened.status_code == 200, opened.text
    body = opened.json()
    assert body["status"] == "open" and body["can_complain"] is False
    assert body["reason"] == "Gia su khong den" and body["opened_by"] == "student"

    assert len(_notifications(db_session, teacher.id)) == 1
    assert len(_notifications(db_session, booking.student_id)) == 1
    listing = client.get("/payments/admin/complaints", headers=auth_headers(admin_token))
    assert listing.status_code == 200
    items = listing.json()
    assert [item["booking_id"] for item in items] == [booking.id]
    assert items[0]["class_code"].startswith("CLS-") and items[0]["reason"] == "Gia su khong den"
    admin = db_session.query(User).filter(User.role == "admin").one()
    assert len(_notifications(db_session, admin.id)) == 1

    again = client.post(
        f"/payments/bookings/{booking.id}/complaints",
        headers=auth_headers(token),
        json={"reason": "Lan nua"},
    )
    assert again.status_code == 409
    assert client.get("/payments/admin/complaints", headers=auth_headers(token)).status_code == 403


def test_rejected_complaint_keeps_reason_and_cannot_be_reopened(client, db_session):
    admin_token = _admin_token(client)
    cls, _ = _seed_class(db_session, max_participants=2, confirmed=2)
    _finish_class(db_session, cls, ended_minutes_ago=20)
    booking = _bookings(db_session, cls)[0]
    token = _student_token(client, db_session, booking)
    assert client.post(
        f"/payments/bookings/{booking.id}/complaints",
        headers=auth_headers(token),
        json={"reason": "Phong hoc on"},
    ).status_code == 200
    assert client.post(
        "/payments/complaints/resolve",
        headers=auth_headers(admin_token),
        json={"booking_id": booking.id, "is_valid": False, "note": "Gia su co mat du gio"},
    ).status_code == 200

    status = _status(client, token, cls)
    assert status["status"] == "resolved_rejected" and status["can_complain"] is False
    assert status["reason"] == "Phong hoc on"
    assert status["resolution_note"] == "Gia su co mat du gio" and status["resolved_at"]

    reopen = client.post(
        f"/payments/bookings/{booking.id}/complaints",
        headers=auth_headers(token),
        json={"reason": "Toi van khong dong y"},
    )
    assert reopen.status_code == 409
    db_session.expire_all()
    assert db_session.get(Class, cls.id).has_active_dispute is False


def test_admin_opens_complaint_from_hotline_after_window_until_payout(client, db_session):
    admin_token = _admin_token(client)
    cls, teacher = _seed_class(db_session, max_participants=2, confirmed=2)
    first, second = _bookings(db_session, cls)
    # Hoc vien goi hotline; admin ghi nhan khi da qua 2 gio nhung job chua chi tra
    _finish_class(db_session, cls, ended_minutes_ago=130)

    opened = client.post(
        f"/payments/admin/bookings/{first.id}/complaints",
        headers=auth_headers(admin_token),
        json={"reason": "Hoc vien goi hotline: gia su ve som 30 phut"},
    )
    assert opened.status_code == 200, opened.text
    assert opened.json()["active_disputes"] == 1
    db_session.expire_all()
    assert db_session.get(Booking, first.id).complaint_opened_by == "admin"
    assert len(_notifications(db_session, teacher.id)) == 1

    assert client.post("/payments/jobs/release-eligible-payouts", headers=JOB_HEADERS).status_code == 200
    assert _payouts(db_session, cls) == []

    # Hoc vien khong tu gui duoc nua (qua han) nhung van thay trang thai
    status = _status(client, _student_token(client, db_session, first), cls)
    assert status["status"] == "open" and status["opened_by"] == "admin"

    assert client.post(
        "/payments/complaints/resolve",
        headers=auth_headers(admin_token),
        json={"booking_id": first.id, "is_valid": True, "note": "Xac minh dung"},
    ).status_code == 200
    assert client.post("/payments/jobs/release-eligible-payouts", headers=JOB_HEADERS).status_code == 200
    payouts = _payouts(db_session, cls)
    assert len(payouts) == 1 and payouts[0].amount == second.tuition_amount

    # Lop da chi tra: admin khong mo khieu nai moi duoc
    late = client.post(
        f"/payments/admin/bookings/{second.id}/complaints",
        headers=auth_headers(admin_token),
        json={"reason": "Goi qua muon"},
    )
    assert late.status_code == 400
    refunds = db_session.query(Payment).filter(Payment.class_id == cls.id, Payment.payment_type == "refund").count()
    assert refunds == 1


def test_student_cannot_use_admin_complaint_endpoint(client, db_session):
    cls, _ = _seed_class(db_session, max_participants=2, confirmed=1)
    booking = _bookings(db_session, cls)[0]
    _finish_class(db_session, cls, ended_minutes_ago=10)
    response = client.post(
        f"/payments/admin/bookings/{booking.id}/complaints",
        headers=auth_headers(_student_token(client, db_session, booking)),
        json={"reason": "Tu mo"},
    )
    assert response.status_code == 403
    db_session.expire_all()
    assert db_session.get(Booking, booking.id).complaint_status == "none"
