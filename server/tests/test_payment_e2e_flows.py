"""Kiem tra toan bo vong doi tien cua mot lop qua API (cong thanh toan gia lap).

Moi kich ban di tu tao lop -> dang ky -> huy/khieu nai -> chi tra, va cuoi cung
doi soat: tien hoc vien da tra = tien chi cho gia su + tien hoan cho hoc vien
+ tien con giu. Khong dong tien nao bi chi hai lan.
"""

from datetime import datetime, timedelta, timezone
from decimal import Decimal

import routes.payments as payments_routes
from models.booking import Booking
from models.class_ import Class
from models.payment import Payment
from models.student_profile import StudentProfile
from models.teacher_profile import TeacherProfile
from payment_gateways import PaymentGatewayError, ProviderVerificationResult
from tests.helpers import (
    auth_headers,
    create_admin_user,
    create_learning_location,
    login_user,
    signup_user,
)

JOB = {"x-job-secret": "test-job-secret"}


def _login(client, role: str, name: str) -> dict:
    payload, response = signup_user(client, role=role, with_bank_account=True, full_name=name)
    assert response.status_code == 201, response.text
    body = login_user(client, email=payload["email"]).json()
    return {"token": body["token"], "id": body["user"]["id"], "email": payload["email"]}


def _admin(client) -> str:
    payload, response = create_admin_user(client)
    assert response.status_code == 201, response.text
    return login_user(client, email=payload["email"]).json()["token"]


def _pay(client, transaction_ref: str, status: str = "success"):
    response = client.post(
        "/payments/callback",
        json={"transaction_ref": transaction_ref, "status": status},
    )
    assert response.status_code == 200, response.text
    return response.json()


def _create_class(
    client,
    db,
    teacher: dict,
    *,
    price: str = "300000",
    min_participants: int = 2,
    max_participants: int = 3,
    start_in: timedelta = timedelta(days=2),
) -> str:
    location = create_learning_location(db)
    start = datetime.now(timezone.utc) + start_in
    response = client.post(
        "/payments/class-creation/request",
        headers=auth_headers(teacher["token"]),
        json={
            "class_payload": {
                "topic": "Speaking",
                "title": "Lop doi soat tien",
                "description": "E2E",
                "level": "beginner",
                "location_id": location.id,
                "start_time": start.isoformat(),
                "end_time": (start + timedelta(hours=1)).isoformat(),
                "min_participants": min_participants,
                "max_participants": max_participants,
                "price": price,
            }
        },
    )
    assert response.status_code == 201, response.text
    body = response.json()
    paid = _pay(client, body["transaction_ref"])
    assert paid["class_status"] == "scheduled"
    return body["class_id"]


def _join(client, student: dict, class_id: str, *, pay: str | None = "success") -> dict:
    response = client.post(
        f"/payments/classes/{class_id}/join/request",
        headers=auth_headers(student["token"]),
        json={},
    )
    assert response.status_code == 201, response.text
    body = response.json()
    if pay:
        body = _pay(client, body["transaction_ref"], pay)
    return body


def _move_class_to_past(db, class_id: str, *, ended_hours_ago: float = 3) -> None:
    cls = db.get(Class, class_id)
    cls.end_time = datetime.now(timezone.utc) - timedelta(hours=ended_hours_ago)
    cls.start_time = cls.end_time - timedelta(hours=1)
    db.commit()


def _money(db, class_id: str) -> dict[str, Decimal]:
    """Tong tien theo loai cho mot lop (chi dem giao dich thanh cong)."""
    db.expire_all()
    rows = db.query(Payment).filter(Payment.class_id == class_id).all()

    def total(payment_type: str, statuses: set[str]) -> Decimal:
        return sum(
            (Decimal(p.amount) for p in rows if p.payment_type == payment_type and p.status in statuses),
            Decimal("0"),
        )

    return {
        "tuition_collected": total("tuition", {"paid", "disputed", "released", "refunded"}),
        "tuition_held": total("tuition", {"paid", "disputed"}),
        "tuition_refunded": total("tuition", {"refunded"}),
        "tutor_paid": total("payout", {"released"}),
        "tutor_payout_rows": Decimal(
            len([p for p in rows if p.payment_type == "payout" and p.status == "released"])
        ),
        "student_refund_paid": total("refund_payout", {"released"}),
        "creation_fee_refund_paid": total("creation_fee_refund_payout", {"released"}),
    }


def _assert_conserved(money: dict[str, Decimal]) -> None:
    # Moi dong hoc phi thu vao: hoac dang giu, hoac da chi cho gia su, hoac da hoan.
    assert money["tuition_collected"] == (
        money["tuition_held"] + money["tutor_paid"] + money["student_refund_paid"]
    ), money
    assert money["tuition_refunded"] == money["student_refund_paid"], money
    assert money["tutor_payout_rows"] <= 1, money


def test_full_lifecycle_payout_excludes_cancelled_student_and_jobs_are_idempotent(client, db_session):
    teacher = _login(client, "teacher", "Tutor Full")
    students = [_login(client, "student", f"Student {i}") for i in range(3)]
    class_id = _create_class(client, db_session, teacher)
    bookings = [_join(client, s, class_id) for s in students]
    assert all(b["booking_status"] == "confirmed" for b in bookings)
    tuition = Decimal("100000")

    confirm = client.post(
        f"/payments/classes/{class_id}/confirm-teaching",
        headers=auth_headers(teacher["token"]),
    )
    assert confirm.status_code == 200, confirm.text

    cancel = client.post(
        f"/payments/bookings/{bookings[2]['booking_id']}/cancel",
        headers=auth_headers(students[2]["token"]),
    )
    assert cancel.status_code == 200, cancel.text
    money = _money(db_session, class_id)
    assert money["student_refund_paid"] == tuition
    assert money["tuition_held"] == tuition * 2
    _assert_conserved(money)

    # Chua qua 2 gio sau khi ket thuc: job khong duoc chi.
    _move_class_to_past(db_session, class_id, ended_hours_ago=1)
    client.post("/payments/jobs/release-eligible-payouts", headers=JOB)
    assert _money(db_session, class_id)["tutor_paid"] == 0

    _move_class_to_past(db_session, class_id, ended_hours_ago=3)
    for _ in range(3):
        assert client.post("/payments/jobs/release-eligible-payouts", headers=JOB).status_code == 200
        assert client.post("/payments/jobs/sync-payout-statuses", headers=JOB).status_code == 200

    money = _money(db_session, class_id)
    assert money["tutor_paid"] == tuition * 2
    assert money["tutor_payout_rows"] == 1
    assert money["tuition_held"] == 0
    _assert_conserved(money)
    db_session.expire_all()
    cls = db_session.get(Class, class_id)
    assert (cls.status, cls.tutor_payout_status) == ("completed", "paid")
    assert Decimal(cls.tutor_payout_amount) == tuition * 2

    # Webhook gui lai sau khi da chi: khong doi gi.
    for booking in bookings:
        _pay(client, booking["transaction_ref"])
    assert _money(db_session, class_id) == money


def test_refund_retry_after_re_registration_pays_the_second_refund(client, db_session):
    teacher = _login(client, "teacher", "Tutor Rejoin")
    student = _login(client, "student", "Student Rejoin")
    class_id = _create_class(client, db_session, teacher, min_participants=1)

    first = _join(client, student, class_id)
    cancel = client.post(
        f"/payments/bookings/{first['booking_id']}/cancel",
        headers=auth_headers(student["token"]),
    )
    assert cancel.status_code == 200, cancel.text
    second = _join(client, student, class_id)
    assert second["booking_id"] == first["booking_id"]
    assert second["booking_status"] == "confirmed"

    # Tai khoan nhan hoan tien bi loi luc gia su huy lop -> lenh hoan that bai.
    profile = db_session.query(StudentProfile).filter(StudentProfile.user_id == student["id"]).one()
    profile.bank_account_number = ""
    db_session.commit()
    cancelled = client.post(
        f"/payments/classes/{class_id}/cancel",
        headers=auth_headers(teacher["token"]),
        json={"reason": "Gia su om"},
    )
    assert cancelled.status_code == 200, cancelled.text
    assert _money(db_session, class_id)["student_refund_paid"] == Decimal("100000")

    admin = _admin(client)
    issues = client.get("/payments/admin/payment-issues", headers=auth_headers(admin)).json()
    assert [i["kind"] for i in issues] == ["student_refund"]

    profile.bank_account_number = "1234567890"
    db_session.commit()
    retry = client.post(
        f"/payments/bookings/{first['booking_id']}/retry-refund",
        headers=auth_headers(admin),
    )
    assert retry.status_code == 200, retry.text
    assert retry.json()["status"] == "released"

    money = _money(db_session, class_id)
    assert money["student_refund_paid"] == Decimal("200000")
    _assert_conserved(money)
    assert client.get("/payments/admin/payment-issues", headers=auth_headers(admin)).json() == []

    # Bam thu lai lan nua: khong hoan them.
    again = client.post(
        f"/payments/bookings/{first['booking_id']}/retry-refund",
        headers=auth_headers(admin),
    )
    assert again.status_code == 200
    assert _money(db_session, class_id)["student_refund_paid"] == Decimal("200000")


def test_sync_job_survives_payos_errors_and_keeps_processing_other_payouts(
    client, db_session, monkeypatch
):
    teacher = _login(client, "teacher", "Tutor Sync")
    student = _login(client, "student", "Student Sync")
    class_id = _create_class(client, db_session, teacher, min_participants=1)
    booking = _join(client, student, class_id)
    _move_class_to_past(db_session, class_id)

    processing = payments_routes.ProviderPayoutResult(
        provider="payos",
        provider_order_id="po-1",
        provider_transaction_id=None,
        local_status="processing",
        payout_status="processing",
        provider_status="PROCESSING",
        raw_payload="{}",
        message="dang xu ly",
    )
    monkeypatch.setattr(payments_routes, "create_provider_payout", lambda **_: processing)
    assert client.post("/payments/jobs/release-eligible-payouts", headers=JOB).status_code == 200
    # Hoc vien khac tu huy o lop khac -> lenh hoan dang xu ly
    other_class = _create_class(client, db_session, teacher, min_participants=1)
    other = _join(client, student, other_class)
    assert client.post(
        f"/payments/bookings/{other['booking_id']}/cancel",
        headers=auth_headers(student["token"]),
    ).status_code == 200

    def flaky(provider, provider_order_id):
        raise PaymentGatewayError("payOS timeout")

    monkeypatch.setattr(payments_routes, "fetch_provider_payout_status", flaky)
    response = client.post("/payments/jobs/sync-payout-statuses", headers=JOB)
    assert response.status_code == 200, response.text
    statuses = [item["status"] for item in response.json()["synced"]]
    assert statuses == ["error", "error"]

    monkeypatch.setattr(
        payments_routes,
        "fetch_provider_payout_status",
        lambda provider, provider_order_id: payments_routes.ProviderPayoutResult(
            **{**processing.__dict__, "local_status": "released", "payout_status": "paid"}
        ),
    )
    response = client.post("/payments/jobs/sync-payout-statuses", headers=JOB)
    assert response.status_code == 200, response.text
    money = _money(db_session, class_id)
    assert money["tutor_paid"] == Decimal("100000")
    _assert_conserved(money)
    _assert_conserved(_money(db_session, other_class))
    assert booking["booking_status"] == "confirmed"


def test_creation_fee_refund_failure_is_listed_for_admin_and_can_be_retried(client, db_session):
    teacher = _login(client, "teacher", "Tutor Underfilled")
    student = _login(client, "student", "Student Underfilled")
    class_id = _create_class(client, db_session, teacher, min_participants=2)
    _join(client, student, class_id)

    profile = db_session.query(TeacherProfile).filter(TeacherProfile.user_id == teacher["id"]).one()
    profile.bank_account_number = ""
    cls = db_session.get(Class, class_id)
    cls.start_time = datetime.now(timezone.utc) + timedelta(hours=2)
    cls.end_time = cls.start_time + timedelta(hours=1)
    db_session.commit()

    job = client.post("/payments/jobs/cancel-underfilled-classes", headers=JOB)
    assert job.json()["cancelled_class_ids"] == [class_id]
    money = _money(db_session, class_id)
    assert money["student_refund_paid"] == Decimal("100000")
    _assert_conserved(money)
    db_session.expire_all()
    assert db_session.get(Class, class_id).creation_payment_status == "refund_failed"

    admin = _admin(client)
    issues = client.get("/payments/admin/payment-issues", headers=auth_headers(admin)).json()
    assert [(i["kind"], i["class_id"], i["amount"]) for i in issues] == [
        ("creation_fee_refund", class_id, "30000")
    ]

    profile.bank_account_number = "0123456789"
    db_session.commit()
    retry = client.post(
        f"/payments/classes/{class_id}/retry-creation-fee-refund",
        headers=auth_headers(admin),
    )
    assert retry.status_code == 200, retry.text
    assert _money(db_session, class_id)["creation_fee_refund_paid"] == Decimal("30000")
    assert client.get("/payments/admin/payment-issues", headers=auth_headers(admin)).json() == []


def test_abandoned_checkout_does_not_block_registering_again(client, db_session, monkeypatch):
    teacher = _login(client, "teacher", "Tutor Abandon")
    student = _login(client, "student", "Student Abandon")
    class_id = _create_class(client, db_session, teacher)
    abandoned = _join(client, student, class_id, pay=None)

    # payOS bao link da het han (15 phut) -> dang ky lai duoc, khong bi ket 409.
    monkeypatch.setattr(
        payments_routes,
        "fetch_provider_payment_status",
        lambda provider, order_id: ProviderVerificationResult(
            transaction_ref=order_id,
            is_success=False,
            provider_transaction_id=None,
            raw_payload="{}",
            message="Link thanh toan payOS da het han",
            provider_status="EXPIRED",
        ),
    )
    retry = _join(client, student, class_id)
    assert retry["booking_status"] == "confirmed"
    db_session.expire_all()
    old = db_session.query(Payment).filter(Payment.transaction_ref == abandoned["transaction_ref"]).one()
    assert old.status == "failed"
    _assert_conserved(_money(db_session, class_id))


def test_pending_checkout_still_open_keeps_blocking_a_second_payment(client, db_session, monkeypatch):
    teacher = _login(client, "teacher", "Tutor Pending")
    student = _login(client, "student", "Student Pending")
    class_id = _create_class(client, db_session, teacher)
    _join(client, student, class_id, pay=None)
    monkeypatch.setattr(
        payments_routes,
        "fetch_provider_payment_status",
        lambda provider, order_id: ProviderVerificationResult(
            transaction_ref=order_id,
            is_success=False,
            provider_transaction_id=None,
            raw_payload="{}",
            message="Dang cho",
            provider_status="PENDING",
        ),
    )
    response = client.post(
        f"/payments/classes/{class_id}/join/request",
        headers=auth_headers(student["token"]),
        json={},
    )
    assert response.status_code == 409


def test_payment_completed_after_class_cancelled_is_refunded_once(client, db_session):
    teacher = _login(client, "teacher", "Tutor Late")
    student = _login(client, "student", "Student Late")
    class_id = _create_class(client, db_session, teacher)
    pending = _join(client, student, class_id, pay=None)

    assert client.post(
        f"/payments/classes/{class_id}/cancel",
        headers=auth_headers(teacher["token"]),
        json={"reason": "Doi lich"},
    ).status_code == 200

    result = _pay(client, pending["transaction_ref"])
    assert result["booking_status"] == "refunded"
    for _ in range(2):
        _pay(client, pending["transaction_ref"])
    money = _money(db_session, class_id)
    assert money["student_refund_paid"] == Decimal("100000")
    _assert_conserved(money)
    db_session.expire_all()
    assert db_session.get(Class, class_id).current_participants == 0


def test_valid_complaint_refunds_one_student_and_tutor_gets_the_rest(client, db_session):
    teacher = _login(client, "teacher", "Tutor Complaint")
    a = _login(client, "student", "Student A")
    b = _login(client, "student", "Student B")
    class_id = _create_class(client, db_session, teacher)
    booking_a = _join(client, a, class_id)
    _join(client, b, class_id)

    cls = db_session.get(Class, class_id)
    cls.start_time = datetime.now(timezone.utc) - timedelta(minutes=30)
    cls.end_time = cls.start_time + timedelta(hours=1)
    db_session.commit()
    complaint = client.post(
        f"/payments/bookings/{booking_a['booking_id']}/complaints",
        headers=auth_headers(a["token"]),
        json={"reason": "Gia su khong den"},
    )
    assert complaint.status_code == 200, complaint.text

    _move_class_to_past(db_session, class_id)
    client.post("/payments/jobs/release-eligible-payouts", headers=JOB)
    assert _money(db_session, class_id)["tutor_paid"] == 0  # dang khieu nai: giu tien

    admin = _admin(client)
    resolved = client.post(
        "/payments/complaints/resolve",
        headers=auth_headers(admin),
        json={"booking_id": booking_a["booking_id"], "is_valid": True, "note": "Dung"},
    )
    assert resolved.status_code == 200, resolved.text
    client.post("/payments/jobs/release-eligible-payouts", headers=JOB)
    client.post("/payments/jobs/release-eligible-payouts", headers=JOB)

    money = _money(db_session, class_id)
    assert money["student_refund_paid"] == Decimal("100000")
    assert money["tutor_paid"] == Decimal("100000")
    _assert_conserved(money)


def test_rounding_keeps_each_tuition_a_whole_dong_and_never_over_collects(client, db_session):
    teacher = _login(client, "teacher", "Tutor Rounding")
    class_id = _create_class(client, db_session, teacher, price="100000", max_participants=3)
    students = [_login(client, "student", f"R{i}") for i in range(3)]
    for s in students:
        _join(client, s, class_id)
    money = _money(db_session, class_id)
    assert money["tuition_collected"] == Decimal("99999")
    assert money["tuition_collected"] <= Decimal("100000")
    # Lop day: hoc vien thu 4 bi tu choi truoc khi tao link thanh toan
    extra = _login(client, "student", "R extra")
    full = client.post(
        f"/payments/classes/{class_id}/join/request",
        headers=auth_headers(extra["token"]),
        json={},
    )
    assert full.status_code == 409
    assert db_session.query(Booking).filter(Booking.class_id == class_id).count() == 3


def _run_parallel(*calls):
    """Chay cac ham (moi ham nhan mot session rieng) cung luc."""
    import threading

    from database import SessionLocal

    barrier = threading.Barrier(len(calls))
    results, errors = [], []

    def worker(fn):
        session = SessionLocal()
        try:
            barrier.wait(timeout=10)
            results.append(fn(session))
        except Exception as exc:  # loi (vd. deadlock) duoc phep, mien tien dung
            session.rollback()
            errors.append(exc)
        finally:
            session.close()

    threads = [threading.Thread(target=worker, args=(fn,)) for fn in calls]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(timeout=30)
    return results, errors


def test_two_payout_jobs_running_at_once_pay_the_tutor_once(client, db_session):
    teacher = _login(client, "teacher", "Tutor Parallel")
    students = [_login(client, "student", f"P{i}") for i in range(2)]
    class_id = _create_class(client, db_session, teacher)
    for s in students:
        _join(client, s, class_id)
    _move_class_to_past(db_session, class_id)

    def job(session):
        return payments_routes.release_eligible_payouts(
            db=session, user_dict=None, x_job_secret="test-job-secret"
        )

    results, errors = _run_parallel(job, job, job)
    assert len(results) + len(errors) == 3
    money = _money(db_session, class_id)
    assert money["tutor_paid"] == Decimal("200000")
    assert money["tutor_payout_rows"] == 1
    _assert_conserved(money)


def test_student_self_cancel_and_tutor_cancel_at_once_refund_once(client, db_session):
    teacher = _login(client, "teacher", "Tutor Both Cancel")
    student = _login(client, "student", "Student Both Cancel")
    class_id = _create_class(client, db_session, teacher)
    booking = _join(client, student, class_id)

    def self_cancel(session):
        return payments_routes.cancel_my_booking(
            booking_id=booking["booking_id"], db=session, user_dict={"uid": student["id"]}
        )

    def tutor_cancel(session):
        return payments_routes.cancel_class_by_tutor(
            class_id=class_id,
            body=payments_routes.CancelClassRequest(reason="Nghi"),
            db=session,
            user_dict={"uid": teacher["id"]},
        )

    results, errors = _run_parallel(self_cancel, tutor_cancel)
    assert results, errors
    money = _money(db_session, class_id)
    refunds = (
        db_session.query(Payment)
        .filter(Payment.class_id == class_id, Payment.payment_type == "refund_payout")
        .all()
    )
    # Neu mot giao dich bi huy (deadlock) sau khi da goi payOS, lan sau dung lai
    # cung reference_id nen payOS khong chuyen hai lan.
    assert len({r.provider_reference_id for r in refunds}) == 1
    assert money["student_refund_paid"] == Decimal("100000")
    _assert_conserved(money)
