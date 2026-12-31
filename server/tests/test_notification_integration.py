import json
import uuid
from notification_service import serialize_notification_data
from payment_gateways import PaymentGatewayError, ProviderPayoutResult
from models.class_ import Class
from models.notification import Notification
from models.payment import Payment
from models.push_device_token import PushDeviceToken
from routes import payments as payments_routes
from datetime import datetime, timedelta, timezone

from tests.helpers import (
    auth_headers,
    create_admin_user,
    create_learning_location,
    login_user,
    seed_paid_class_with_held_bookings,
    seed_user,
    signup_user,
)


def _signup_and_login(client, *, role: str, full_name: str) -> tuple[dict, str]:
    payload, signup_response = signup_user(
        client,
        role=role,
        full_name=full_name,
        with_bank_account=True,
        bank_account_holder=full_name,
    )
    assert signup_response.status_code == 201

    login_response = login_user(
        client,
        email=payload["email"],
        password=payload["password"],
    )
    assert login_response.status_code == 200
    return payload, login_response.json()["token"]


def _create_admin_and_login(client, *, full_name: str = "Admin User") -> tuple[dict, str]:
    payload, create_response = create_admin_user(client, full_name=full_name)
    assert create_response.status_code == 201

    login_response = login_user(
        client,
        email=payload["email"],
        password=payload["password"],
    )
    assert login_response.status_code == 200
    return payload, login_response.json()["token"]


def test_minimum_participants_reached_notifies_tutor_and_tutor_confirmation_notifies_students(
    client,
    db_session,
):
    _, teacher_token = _signup_and_login(client, role="teacher", full_name="Teacher Notify")
    location = create_learning_location(
        db_session,
        name="Notification Room",
        address="Google Meet",
    )
    start_time = datetime.now(timezone.utc) + timedelta(days=1)
    end_time = start_time + timedelta(hours=2)
    creation_response = client.post(
        "/payments/class-creation/request",
        headers=auth_headers(teacher_token),
        json={
            "class_payload": {
                "topic": "Notification English",
                "title": "Minimum Participant Notification",
                "description": "Test confirmation flow",
                "level": "intermediate",
                "location_id": location.id,
                "start_time": start_time.isoformat(),
                "end_time": end_time.isoformat(),
                "min_participants": 2,
                "max_participants": 4,
                "price": "200000",
                "thumbnail_url": "https://example.com/thumb.jpg",
            }
        },
    )
    assert creation_response.status_code == 201
    creation_body = creation_response.json()

    activation_response = client.post(
        "/payments/callback",
        json={
            "transaction_ref": creation_body["transaction_ref"],
            "status": "success",
            "provider_transaction_id": "MOCK-CREATION-001",
        },
    )
    assert activation_response.status_code == 200

    student1_payload, student1_token = _signup_and_login(client, role="student", full_name="Student One")
    student2_payload, student2_token = _signup_and_login(client, role="student", full_name="Student Two")

    join_one_response = client.post(
        f"/payments/classes/{creation_body['class_id']}/join/request",
        headers=auth_headers(student1_token),
        json={},
    )
    assert join_one_response.status_code == 201
    join_one_body = join_one_response.json()

    complete_one_response = client.post(
        "/payments/callback",
        json={
            "transaction_ref": join_one_body["transaction_ref"],
            "status": "success",
            "provider_transaction_id": "MOCK-TUITION-001",
        },
    )
    assert complete_one_response.status_code == 200

    tutor_notifications_before_min = client.get(
        "/notifications",
        headers=auth_headers(teacher_token),
    )
    assert tutor_notifications_before_min.status_code == 200
    assert tutor_notifications_before_min.json() == []

    join_two_response = client.post(
        f"/payments/classes/{creation_body['class_id']}/join/request",
        headers=auth_headers(student2_token),
        json={},
    )
    assert join_two_response.status_code == 201
    join_two_body = join_two_response.json()

    complete_two_response = client.post(
        "/payments/callback",
        json={
            "transaction_ref": join_two_body["transaction_ref"],
            "status": "success",
            "provider_transaction_id": "MOCK-TUITION-002",
        },
    )
    assert complete_two_response.status_code == 200

    tutor_notifications_response = client.get(
        "/notifications",
        headers=auth_headers(teacher_token),
    )
    assert tutor_notifications_response.status_code == 200
    tutor_notifications = tutor_notifications_response.json()
    assert len(tutor_notifications) == 1
    assert tutor_notifications[0]["type"] == "minimum_participants_reached"
    assert tutor_notifications[0]["data"]["class_id"] == creation_body["class_id"]
    assert tutor_notifications[0]["data"]["class_code"].startswith("CLS-")
    assert tutor_notifications[0]["data"]["min_participants"] == 2
    assert tutor_notifications[0]["data"]["current_participants"] == 2

    tutor_unread_count_response = client.get(
        "/notifications/unread-count",
        headers=auth_headers(teacher_token),
    )
    assert tutor_unread_count_response.status_code == 200
    assert tutor_unread_count_response.json()["unread_count"] == 1

    filtered_notifications_response = client.get(
        "/notifications",
        params={"type": "minimum_participants_reached", "unread_only": "true", "limit": 1, "offset": 0},
        headers=auth_headers(teacher_token),
    )
    assert filtered_notifications_response.status_code == 200
    filtered_notifications = filtered_notifications_response.json()
    assert len(filtered_notifications) == 1
    assert filtered_notifications[0]["type"] == "minimum_participants_reached"

    summary_response = client.get(
        f"/payments/classes/{creation_body['class_id']}/summary",
        headers=auth_headers(teacher_token),
    )
    assert summary_response.status_code == 200
    summary_body = summary_response.json()
    assert summary_body["min_participants"] == 2
    assert summary_body["max_participants"] == 4
    assert summary_body["minimum_participants_reached"] is True
    assert summary_body["tutor_confirmation_status"] == "pending"

    confirm_response = client.post(
        f"/payments/classes/{creation_body['class_id']}/confirm-teaching",
        headers=auth_headers(teacher_token),
    )
    assert confirm_response.status_code == 200
    confirm_body = confirm_response.json()
    assert confirm_body["tutor_confirmation_status"] == "confirmed"
    assert confirm_body["minimum_participants_reached"] is True
    assert confirm_body["notified_students"] == 2

    student_one_notifications_response = client.get(
        "/notifications",
        headers=auth_headers(student1_token),
    )
    assert student_one_notifications_response.status_code == 200
    student_one_notifications = student_one_notifications_response.json()
    assert len(student_one_notifications) == 1
    assert student_one_notifications[0]["type"] == "tutor_confirmed_teaching"
    assert student_one_notifications[0]["data"]["class_id"] == creation_body["class_id"]

    student_two_notifications_response = client.get(
        "/notifications",
        headers=auth_headers(student2_token),
    )
    assert student_two_notifications_response.status_code == 200
    student_two_notifications = student_two_notifications_response.json()
    assert len(student_two_notifications) == 1
    assert student_two_notifications[0]["type"] == "tutor_confirmed_teaching"

    student3_payload, student3_token = _signup_and_login(client, role="student", full_name="Student Three")
    assert student1_payload["email"] != student2_payload["email"]
    assert student3_payload["email"] not in {student1_payload["email"], student2_payload["email"]}

    join_three_response = client.post(
        f"/payments/classes/{creation_body['class_id']}/join/request",
        headers=auth_headers(student3_token),
        json={},
    )
    assert join_three_response.status_code == 201
    join_three_body = join_three_response.json()

    complete_three_response = client.post(
        "/payments/callback",
        json={
            "transaction_ref": join_three_body["transaction_ref"],
            "status": "success",
            "provider_transaction_id": "MOCK-TUITION-003",
        },
    )
    assert complete_three_response.status_code == 200

    student_three_notifications_response = client.get(
        "/notifications",
        headers=auth_headers(student3_token),
    )
    assert student_three_notifications_response.status_code == 200
    student_three_notifications = student_three_notifications_response.json()
    assert len(student_three_notifications) == 1
    assert student_three_notifications[0]["type"] == "tutor_confirmed_teaching"
    assert student_three_notifications[0]["data"]["class_id"] == creation_body["class_id"]


def test_notify_classes_starting_soon_notifies_tutor_and_students_once(client, db_session):
    now = datetime.now(timezone.utc)
    seeded = seed_paid_class_with_held_bookings(
        db_session,
        student_count=2,
        start_time=now + timedelta(minutes=50),
        end_time=now + timedelta(hours=2, minutes=50),
    )

    response = client.post(
        "/payments/jobs/notify-classes-starting-soon",
        headers={"x-job-secret": "test-job-secret"},
    )
    assert response.status_code == 200
    body = response.json()
    assert body["count"] == 1
    assert body["notified"][0]["class_id"] == seeded["class"].id
    assert body["notified"][0]["student_count"] == 2
    assert body["notified"][0]["recipient_count"] == 3

    db_session.expire_all()
    cls = db_session.query(Class).filter(Class.id == seeded["class"].id).first()
    assert cls is not None
    assert cls.starting_soon_notified_at is not None

    teacher_notifications = (
        db_session.query(Notification)
        .filter(
            Notification.user_id == seeded["teacher"].id,
            Notification.type == "class_starting_soon",
        )
        .all()
    )
    assert len(teacher_notifications) == 1
    teacher_data = serialize_notification_data(teacher_notifications[0].data)
    assert teacher_data["class_id"] == seeded["class"].id
    assert teacher_data["class_code"].startswith("CLS-")
    assert teacher_data["recipient_role"] == "teacher"

    student_ids = [student.id for student in seeded["students"]]
    student_notifications = (
        db_session.query(Notification)
        .filter(
            Notification.user_id.in_(student_ids),
            Notification.type == "class_starting_soon",
        )
        .all()
    )
    assert len(student_notifications) == 2
    for notification in student_notifications:
        data = serialize_notification_data(notification.data)
        assert data["class_id"] == seeded["class"].id
        assert data["recipient_role"] == "student"

    second_response = client.post(
        "/payments/jobs/notify-classes-starting-soon",
        headers={"x-job-secret": "test-job-secret"},
    )
    assert second_response.status_code == 200
    assert second_response.json()["count"] == 0


def test_tutor_cancel_class_creates_cancelled_and_refund_notifications(client, db_session, monkeypatch):
    _, teacher_token = _signup_and_login(client, role="teacher", full_name="Teacher Cancel Flow")
    location = create_learning_location(
        db_session,
        name="Cancelled Class Room",
        address="Google Meet",
    )
    start_time = datetime.now(timezone.utc) + timedelta(days=2)
    end_time = start_time + timedelta(hours=2)
    creation_response = client.post(
        "/payments/class-creation/request",
        headers=auth_headers(teacher_token),
        json={
            "class_payload": {
                "topic": "Cancelled Class Topic",
                "title": "Cancelled Class Notification",
                "description": "Test cancel flow",
                "level": "intermediate",
                "location_id": location.id,
                "start_time": start_time.isoformat(),
                "end_time": end_time.isoformat(),
                "min_participants": 1,
                "max_participants": 2,
                "price": "200000",
                "thumbnail_url": "https://example.com/thumb.jpg",
            }
        },
    )
    assert creation_response.status_code == 201
    creation_body = creation_response.json()

    activation_response = client.post(
        "/payments/callback",
        json={
            "transaction_ref": creation_body["transaction_ref"],
            "status": "success",
            "provider_transaction_id": "MOCK-CREATION-CANCEL-001",
        },
    )
    assert activation_response.status_code == 200

    _, student_token = _signup_and_login(
        client,
        role="student",
        full_name="Student Cancel Flow",
    )
    update_student_bank_response = client.put(
        "/profile/me",
        headers=auth_headers(student_token),
        json={
            "bank_name": "MBBank",
            "bank_bin": "970422",
            "bank_account_number": "1234567890",
            "bank_account_holder": "Student Cancel Flow",
        },
    )
    assert update_student_bank_response.status_code == 200

    def _fake_create_provider_payout(
        *,
        provider: str,
        reference_id: str,
        amount,
        description: str,
        to_bin: str,
        to_account_number: str,
    ):
        assert provider == "payos"
        assert description.startswith("Refund CLS-")
        assert to_bin == "970422"
        assert to_account_number == "1234567890"
        return ProviderPayoutResult(
            provider="payos",
            provider_order_id=f"student-refund-{reference_id}",
            provider_transaction_id=f"student-refund-txn-{reference_id}",
            local_status="released",
            payout_status="paid",
            provider_status="COMPLETED:SUCCEEDED",
            raw_payload='{"status":"SUCCEEDED"}',
            message="payOS da chuyen khoan hoan tien hoc vien thanh cong",
        )

    monkeypatch.setattr(
        payments_routes,
        "create_provider_payout",
        _fake_create_provider_payout,
    )

    join_response = client.post(
        f"/payments/classes/{creation_body['class_id']}/join/request",
        headers=auth_headers(student_token),
        json={},
    )
    assert join_response.status_code == 201
    join_body = join_response.json()

    complete_response = client.post(
        "/payments/callback",
        json={
            "transaction_ref": join_body["transaction_ref"],
            "status": "success",
            "provider_transaction_id": "MOCK-TUITION-CANCEL-001",
        },
    )
    assert complete_response.status_code == 200

    cancel_response = client.post(
        f"/payments/classes/{creation_body['class_id']}/cancel",
        headers=auth_headers(teacher_token),
        json={"reason": "Tutor co viec dot xuat"},
    )
    assert cancel_response.status_code == 200
    assert cancel_response.json()["class_status"] == "cancelled"

    db_session.expire_all()
    cls = db_session.query(Class).filter(Class.id == creation_body["class_id"]).first()
    assert cls is not None
    assert cls.creation_payment_status == "paid"
    assert cls.tutor_payout_status == "withheld"
    assert (
        db_session.query(Payment)
        .filter(
            Payment.class_id == creation_body["class_id"],
            Payment.payment_type == "creation_fee_refund_payout",
        )
        .count()
        == 0
    )
    refund_payout = (
        db_session.query(Payment)
        .filter(
            Payment.class_id == creation_body["class_id"],
            Payment.payment_type == payments_routes.STUDENT_REFUND_PAYOUT_PAYMENT_TYPE,
            Payment.payee_user_id.isnot(None),
        )
        .first()
    )
    assert refund_payout is not None
    assert refund_payout.status == "released"

    student_notifications_response = client.get(
        "/notifications",
        headers=auth_headers(student_token),
    )
    assert student_notifications_response.status_code == 200
    notifications = student_notifications_response.json()
    notification_types = {item["type"] for item in notifications}
    assert "class_cancelled" in notification_types
    assert "refund_issued" in notification_types

    cancelled_notification = next(
        item for item in notifications if item["type"] == "class_cancelled"
    )
    refund_notification = next(
        item for item in notifications if item["type"] == "refund_issued"
    )
    assert cancelled_notification["data"]["class_id"] == creation_body["class_id"]
    assert cancelled_notification["data"]["cancellation_reason"] == "Tutor co viec dot xuat"
    assert refund_notification["data"]["class_id"] == creation_body["class_id"]
    assert refund_notification["data"]["refund_reason"] == "Tutor co viec dot xuat"
    assert refund_notification["data"]["refund_status"] == "released"


def test_tutor_cannot_cancel_class_that_has_already_started(client, db_session):
    _, teacher_token = _signup_and_login(client, role="teacher", full_name="Teacher Started Class")
    location = create_learning_location(
        db_session,
        name="Started Class Room",
        address="Google Meet",
    )
    start_time = datetime.now(timezone.utc) + timedelta(days=1)
    end_time = start_time + timedelta(hours=2)
    creation_response = client.post(
        "/payments/class-creation/request",
        headers=auth_headers(teacher_token),
        json={
            "class_payload": {
                "topic": "Started Class Topic",
                "title": "Started Class Notification",
                "description": "Test started class cancel guard",
                "level": "intermediate",
                "location_id": location.id,
                "start_time": start_time.isoformat(),
                "end_time": end_time.isoformat(),
                "min_participants": 1,
                "max_participants": 2,
                "price": "200000",
                "thumbnail_url": "https://example.com/thumb.jpg",
            }
        },
    )
    assert creation_response.status_code == 201
    creation_body = creation_response.json()

    activation_response = client.post(
        "/payments/callback",
        json={
            "transaction_ref": creation_body["transaction_ref"],
            "status": "success",
            "provider_transaction_id": "MOCK-CREATION-CANCEL-STARTED-001",
        },
    )
    assert activation_response.status_code == 200

    cls = db_session.query(Class).filter(Class.id == creation_body["class_id"]).first()
    assert cls is not None
    cls.start_time = datetime.now(timezone.utc) - timedelta(minutes=5)
    cls.end_time = datetime.now(timezone.utc) + timedelta(minutes=55)
    db_session.commit()

    cancel_response = client.post(
        f"/payments/classes/{creation_body['class_id']}/cancel",
        headers=auth_headers(teacher_token),
        json={"reason": "Tutor muon huy muon"},
    )
    assert cancel_response.status_code == 400
    assert cancel_response.json()["detail"] == "Khong the huy buoi hoc da bat dau"


def test_retry_student_refund_payout_recovers_failed_refund_transfer(
    client,
    db_session,
    monkeypatch,
):
    _, teacher_token = _signup_and_login(client, role="teacher", full_name="Teacher Retry Refund")
    location = create_learning_location(
        db_session,
        name="Retry Refund Room",
        address="Google Meet",
    )
    start_time = datetime.now(timezone.utc) + timedelta(days=1)
    end_time = start_time + timedelta(hours=2)
    creation_response = client.post(
        "/payments/class-creation/request",
        headers=auth_headers(teacher_token),
        json={
            "class_payload": {
                "topic": "Retry Refund Topic",
                "title": "Retry Refund Class",
                "description": "Test student refund retry flow",
                "level": "intermediate",
                "location_id": location.id,
                "start_time": start_time.isoformat(),
                "end_time": end_time.isoformat(),
                "min_participants": 1,
                "max_participants": 2,
                "price": "200000",
                "thumbnail_url": "https://example.com/thumb.jpg",
            }
        },
    )
    assert creation_response.status_code == 201
    creation_body = creation_response.json()

    activation_response = client.post(
        "/payments/callback",
        json={
            "transaction_ref": creation_body["transaction_ref"],
            "status": "success",
            "provider_transaction_id": "MOCK-CREATION-RETRY-STUDENT-REFUND-001",
        },
    )
    assert activation_response.status_code == 200

    _, student_token = _signup_and_login(client, role="student", full_name="Student Retry Refund")
    update_student_bank_response = client.put(
        "/profile/me",
        headers=auth_headers(student_token),
        json={
            "bank_name": "MBBank",
            "bank_bin": "970422",
            "bank_account_number": "9988776655",
            "bank_account_holder": "STUDENT RETRY REFUND",
        },
    )
    assert update_student_bank_response.status_code == 200

    join_response = client.post(
        f"/payments/classes/{creation_body['class_id']}/join/request",
        headers=auth_headers(student_token),
        json={},
    )
    assert join_response.status_code == 201
    join_body = join_response.json()

    complete_response = client.post(
        "/payments/callback",
        json={
            "transaction_ref": join_body["transaction_ref"],
            "status": "success",
            "provider_transaction_id": "MOCK-TUITION-RETRY-STUDENT-REFUND-001",
        },
    )
    assert complete_response.status_code == 200

    def _fail_student_refund_payout(
        *,
        provider: str,
        reference_id: str,
        amount,
        description: str,
        to_bin: str,
        to_account_number: str,
    ):
        assert provider == "payos"
        assert description.startswith("Refund CLS-")
        raise PaymentGatewayError("payOS tam thoi khong the chuyen khoan hoan tien hoc vien")

    monkeypatch.setattr(
        payments_routes,
        "create_provider_payout",
        _fail_student_refund_payout,
    )

    cancel_response = client.post(
        f"/payments/classes/{creation_body['class_id']}/cancel",
        headers=auth_headers(teacher_token),
        json={"reason": "Tutor huy de test retry refund"},
    )
    assert cancel_response.status_code == 200

    failed_refund_payout = (
        db_session.query(Payment)
        .filter(
            Payment.booking_id == join_body["booking_id"],
            Payment.payment_type == payments_routes.STUDENT_REFUND_PAYOUT_PAYMENT_TYPE,
        )
        .order_by(Payment.created_at.desc())
        .first()
    )
    assert failed_refund_payout is not None
    assert failed_refund_payout.status == "failed"

    _, admin_token = _create_admin_and_login(client, full_name="Admin Retry Student Refund")

    def _released_student_refund_payout(
        *,
        provider: str,
        reference_id: str,
        amount,
        description: str,
        to_bin: str,
        to_account_number: str,
    ):
        assert provider == "payos"
        assert description.startswith("Refund CLS-")
        assert to_bin == "970422"
        assert to_account_number == "9988776655"
        return ProviderPayoutResult(
            provider="payos",
            provider_order_id=f"student-refund-retry-{reference_id}",
            provider_transaction_id=f"student-refund-retry-txn-{reference_id}",
            local_status="released",
            payout_status="paid",
            provider_status="COMPLETED:SUCCEEDED",
            raw_payload='{"status":"SUCCEEDED"}',
            message="payOS da chuyen khoan hoan tien hoc vien thanh cong",
        )

    monkeypatch.setattr(
        payments_routes,
        "create_provider_payout",
        _released_student_refund_payout,
    )

    retry_response = client.post(
        f"/payments/bookings/{join_body['booking_id']}/retry-refund",
        headers=auth_headers(admin_token),
    )
    assert retry_response.status_code == 200
    retry_body = retry_response.json()
    assert retry_body["status"] == "released"

    db_session.expire_all()
    refund_payouts = (
        db_session.query(Payment)
        .filter(
            Payment.booking_id == join_body["booking_id"],
            Payment.payment_type == payments_routes.STUDENT_REFUND_PAYOUT_PAYMENT_TYPE,
        )
        .order_by(Payment.created_at.asc())
        .all()
    )
    assert len(refund_payouts) == 2
    assert refund_payouts[0].status == "failed"
    assert refund_payouts[1].status == "released"

    student_notifications_response = client.get(
        "/notifications",
        headers=auth_headers(student_token),
    )
    assert student_notifications_response.status_code == 200
    refund_notifications = [
        item
        for item in student_notifications_response.json()
        if item["type"] == "refund_issued" and item["data"]["class_id"] == creation_body["class_id"]
    ]
    assert any(item["data"]["refund_status"] == "failed" for item in refund_notifications)
    assert any(item["data"]["refund_status"] == "released" for item in refund_notifications)


def test_retry_creation_fee_refund_accepts_empty_finished_class_reason(
    client,
    db_session,
    monkeypatch,
):
    _, admin_token = _create_admin_and_login(client, full_name="Admin Retry Creation Fee")
    _, teacher_token = _signup_and_login(client, role="teacher", full_name="Teacher Retry Creation Fee")
    update_teacher_bank_response = client.put(
        "/profile/me",
        headers=auth_headers(teacher_token),
        json={
            "bank_name": "MBBank",
            "bank_bin": "970422",
            "bank_account_number": "2233445566",
            "bank_account_holder": "TEACHER RETRY CREATION FEE",
        },
    )
    assert update_teacher_bank_response.status_code == 200

    location = create_learning_location(
        db_session,
        name="Retry Creation Fee Room",
        address="Google Meet",
    )
    start_time = datetime.now(timezone.utc) + timedelta(days=1)
    end_time = start_time + timedelta(hours=1)
    creation_response = client.post(
        "/payments/class-creation/request",
        headers=auth_headers(teacher_token),
        json={
            "class_payload": {
                "topic": "Retry Creation Fee Topic",
                "title": "Retry Creation Fee Class",
                "description": "Retry creation fee refund for empty class",
                "level": "intermediate",
                "location_id": location.id,
                "start_time": start_time.isoformat(),
                "end_time": end_time.isoformat(),
                "min_participants": 1,
                "max_participants": 3,
                "price": "200000",
                "thumbnail_url": "https://example.com/thumb.jpg",
            }
        },
    )
    assert creation_response.status_code == 201
    creation_body = creation_response.json()

    activation_response = client.post(
        "/payments/callback",
        json={
            "transaction_ref": creation_body["transaction_ref"],
            "status": "success",
            "provider_transaction_id": "MOCK-CREATION-RETRY-CREATION-FEE-001",
        },
    )
    assert activation_response.status_code == 200

    cls = db_session.query(Class).filter(Class.id == creation_body["class_id"]).first()
    assert cls is not None
    cls.status = "cancelled"
    cls.cancelled_at = datetime.now(timezone.utc)
    cls.cancellation_reason = payments_routes.EMPTY_CLASS_NO_STUDENT_REASON
    cls.current_participants = 0
    cls.creation_payment_status = "refund_failed"
    db_session.commit()

    def _released_creation_fee_refund(
        *,
        provider: str,
        reference_id: str,
        amount,
        description: str,
        to_bin: str,
        to_account_number: str,
    ):
        assert provider == "payos"
        assert description.startswith("Refund CLS-")
        assert to_bin == "970422"
        assert to_account_number == "2233445566"
        return ProviderPayoutResult(
            provider="payos",
            provider_order_id=f"creation-fee-refund-{reference_id}",
            provider_transaction_id=f"creation-fee-refund-txn-{reference_id}",
            local_status="released",
            payout_status="paid",
            provider_status="COMPLETED:SUCCEEDED",
            raw_payload='{"status":"SUCCEEDED"}',
            message="payOS da chuyen khoan hoan phi tao lop thanh cong",
        )

    monkeypatch.setattr(
        payments_routes,
        "create_provider_payout",
        _released_creation_fee_refund,
    )

    retry_response = client.post(
        f"/payments/classes/{creation_body['class_id']}/retry-creation-fee-refund",
        headers=auth_headers(admin_token),
    )
    assert retry_response.status_code == 200
    retry_body = retry_response.json()
    assert retry_body["status"] == "refunded"

    db_session.expire_all()
    creation_fee_refund = (
        db_session.query(Payment)
        .filter(
            Payment.class_id == creation_body["class_id"],
            Payment.payment_type == payments_routes.CREATION_FEE_REFUND_PAYOUT_PAYMENT_TYPE,
            Payment.status == "released",
        )
        .first()
    )
    refreshed_class = db_session.query(Class).filter(Class.id == creation_body["class_id"]).first()
    assert refreshed_class is not None
    assert refreshed_class.creation_payment_status == "refunded"
    assert creation_fee_refund is not None


def test_release_eligible_payouts_cancels_empty_finished_class_immediately_after_end_time(
    client,
    db_session,
    monkeypatch,
):
    _, teacher_token = _signup_and_login(client, role="teacher", full_name="Teacher Empty Immediate")
    update_teacher_bank_response = client.put(
        "/profile/me",
        headers=auth_headers(teacher_token),
        json={
            "bank_name": "MBBank",
            "bank_bin": "970422",
            "bank_account_number": "6677889900",
            "bank_account_holder": "TEACHER EMPTY IMMEDIATE",
        },
    )
    assert update_teacher_bank_response.status_code == 200

    location = create_learning_location(
        db_session,
        name="Immediate Empty Room",
        address="Google Meet",
    )
    start_time = datetime.now(timezone.utc) + timedelta(days=1)
    end_time = start_time + timedelta(hours=1)
    creation_response = client.post(
        "/payments/class-creation/request",
        headers=auth_headers(teacher_token),
        json={
            "class_payload": {
                "topic": "Immediate Empty Topic",
                "title": "Immediate Empty Class",
                "description": "Should auto cancel right after class ends",
                "level": "intermediate",
                "location_id": location.id,
                "start_time": start_time.isoformat(),
                "end_time": end_time.isoformat(),
                "min_participants": 1,
                "max_participants": 4,
                "price": "200000",
                "thumbnail_url": "https://example.com/thumb.jpg",
            }
        },
    )
    assert creation_response.status_code == 201
    creation_body = creation_response.json()

    activation_response = client.post(
        "/payments/callback",
        json={
            "transaction_ref": creation_body["transaction_ref"],
            "status": "success",
            "provider_transaction_id": "MOCK-CREATION-IMMEDIATE-EMPTY-001",
        },
    )
    assert activation_response.status_code == 200

    cls = db_session.query(Class).filter(Class.id == creation_body["class_id"]).first()
    assert cls is not None
    cls.start_time = datetime.now(timezone.utc) - timedelta(hours=1, minutes=5)
    cls.end_time = datetime.now(timezone.utc) - timedelta(minutes=5)
    cls.status = "scheduled"
    cls.current_participants = 0
    db_session.commit()

    def _released_empty_class_creation_fee_refund(
        *,
        provider: str,
        reference_id: str,
        amount,
        description: str,
        to_bin: str,
        to_account_number: str,
    ):
        assert provider == "payos"
        assert description.startswith("Refund CLS-")
        assert to_bin == "970422"
        assert to_account_number == "6677889900"
        return ProviderPayoutResult(
            provider="payos",
            provider_order_id=f"immediate-empty-refund-{reference_id}",
            provider_transaction_id=f"immediate-empty-refund-txn-{reference_id}",
            local_status="released",
            payout_status="paid",
            provider_status="COMPLETED:SUCCEEDED",
            raw_payload='{"status":"SUCCEEDED"}',
            message="payOS da chuyen khoan hoan phi tao lop thanh cong",
        )

    monkeypatch.setattr(
        payments_routes,
        "create_provider_payout",
        _released_empty_class_creation_fee_refund,
    )

    response = client.post(
        "/payments/jobs/release-eligible-payouts",
        headers={"x-job-secret": "test-job-secret"},
    )
    assert response.status_code == 200
    body = response.json()
    assert any(
        item["class_id"] == creation_body["class_id"] and item["status"] == "cancelled"
        for item in body["released"]
    )

    db_session.expire_all()
    refreshed_class = db_session.query(Class).filter(Class.id == creation_body["class_id"]).first()
    creation_fee_refund = (
        db_session.query(Payment)
        .filter(
            Payment.class_id == creation_body["class_id"],
            Payment.payment_type == payments_routes.CREATION_FEE_REFUND_PAYOUT_PAYMENT_TYPE,
            Payment.status == "released",
        )
        .first()
    )
    assert refreshed_class is not None
    assert refreshed_class.status == "cancelled"
    assert refreshed_class.creation_payment_status == "refunded"
    assert refreshed_class.cancellation_reason == payments_routes.EMPTY_CLASS_NO_STUDENT_REASON
    assert creation_fee_refund is not None


def test_cancel_underfilled_classes_uses_active_bookings_instead_of_stale_cached_count(
    client,
    db_session,
    monkeypatch,
):
    monkeypatch.setenv("CANCEL_UNDERFILLED_CLASSES_HOURS", "4")
    now = datetime.now(timezone.utc)
    seeded = seed_paid_class_with_held_bookings(
        db_session,
        student_count=2,
        start_time=now + timedelta(hours=2),
        end_time=now + timedelta(hours=4),
    )

    cls = seeded["class"]
    bookings = seeded["bookings"]
    payments = seeded["tuition_payments"]

    cls.min_participants = 2
    cls.current_participants = 2
    bookings[1].status = "refunded"
    bookings[1].payment_status = "refunded"
    bookings[1].escrow_status = "refunded"
    payments[1].status = "refunded"
    db_session.commit()

    def _fake_create_provider_payout(
        *,
        provider: str,
        reference_id: str,
        amount,
        description: str,
        to_bin: str,
        to_account_number: str,
    ):
        assert provider == "payos"
        assert description.startswith("Refund CLS-")
        assert to_bin
        assert to_account_number
        return ProviderPayoutResult(
            provider="payos",
            provider_order_id=f"refund-order-{reference_id}",
            provider_transaction_id=f"refund-txn-{reference_id}",
            local_status="released",
            payout_status="paid",
            provider_status="COMPLETED:SUCCEEDED",
            raw_payload='{"status":"SUCCEEDED"}',
            message="payOS da chuyen khoan hoan phi tao lop thanh cong",
        )

    monkeypatch.setattr(
        payments_routes,
        "create_provider_payout",
        _fake_create_provider_payout,
    )

    response = client.post(
        "/payments/jobs/cancel-underfilled-classes",
        headers={"x-job-secret": "test-job-secret"},
    )
    assert response.status_code == 200
    body = response.json()
    assert body["count"] == 1
    assert cls.id in body["cancelled_class_ids"]

    db_session.expire_all()
    refreshed_class = db_session.query(Class).filter(Class.id == cls.id).first()
    creation_fee_refund = (
        db_session.query(Payment)
        .filter(
            Payment.class_id == cls.id,
            Payment.booking_id.is_(None),
            Payment.payment_type == payments_routes.CREATION_FEE_REFUND_PAYOUT_PAYMENT_TYPE,
            Payment.status == "released",
        )
        .first()
    )
    tutor_refund_notification = (
        db_session.query(Notification)
        .filter(
            Notification.user_id == cls.teacher_id,
            Notification.type == "refund_issued",
        )
        .order_by(Notification.created_at.desc())
        .first()
    )
    assert refreshed_class is not None
    assert refreshed_class.status == "cancelled"
    assert refreshed_class.current_participants == 0
    assert refreshed_class.creation_payment_status == "refunded"
    assert creation_fee_refund is not None
    assert creation_fee_refund.payer_user_id == cls.teacher_id
    assert creation_fee_refund.payee_user_id == cls.teacher_id
    assert creation_fee_refund.amount == refreshed_class.creation_fee_amount
    assert tutor_refund_notification is not None
    tutor_refund_data = serialize_notification_data(tutor_refund_notification.data)
    assert tutor_refund_data["class_id"] == cls.id
    assert tutor_refund_data["recipient_role"] == "teacher"
    assert tutor_refund_data["refund_scope"] == "class_creation_fee"
    assert tutor_refund_data["refund_amount"] == str(refreshed_class.creation_fee_amount)
    assert tutor_refund_data["refund_status"] == "refunded"


def test_release_eligible_payouts_repairs_legacy_completed_empty_class_and_refunds_creation_fee(
    client,
    db_session,
    monkeypatch,
):
    _, teacher_token = _signup_and_login(client, role="teacher", full_name="Teacher Empty Legacy")
    update_teacher_bank_response = client.put(
        "/profile/me",
        headers=auth_headers(teacher_token),
        json={
            "bank_name": "MBBank",
            "bank_bin": "970422",
            "bank_account_number": "112233445566",
            "bank_account_holder": "Teacher Empty Legacy",
        },
    )
    assert update_teacher_bank_response.status_code == 200

    location = create_learning_location(
        db_session,
        name="Legacy Empty Room",
        address="Google Meet",
    )
    start_time = datetime.now(timezone.utc) + timedelta(days=1)
    end_time = start_time + timedelta(hours=1)
    creation_response = client.post(
        "/payments/class-creation/request",
        headers=auth_headers(teacher_token),
        json={
            "class_payload": {
                "topic": "Legacy Empty Topic",
                "title": "Legacy Empty Class",
                "description": "No students but legacy completed",
                "level": "intermediate",
                "location_id": location.id,
                "start_time": start_time.isoformat(),
                "end_time": end_time.isoformat(),
                "min_participants": 1,
                "max_participants": 4,
                "price": "200000",
                "thumbnail_url": "https://example.com/thumb.jpg",
            }
        },
    )
    assert creation_response.status_code == 201
    creation_body = creation_response.json()

    activation_response = client.post(
        "/payments/callback",
        json={
            "transaction_ref": creation_body["transaction_ref"],
            "status": "success",
            "provider_transaction_id": "MOCK-CREATION-EMPTY-LEGACY-001",
        },
    )
    assert activation_response.status_code == 200

    cls = db_session.query(Class).filter(Class.id == creation_body["class_id"]).first()
    assert cls is not None
    cls.start_time = datetime.now(timezone.utc) - timedelta(hours=3)
    cls.end_time = datetime.now(timezone.utc) - timedelta(hours=2, minutes=30)
    cls.status = "completed"
    cls.current_participants = 0
    db_session.commit()

    def _fake_create_provider_payout(
        *,
        provider: str,
        reference_id: str,
        amount,
        description: str,
        to_bin: str,
        to_account_number: str,
    ):
        assert provider == "payos"
        assert description.startswith("Refund CLS-")
        assert to_bin == "970422"
        assert to_account_number == "112233445566"
        return ProviderPayoutResult(
            provider="payos",
            provider_order_id=f"legacy-empty-refund-{reference_id}",
            provider_transaction_id=f"legacy-empty-refund-txn-{reference_id}",
            local_status="released",
            payout_status="paid",
            provider_status="COMPLETED:SUCCEEDED",
            raw_payload='{"status":"SUCCEEDED"}',
            message="payOS da chuyen khoan hoan phi tao lop thanh cong",
        )

    monkeypatch.setattr(
        payments_routes,
        "create_provider_payout",
        _fake_create_provider_payout,
    )

    response = client.post(
        "/payments/jobs/release-eligible-payouts",
        headers={"x-job-secret": "test-job-secret"},
    )
    assert response.status_code == 200
    body = response.json()
    assert body["count"] == 1
    assert body["released"][0]["class_id"] == cls.id
    assert body["released"][0]["status"] == "cancelled"

    db_session.expire_all()
    refreshed_class = db_session.query(Class).filter(Class.id == cls.id).first()
    creation_fee_refund = (
        db_session.query(Payment)
        .filter(
            Payment.class_id == cls.id,
            Payment.payment_type == payments_routes.CREATION_FEE_REFUND_PAYOUT_PAYMENT_TYPE,
            Payment.status == "released",
        )
        .first()
    )
    assert refreshed_class is not None
    assert refreshed_class.status == "cancelled"
    assert refreshed_class.current_participants == 0
    assert refreshed_class.creation_payment_status == "refunded"
    assert refreshed_class.cancellation_reason == "Khong co hoc vien dang ky cho buoi hoc"
    assert creation_fee_refund is not None
    assert creation_fee_refund.amount == refreshed_class.creation_fee_amount

    teacher_notifications_response = client.get(
        "/notifications",
        headers=auth_headers(teacher_token),
    )
    assert teacher_notifications_response.status_code == 200
    notifications = teacher_notifications_response.json()
    matching_cancel = [
        item for item in notifications
        if item["type"] == "class_cancelled" and item["data"]["class_id"] == cls.id
    ]
    matching_refund = [
        item for item in notifications
        if item["type"] == "refund_issued" and item["data"]["class_id"] == cls.id
    ]
    assert matching_cancel
    assert matching_refund


def test_cancel_underfilled_classes_uses_env_configured_deadline(
    client,
    db_session,
    monkeypatch,
):
    monkeypatch.setenv("CANCEL_UNDERFILLED_CLASSES_HOURS", "1")
    now = datetime.now(timezone.utc)
    seeded = seed_paid_class_with_held_bookings(
        db_session,
        student_count=1,
        start_time=now + timedelta(hours=2),
        end_time=now + timedelta(hours=4),
    )

    cls = seeded["class"]
    cls.min_participants = 2
    cls.current_participants = 1
    db_session.commit()

    response = client.post(
        "/payments/jobs/cancel-underfilled-classes",
        headers={"x-job-secret": "test-job-secret"},
    )
    assert response.status_code == 200
    body = response.json()
    assert body["count"] == 0

    db_session.expire_all()
    refreshed_class = db_session.query(Class).filter(Class.id == cls.id).first()
    assert refreshed_class is not None
    assert refreshed_class.status == "scheduled"


def test_notifications_cursor_endpoint_returns_stable_pages(client, db_session):
    teacher = seed_user(db_session, role="teacher", full_name="Teacher Cursor Flow")
    login_response = login_user(client, email=teacher.email)
    assert login_response.status_code == 200
    token = login_response.json()["token"]

    first = Notification(
        id="notif-cursor-001",
        user_id=teacher.id,
        type="payout_updated",
        title="Newest",
        body="Newest notification",
        is_read=False,
        created_at=datetime.now(timezone.utc),
    )
    second = Notification(
        id="notif-cursor-002",
        user_id=teacher.id,
        type="refund_issued",
        title="Second",
        body="Second notification",
        is_read=False,
        created_at=datetime.now(timezone.utc) - timedelta(minutes=1),
    )
    third = Notification(
        id="notif-cursor-003",
        user_id=teacher.id,
        type="class_cancelled",
        title="Third",
        body="Third notification",
        is_read=False,
        created_at=datetime.now(timezone.utc) - timedelta(minutes=2),
    )
    db_session.add_all([first, second, third])
    db_session.commit()

    first_page_response = client.get(
        "/notifications/cursor",
        params={"limit": 2},
        headers=auth_headers(token),
    )
    assert first_page_response.status_code == 200
    first_page = first_page_response.json()
    assert first_page["has_more"] is True
    assert first_page["next_cursor"]
    assert [item["id"] for item in first_page["items"]] == [
        "notif-cursor-001",
        "notif-cursor-002",
    ]

    second_page_response = client.get(
        "/notifications/cursor",
        params={"limit": 2, "cursor": first_page["next_cursor"]},
        headers=auth_headers(token),
    )
    assert second_page_response.status_code == 200
    second_page = second_page_response.json()
    assert second_page["has_more"] is False
    assert second_page["next_cursor"] is None
    assert [item["id"] for item in second_page["items"]] == ["notif-cursor-003"]


def test_delete_all_notifications_removes_only_current_users_inbox(client, db_session):
    teacher = seed_user(db_session, role="teacher", full_name="Teacher Delete Notifications")
    other_user = seed_user(db_session, role="student", full_name="Student Keeps Notifications")
    login_response = login_user(client, email=teacher.email)
    assert login_response.status_code == 200
    token = login_response.json()["token"]

    teacher_first = Notification(
        id="notif-delete-001",
        user_id=teacher.id,
        type="payout_updated",
        title="Teacher one",
        body="Teacher notification one",
        is_read=False,
        created_at=datetime.now(timezone.utc),
    )
    teacher_second = Notification(
        id="notif-delete-002",
        user_id=teacher.id,
        type="refund_issued",
        title="Teacher two",
        body="Teacher notification two",
        is_read=True,
        read_at=datetime.now(timezone.utc),
        created_at=datetime.now(timezone.utc) - timedelta(minutes=1),
    )
    other_notification = Notification(
        id="notif-delete-other",
        user_id=other_user.id,
        type="class_cancelled",
        title="Other",
        body="Other user notification",
        is_read=False,
        created_at=datetime.now(timezone.utc),
    )
    db_session.add_all([teacher_first, teacher_second, other_notification])
    db_session.commit()

    response = client.delete("/notifications", headers=auth_headers(token))
    assert response.status_code == 200
    assert response.json()["deleted_count"] == 2

    assert (
        db_session.query(Notification)
        .filter(Notification.user_id == teacher.id)
        .count()
    ) == 0
    assert (
        db_session.query(Notification)
        .filter(Notification.user_id == other_user.id)
        .count()
    ) == 1

    unread_count_response = client.get(
        "/notifications/unread-count",
        headers=auth_headers(token),
    )
    assert unread_count_response.status_code == 200
    assert unread_count_response.json()["unread_count"] == 0

    inbox_response = client.get("/notifications", headers=auth_headers(token))
    assert inbox_response.status_code == 200
    assert inbox_response.json() == []


def test_delete_selected_and_single_notifications_only_touch_own_inbox(client, db_session):
    student = seed_user(db_session, role="student", full_name="Student Selects Notifications")
    other_user = seed_user(db_session, role="student", full_name="Student Other Inbox")
    token = login_user(client, email=student.email).json()["token"]
    now = datetime.now(timezone.utc)

    def _notification(notification_id: str, user_id: str, minutes_ago: int) -> Notification:
        return Notification(
            id=notification_id,
            user_id=user_id,
            type="class_starting_soon",
            title=notification_id,
            body="Body",
            is_read=False,
            created_at=now - timedelta(minutes=minutes_ago),
        )

    db_session.add_all(
        [
            _notification("notif-select-1", student.id, 1),
            _notification("notif-select-2", student.id, 2),
            _notification("notif-select-3", student.id, 3),
            _notification("notif-select-other", other_user.id, 1),
        ]
    )
    db_session.commit()

    # Xoa nhieu: id cua nguoi khac va id khong ton tai bi bo qua, id trung chi tinh mot lan
    response = client.post(
        "/notifications/delete",
        json={"ids": ["notif-select-1", "notif-select-2", "notif-select-1", "notif-select-other", "missing"]},
        headers=auth_headers(token),
    )
    assert response.status_code == 200
    assert response.json()["deleted_count"] == 2

    remaining = {
        row.id
        for row in db_session.query(Notification).filter(
            Notification.id.in_(["notif-select-1", "notif-select-2", "notif-select-3", "notif-select-other"])
        )
    }
    assert remaining == {"notif-select-3", "notif-select-other"}

    empty = client.post("/notifications/delete", json={"ids": []}, headers=auth_headers(token))
    assert empty.status_code == 422

    # Xoa mot thong bao
    other_owner = client.delete("/notifications/notif-select-other", headers=auth_headers(token))
    assert other_owner.status_code == 404
    single = client.delete("/notifications/notif-select-3", headers=auth_headers(token))
    assert single.status_code == 200
    assert single.json()["deleted_count"] == 1
    assert client.get("/notifications", headers=auth_headers(token)).json() == []
    assert db_session.query(Notification).filter(Notification.id == "notif-select-other").count() == 1


def test_push_token_register_and_unregister_flow(client, db_session):
    teacher = seed_user(db_session, role="teacher", full_name="Teacher Push Token")
    login_response = login_user(client, email=teacher.email)
    assert login_response.status_code == 200
    token = login_response.json()["token"]

    register_response = client.post(
        "/notifications/push-tokens",
        headers=auth_headers(token),
        json={
            "token": "fcm-test-token-001-abcdefghijklmnopqrstuvwxyz",
            "platform": "android",
            "device_label": "Pixel Test",
        },
    )
    assert register_response.status_code == 200
    assert register_response.json()["is_active"] is True

    stored_token = (
        db_session.query(PushDeviceToken)
        .filter(PushDeviceToken.token == "fcm-test-token-001-abcdefghijklmnopqrstuvwxyz")
        .first()
    )
    assert stored_token is not None
    assert stored_token.user_id == teacher.id
    assert stored_token.platform == "android"
    assert stored_token.is_active is True

    unregister_response = client.post(
        "/notifications/push-tokens/unregister",
        headers=auth_headers(token),
        json={"token": "fcm-test-token-001-abcdefghijklmnopqrstuvwxyz"},
    )
    assert unregister_response.status_code == 200
    assert unregister_response.json()["is_active"] is False

    db_session.refresh(stored_token)
    assert stored_token.is_active is False


def test_notifications_read_routes_dispatch_due_starting_soon_reminders_without_job(client, db_session):
    now = datetime.now(timezone.utc)
    seeded = seed_paid_class_with_held_bookings(
        db_session,
        student_count=2,
        start_time=now + timedelta(minutes=45),
        end_time=now + timedelta(hours=2, minutes=45),
    )

    teacher_login = login_user(client, email=seeded["teacher"].email)
    assert teacher_login.status_code == 200
    teacher_token = teacher_login.json()["token"]

    response = client.get(
        "/notifications",
        headers=auth_headers(teacher_token),
    )
    assert response.status_code == 200
    notifications = response.json()
    assert len(notifications) == 1
    assert notifications[0]["type"] == "class_starting_soon"
    assert notifications[0]["data"]["class_id"] == seeded["class"].id

    db_session.expire_all()
    cls = db_session.query(Class).filter(Class.id == seeded["class"].id).first()
    assert cls is not None
    assert cls.starting_soon_notified_at is not None


def test_notifications_endpoint_normalizes_legacy_notification_text(client, db_session):
    teacher = seed_user(db_session, role="teacher", full_name="Teacher Legacy Notification")
    login_response = login_user(client, email=teacher.email)
    assert login_response.status_code == 200
    token = login_response.json()["token"]

    legacy_refund_notification = Notification(
        id=str(uuid.uuid4()),
        user_id=teacher.id,
        type="refund_issued",
        title="?? ghi nh?n ho?n ph? t?o l?p",
        body=(
            "H? th?ng ?? ghi nh?n kho?n ho?n ph? t?o l?p 2.000 VND cho l?p 'Legacy'. "
            "Kho?n n?y ch?a ??ng ngh?a ti?n ?? v? t?i kho?n ng?n h?ng c?a tutor."
        ),
        data=json.dumps(
            {
                "class_title": "Legacy",
                "refund_scope": "class_creation_fee",
                "refund_status": "legacy_recorded",
                "refund_amount": "2000",
                "refund_reason": "Khong du hoc vien toi thieu truoc 4 gio",
            },
            ensure_ascii=False,
        ),
        is_read=False,
        created_at=datetime.now(timezone.utc) - timedelta(minutes=1),
    )
    legacy_cancelled_notification = Notification(
        id=str(uuid.uuid4()),
        user_id=teacher.id,
        type="class_cancelled",
        title="Lớp học đã bị hủy",
        body="Lớp 'Legacy' đã bị hủy. Lý do: Khong du hoc vien toi thieu truoc 4 gio.",
        data=json.dumps(
            {
                "class_title": "Legacy",
                "cancellation_reason": "Khong du hoc vien toi thieu truoc 4 gio",
            },
            ensure_ascii=False,
        ),
        is_read=False,
        created_at=datetime.now(timezone.utc),
    )
    db_session.add_all([legacy_refund_notification, legacy_cancelled_notification])
    db_session.commit()

    response = client.get("/notifications", headers=auth_headers(token))
    assert response.status_code == 200
    items = response.json()

    refund_item = next(item for item in items if item["id"] == legacy_refund_notification.id)
    assert refund_item["title"] == "Đã ghi nhận hoàn phí tạo lớp"
    assert (
        refund_item["body"]
        == "Hệ thống đã ghi nhận khoản hoàn phí tạo lớp 2.000 VND cho lớp 'Legacy'. "
        "Khoản này chưa đồng nghĩa tiền đã về tài khoản ngân hàng của tutor."
    )
    assert refund_item["data"]["refund_reason"] == "Không đủ học viên tối thiểu trước 4 giờ"

    cancelled_item = next(
        item for item in items if item["id"] == legacy_cancelled_notification.id
    )
    assert (
        cancelled_item["body"]
        == "Lớp 'Legacy' đã bị hủy. Lý do: Không đủ học viên tối thiểu trước 4 giờ."
    )
    assert (
        cancelled_item["data"]["cancellation_reason"]
        == "Không đủ học viên tối thiểu trước 4 giờ"
    )


def test_notifications_websocket_emits_change_event(client, db_session):
    teacher = seed_user(db_session, role="teacher", full_name="Teacher Live Flow")
    login_response = login_user(client, email=teacher.email)
    assert login_response.status_code == 200
    token = login_response.json()["token"]

    with client.websocket_connect(f"/notifications/ws?token={token}") as websocket:
        initial_event = websocket.receive_json()
        assert initial_event["type"] in {"notifications_changed", "heartbeat"}

        db_session.add(
            Notification(
                id="notif-live-001",
                user_id=teacher.id,
                type="payout_updated",
                title="Realtime notification",
                body="Realtime body",
                is_read=False,
                created_at=datetime.now(timezone.utc),
            )
        )
        db_session.commit()

        changed_event = None
        for _ in range(5):
            event = websocket.receive_json()
            if event["type"] == "notifications_changed" and event["unread_count"] == 1:
                changed_event = event
                break

        assert changed_event is not None
        assert changed_event["latest_notification_id"] == "notif-live-001"
