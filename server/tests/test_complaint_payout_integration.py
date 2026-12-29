"""Khieu nai sau buoi hoc va so tien chi cho gia su / hoan cho hoc vien."""
from datetime import datetime, timedelta, timezone

from models.booking import Booking
from models.class_ import Class
from models.notification import Notification
from models.payment import Payment
from models.user import User
from tests.helpers import auth_headers, create_admin_user, login_user
from tests.test_payment_race_integration import TUITION, _seed_class

JOB_HEADERS = {"x-job-secret": "test-job-secret"}


def _finish_class(db, cls: Class, *, ended_minutes_ago: int) -> None:
    end = datetime.now(timezone.utc) - timedelta(minutes=ended_minutes_ago)
    db.query(Class).filter(Class.id == cls.id).update(
        {Class.start_time: end - timedelta(hours=1), Class.end_time: end}
    )
    db.commit()


def _student_token(client, db, booking: Booking) -> str:
    email = db.get(User, booking.student_id).email
    return login_user(client, email=email).json()["token"]


def _admin_token(client) -> str:
    payload, response = create_admin_user(client)
    assert response.status_code == 201
    return login_user(client, email=payload["email"], password=payload["password"]).json()["token"]


def _payouts(db, cls: Class) -> list[Payment]:
    db.expire_all()
    return db.query(Payment).filter(Payment.class_id == cls.id, Payment.payment_type == "payout").all()


def _bookings(db, cls: Class) -> list[Booking]:
    return db.query(Booking).filter(Booking.class_id == cls.id).order_by(Booking.booked_at).all()


def test_valid_complaint_refunds_only_that_student_and_tutor_gets_the_rest(client, db_session):
    cls, teacher = _seed_class(db_session, max_participants=3, confirmed=3)
    _finish_class(db_session, cls, ended_minutes_ago=30)
    complainer = _bookings(db_session, cls)[0]

    opened = client.post(
        f"/payments/bookings/{complainer.id}/complaints",
        headers=auth_headers(_student_token(client, db_session, complainer)),
        json={"reason": "Gia su den muon 40 phut"},
    )
    assert opened.status_code == 200, opened.text

    # Con khieu nai mo: chua duoc chi tra (ke ca khi da qua 2 gio)
    _finish_class(db_session, cls, ended_minutes_ago=180)
    assert client.post("/payments/jobs/release-eligible-payouts", headers=JOB_HEADERS).status_code == 200
    assert _payouts(db_session, cls) == []

    resolved = client.post(
        "/payments/complaints/resolve",
        headers=auth_headers(_admin_token(client)),
        json={"booking_id": complainer.id, "is_valid": True, "note": "Xac nhan gia su den muon"},
    )
    assert resolved.status_code == 200, resolved.text
    db_session.expire_all()
    refreshed = db_session.get(Booking, complainer.id)
    assert refreshed.status == "refunded" and refreshed.complaint_status == "resolved_valid"
    refund = (
        db_session.query(Payment)
        .filter(Payment.booking_id == complainer.id, Payment.payment_type == "refund")
        .one()
    )
    assert refund.amount == TUITION and refund.payee_user_id == complainer.student_id
    assert db_session.get(Class, cls.id).tutor_payout_status == "pending"

    assert client.post("/payments/jobs/release-eligible-payouts", headers=JOB_HEADERS).status_code == 200
    payouts = _payouts(db_session, cls)
    assert len(payouts) == 1
    assert payouts[0].amount == TUITION * 2
    assert payouts[0].payee_user_id == teacher.id

    # Chay lai job khong chi them lan nua
    assert client.post("/payments/jobs/release-eligible-payouts", headers=JOB_HEADERS).status_code == 200
    assert len(_payouts(db_session, cls)) == 1
    types = {
        n.user_id
        for n in db_session.query(Notification).filter(Notification.type == "dispute_resolved").all()
    }
    assert {complainer.student_id, teacher.id} <= types


def test_rejected_complaint_pays_the_tutor_in_full(client, db_session):
    cls, teacher = _seed_class(db_session, max_participants=2, confirmed=2)
    _finish_class(db_session, cls, ended_minutes_ago=30)
    complainer = _bookings(db_session, cls)[0]
    assert client.post(
        f"/payments/bookings/{complainer.id}/complaints",
        headers=auth_headers(_student_token(client, db_session, complainer)),
        json={"reason": "Khong hai long"},
    ).status_code == 200

    assert client.post(
        "/payments/complaints/resolve",
        headers=auth_headers(_admin_token(client)),
        json={"booking_id": complainer.id, "is_valid": False, "note": "Buoi hoc dien ra dung mo ta"},
    ).status_code == 200
    _finish_class(db_session, cls, ended_minutes_ago=180)
    assert client.post("/payments/jobs/release-eligible-payouts", headers=JOB_HEADERS).status_code == 200

    payouts = _payouts(db_session, cls)
    assert len(payouts) == 1 and payouts[0].amount == TUITION * 2
    assert db_session.query(Payment).filter(Payment.class_id == cls.id, Payment.payment_type == "refund").count() == 0


def test_valid_complaint_of_the_only_student_withholds_payout(client, db_session):
    cls, _ = _seed_class(db_session, max_participants=2, confirmed=1)
    _finish_class(db_session, cls, ended_minutes_ago=10)
    only = _bookings(db_session, cls)[0]
    assert client.post(
        f"/payments/bookings/{only.id}/complaints",
        headers=auth_headers(_student_token(client, db_session, only)),
        json={"reason": "Lop khong dien ra"},
    ).status_code == 200
    assert client.post(
        "/payments/complaints/resolve",
        headers=auth_headers(_admin_token(client)),
        json={"booking_id": only.id, "is_valid": True},
    ).status_code == 200

    db_session.expire_all()
    assert db_session.get(Class, cls.id).tutor_payout_status == "withheld"
    _finish_class(db_session, cls, ended_minutes_ago=180)
    assert client.post("/payments/jobs/release-eligible-payouts", headers=JOB_HEADERS).status_code == 200
    assert _payouts(db_session, cls) == []


def test_complaint_rules(client, db_session):
    cls, _ = _seed_class(db_session, max_participants=2, confirmed=2)
    first, second = _bookings(db_session, cls)
    _finish_class(db_session, cls, ended_minutes_ago=121)

    late = client.post(
        f"/payments/bookings/{first.id}/complaints",
        headers=auth_headers(_student_token(client, db_session, first)),
        json={"reason": "Qua han"},
    )
    assert late.status_code == 400

    _finish_class(db_session, cls, ended_minutes_ago=30)
    not_owner = client.post(
        f"/payments/bookings/{first.id}/complaints",
        headers=auth_headers(_student_token(client, db_session, second)),
        json={"reason": "Khong phai cua toi"},
    )
    assert not_owner.status_code == 403
    blank = client.post(
        f"/payments/bookings/{first.id}/complaints",
        headers=auth_headers(_student_token(client, db_session, first)),
        json={"reason": "   "},
    )
    assert blank.status_code == 422
    # Hoc vien khong tu xu ly khieu nai
    assert client.post(
        "/payments/complaints/resolve",
        headers=auth_headers(_student_token(client, db_session, first)),
        json={"booking_id": first.id, "is_valid": True},
    ).status_code == 403
