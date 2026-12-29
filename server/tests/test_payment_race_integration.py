"""Tranh chap cho cuoi va xac nhan thanh toan lap lai.

Quy tac: khong giu cho luc bam dang ky. Cho thuoc ve thanh toan duoc server
xac nhan truoc (webhook payOS / tra cuu trang thai). Thanh toan den sau khi
lop da du duoc hoan tien tu dong, hoc vien nhan thong bao, va giao dich tra ve
refund_kind = "class_full". Gia su chi nhan tien cua cac booking da xac nhan.
"""
import threading
import uuid
from datetime import datetime, timedelta, timezone
from decimal import Decimal

from database import SessionLocal
from models.booking import Booking
from models.class_ import Class
from models.notification import Notification
from models.payment import Payment
from pydantic_schemas.payment import calculate_creation_fee, calculate_student_tuition
from routes import payments as payments_routes
from tests.helpers import (
    auth_headers,
    create_learning_location,
    create_topic,
    login_user,
    seed_student_profile,
    seed_teacher_profile,
    seed_user,
)

TUITION = Decimal("150000")


def _seed_class(db, *, max_participants: int, confirmed: int) -> tuple[Class, object]:
    teacher = seed_user(db, role="teacher")
    seed_teacher_profile(db, teacher_id=teacher.id, bank_account_holder=teacher.full_name)
    topic = create_topic(db)
    start = datetime.now(timezone.utc) + timedelta(days=2)
    price = TUITION * max_participants
    cls = Class(
        id=str(uuid.uuid4()),
        teacher_id=teacher.id,
        topic_id=topic.id,
        topic=topic.name,
        title="Race Class",
        level="beginner",
        location_name="Cafe",
        location_address="1 Pho Hue, Hai Bà Trưng, Hà Nội",
        start_time=start,
        end_time=start + timedelta(hours=1),
        min_participants=1,
        max_participants=max_participants,
        current_participants=0,
        price=price,
        creation_fee_amount=calculate_creation_fee(price),
        creation_payment_status="paid",
        status="scheduled",
    )
    db.add(cls)
    db.commit()
    for _ in range(confirmed):
        booking, payment = _pending_booking(db, cls)
        payments_routes._process_payment_result(db=db, transaction_ref=payment.transaction_ref, is_success=True)
    db.refresh(cls)
    assert cls.current_participants == confirmed
    return cls, teacher


def _pending_booking(db, cls: Class) -> tuple[Booking, Payment]:
    student = seed_user(db, role="student")
    seed_student_profile(db, student_id=student.id, bank_account_holder=student.full_name)
    tuition = calculate_student_tuition(cls.price, cls.max_participants)
    booking = Booking(
        id=str(uuid.uuid4()),
        class_id=cls.id,
        student_id=student.id,
        status="payment_pending",
        payment_status="pending",
        payment_method="payos",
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
        provider="payos",
        amount=tuition,
        status="pending",
        transaction_ref=f"TUI-{uuid.uuid4().hex[:12].upper()}",
    )
    booking.payment_reference = payment.transaction_ref
    db.add(booking)
    db.add(payment)
    db.commit()
    return booking, payment


def _confirm_in_new_session(transaction_ref: str, results: list, errors: list, barrier: threading.Barrier):
    session = SessionLocal()
    try:
        barrier.wait(timeout=10)
        result = payments_routes._process_payment_result(
            db=session, transaction_ref=transaction_ref, is_success=True
        )
        results.append((transaction_ref, result.status, result.refund_kind))
    except Exception as exc:  # pragma: no cover - surfaced by the assertion below
        errors.append(exc)
    finally:
        session.close()


def test_stale_session_cannot_take_the_last_seat(db_session):
    """Phien da doc lop truoc khi bi khoa phai doc lai si so sau khi khoa."""
    cls, _ = _seed_class(db_session, max_participants=2, confirmed=1)
    _, payment_a = _pending_booking(db_session, cls)
    booking_b, payment_b = _pending_booking(db_session, cls)

    # Phien B nap san lop (1/2) va booking vao bo nho truoc khi A xac nhan
    stale = SessionLocal()
    try:
        stale.query(Class).filter(Class.id == cls.id).one()
        stale.query(Booking).filter(Booking.id == booking_b.id).one()

        other = SessionLocal()
        try:
            payments_routes._process_payment_result(db=other, transaction_ref=payment_a.transaction_ref, is_success=True)
        finally:
            other.close()

        result_b = payments_routes._process_payment_result(
            db=stale, transaction_ref=payment_b.transaction_ref, is_success=True
        )
    finally:
        stale.close()

    assert result_b.status == "refunded"
    assert result_b.refund_kind == "class_full"
    db_session.expire_all()
    assert db_session.get(Class, cls.id).current_participants == 2
    refreshed_b = db_session.get(Booking, booking_b.id)
    assert refreshed_b.status == "refunded" and refreshed_b.escrow_status == "refunded"
    notice = (
        db_session.query(Notification)
        .filter(Notification.user_id == booking_b.student_id, Notification.type == "refund_issued")
        .one()
    )
    assert "Lớp đã đủ học viên" in notice.body


def test_two_students_paying_for_the_last_seat_at_the_same_time(client, db_session):
    cls, teacher = _seed_class(db_session, max_participants=3, confirmed=2)
    pairs = [_pending_booking(db_session, cls) for _ in range(2)]
    results: list = []
    errors: list = []
    barrier = threading.Barrier(2)
    threads = [
        threading.Thread(target=_confirm_in_new_session, args=(payment.transaction_ref, results, errors, barrier))
        for _, payment in pairs
    ]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(timeout=30)

    assert not errors, errors
    assert sorted(status for _, status, _ in results) == ["paid", "refunded"]
    refunded = [ref for ref, status, kind in results if status == "refunded"]
    assert [kind for _, status, kind in results if status == "refunded"] == ["class_full"]

    db_session.expire_all()
    assert db_session.get(Class, cls.id).current_participants == 3
    bookings = db_session.query(Booking).filter(Booking.class_id == cls.id).all()
    assert sum(1 for b in bookings if b.status == "confirmed") == 3
    assert sum(1 for b in bookings if b.status == "refunded") == 1
    # Hoan dung so tien cho dung hoc vien bi tu choi
    refund = (
        db_session.query(Payment)
        .filter(Payment.class_id == cls.id, Payment.payment_type == "refund")
        .one()
    )
    loser = next(b for b in bookings if b.payment_reference == refunded[0])
    assert refund.payee_user_id == loser.student_id
    assert refund.amount == TUITION

    # Hoc vien den sau thay giao dich "lop vua du" khi tra cuu
    loser_token = login_user(client, email=db_session.get(type(teacher), loser.student_id).email).json()["token"]
    looked_up = client.get(f"/payments/transactions/{refunded[0]}", headers=auth_headers(loser_token))
    assert looked_up.status_code == 200
    assert looked_up.json()["refund_kind"] == "class_full"

    # Sau buoi hoc, gia su chi nhan hoc phi cua 3 booking da xac nhan
    db_session.query(Class).filter(Class.id == cls.id).update(
        {
            Class.start_time: datetime.now(timezone.utc) - timedelta(hours=4),
            Class.end_time: datetime.now(timezone.utc) - timedelta(hours=3),
        }
    )
    db_session.commit()
    released = client.post("/payments/jobs/release-eligible-payouts", headers={"x-job-secret": "test-job-secret"})
    assert released.status_code == 200, released.text
    db_session.expire_all()
    payout = (
        db_session.query(Payment)
        .filter(Payment.class_id == cls.id, Payment.payment_type == "payout")
        .one()
    )
    assert payout.amount == TUITION * 3
    assert payout.payee_user_id == teacher.id


def test_duplicate_confirmations_of_one_payment_count_once(db_session):
    cls, _ = _seed_class(db_session, max_participants=4, confirmed=0)
    booking, payment = _pending_booking(db_session, cls)
    results: list = []
    errors: list = []
    barrier = threading.Barrier(3)
    threads = [
        threading.Thread(target=_confirm_in_new_session, args=(payment.transaction_ref, results, errors, barrier))
        for _ in range(3)
    ]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(timeout=30)

    assert not errors, errors
    assert [status for _, status, _ in results] == ["paid", "paid", "paid"]
    db_session.expire_all()
    assert db_session.get(Class, cls.id).current_participants == 1
    assert db_session.get(Booking, booking.id).status == "confirmed"
    assert db_session.query(Payment).filter(Payment.class_id == cls.id, Payment.payment_type == "refund").count() == 0


def test_join_request_is_rejected_when_class_is_already_full(client, db_session):
    cls, _ = _seed_class(db_session, max_participants=1, confirmed=1)
    late_student = seed_user(db_session, role="student")
    seed_student_profile(db_session, student_id=late_student.id, bank_account_holder=late_student.full_name)
    token = login_user(client, email=late_student.email).json()["token"]

    response = client.post(f"/payments/classes/{cls.id}/join/request", headers=auth_headers(token), json={})

    assert response.status_code == 409
    assert "đủ học viên" in response.json()["detail"]
    assert db_session.query(Booking).filter(Booking.student_id == late_student.id).count() == 0


def test_failed_then_successful_callbacks_do_not_double_charge(db_session):
    """Giao dich da that bai thi callback thanh cong den sau khong lam thay doi gi."""
    cls, _ = _seed_class(db_session, max_participants=2, confirmed=0)
    booking, payment = _pending_booking(db_session, cls)
    payments_routes._process_payment_result(db=db_session, transaction_ref=payment.transaction_ref, is_success=False)
    again = payments_routes._process_payment_result(db=db_session, transaction_ref=payment.transaction_ref, is_success=True)

    assert again.status == "failed"
    db_session.expire_all()
    assert db_session.get(Class, cls.id).current_participants == 0
    assert db_session.get(Booking, booking.id).status == "cancelled"
