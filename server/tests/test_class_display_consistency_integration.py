"""Thong tin lop hien thi giong nhau giua cac man: si so, danh sach hoc vien, so buoi day."""
from datetime import datetime, timedelta, timezone

from models.booking import Booking
from models.teacher_profile import TeacherProfile
from tests.helpers import (
    auth_headers,
    login_user,
    seed_paid_class_with_held_booking,
    seed_paid_class_with_held_bookings,
)
from tests.test_complaint_payout_integration import JOB_HEADERS


def _token(client, user):
    response = login_user(client, email=user.email)
    assert response.status_code == 200
    return response.json()["token"]


def _ids(response):
    assert response.status_code == 200, response.text
    return [item["id"] for item in response.json()]


def test_ongoing_class_stays_in_upcoming_lists_until_it_ends(client, db_session):
    now = datetime.now(timezone.utc)
    seed = seed_paid_class_with_held_booking(
        db_session,
        start_time=now - timedelta(minutes=30),
        end_time=now + timedelta(minutes=60),
        class_status="scheduled",
    )
    cls = seed["class"]
    student_token = _token(client, seed["student"])
    teacher_token = _token(client, seed["teacher"])

    assert cls.id in _ids(client.get("/classes/registered", headers=auth_headers(student_token)))
    assert cls.id not in _ids(
        client.get("/classes/registered?past=true", headers=auth_headers(student_token))
    )
    assert cls.id in _ids(client.get("/classes/my", headers=auth_headers(teacher_token)))
    assert cls.id not in _ids(
        client.get("/classes/my?past=true", headers=auth_headers(teacher_token))
    )


def test_teacher_class_detail_lists_only_paid_students(client, db_session):
    seed = seed_paid_class_with_held_bookings(
        db_session,
        student_count=3,
        start_time=datetime.now(timezone.utc) + timedelta(days=1),
        end_time=datetime.now(timezone.utc) + timedelta(days=1, hours=1),
    )
    cls = seed["class"]
    paid, pending, refunded = seed["bookings"]
    pending.status = "payment_pending"
    pending.payment_status = "pending"
    refunded.status = "refunded"
    refunded.payment_status = "refunded"
    cls.current_participants = 1
    db_session.commit()

    response = client.get(f"/classes/{cls.id}", headers=auth_headers(_token(client, seed["teacher"])))
    assert response.status_code == 200, response.text
    body = response.json()
    assert [s["id"] for s in body["enrolled_students"]] == [paid.student_id]
    assert len(body["enrolled_students"]) == body["current_participants"]


def test_teacher_profile_counts_real_students_and_completed_sessions(client, db_session):
    seed = seed_paid_class_with_held_bookings(db_session, student_count=2)
    teacher = seed["teacher"]
    # Hoc vien da duoc hoan tien khong tinh vao so hoc vien
    extra = seed_paid_class_with_held_bookings(
        db_session,
        teacher=teacher,
        student_count=1,
        start_time=datetime.now(timezone.utc) + timedelta(days=1),
        end_time=datetime.now(timezone.utc) + timedelta(days=1, hours=1),
    )
    refunded: Booking = extra["bookings"][0]
    refunded.status = "refunded"
    db_session.commit()

    assert client.post("/payments/jobs/release-eligible-payouts", headers=JOB_HEADERS).status_code == 200
    db_session.expire_all()
    profile = db_session.query(TeacherProfile).filter(TeacherProfile.user_id == teacher.id).first()
    assert profile.total_sessions == 1

    response = client.get(f"/profile/{teacher.id}", headers=auth_headers(_token(client, teacher)))
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["total_students"] == 2
    assert body["total_sessions"] == 1


def test_class_code_uses_vietnam_date():
    from types import SimpleNamespace

    from class_code import build_class_code

    # 06:30 sang 03/01 gio Viet Nam = 23:30 ngay 02/01 UTC
    cls = SimpleNamespace(
        id="abcd1234-0000",
        start_time=datetime(2027, 1, 2, 23, 30, tzinfo=timezone.utc),
    )
    assert build_class_code(cls) == "CLS-270103-ABCD"
