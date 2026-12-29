"""Tim, loc, sap xep lop va danh sach cho (Bao toi khi co cho)."""
import uuid
from datetime import datetime, timedelta, timezone
from decimal import Decimal

from models.class_ import Class
from models.notification import Notification
from models.teacher_profile import TeacherProfile
from pydantic_schemas.payment import calculate_creation_fee
from routes import payments as payments_routes
from tests.helpers import (
    auth_headers,
    create_topic,
    login_user,
    seed_paid_class_with_held_booking,
    seed_user,
)

VN = timezone(timedelta(hours=7))


def _token(client, user) -> str:
    return login_user(client, email=user.email).json()["token"]


def _vn_tomorrow_at(hour: int, days: int = 1) -> datetime:
    day = (datetime.now(VN) + timedelta(days=days)).date()
    return datetime(day.year, day.month, day.day, hour, 0, tzinfo=VN).astimezone(timezone.utc)


def _make_class(
    db,
    *,
    teacher,
    topic,
    title: str,
    start: datetime,
    tuition: int,
    max_participants: int = 4,
    current: int = 0,
    level: str = "beginner",
    address: str = "56 Dịch Vọng Hậu, Cầu Giấy, Hà Nội",
) -> Class:
    price = Decimal(tuition * max_participants)
    cls = Class(
        id=str(uuid.uuid4()),
        teacher_id=teacher.id,
        topic_id=topic.id,
        topic=topic.name,
        title=title,
        level=level,
        location_name="Quán học",
        location_address=address,
        start_time=start,
        end_time=start + timedelta(minutes=90),
        min_participants=1,
        max_participants=max_participants,
        current_participants=current,
        price=price,
        creation_fee_amount=calculate_creation_fee(price),
        creation_payment_status="paid",
        status="scheduled",
    )
    db.add(cls)
    db.commit()
    return cls


def _titles(response) -> list[str]:
    assert response.status_code == 200, response.text
    return [item["title"] for item in response.json()]


def test_upcoming_filters_sorts_and_paginates(client, db_session):
    teacher = seed_user(db_session, role="teacher", full_name="Tutor Filter")
    db_session.add(TeacherProfile(user_id=teacher.id, rating_avg=Decimal("4.5")))
    db_session.commit()
    student = seed_user(db_session, role="student")
    talk = create_topic(db_session, name="Giao tiếp")
    ielts = create_topic(db_session, name="IELTS")
    _make_class(db_session, teacher=teacher, topic=talk, title="Morning Talk", start=_vn_tomorrow_at(9), tuition=100000)
    _make_class(
        db_session, teacher=teacher, topic=talk, title="Evening Talk", start=_vn_tomorrow_at(19),
        tuition=150000, address="24 Đinh Tiên Hoàng, Hoàn Kiếm, Hà Nội",
    )
    _make_class(
        db_session, teacher=teacher, topic=ielts, title="IELTS Full", start=_vn_tomorrow_at(10),
        tuition=200000, max_participants=2, current=2, level="advanced",
    )
    _make_class(db_session, teacher=teacher, topic=ielts, title="IELTS Later", start=_vn_tomorrow_at(15, days=5), tuition=250000)
    headers = auth_headers(_token(client, student))

    assert _titles(client.get("/classes/upcoming", headers=headers)) == [
        "Morning Talk", "IELTS Full", "Evening Talk", "IELTS Later",
    ]
    assert _titles(client.get("/classes/upcoming?topic=IELTS", headers=headers)) == ["IELTS Full", "IELTS Later"]
    assert _titles(client.get("/classes/upcoming?level=advanced", headers=headers)) == ["IELTS Full"]
    assert _titles(client.get("/classes/upcoming?hide_full=true", headers=headers)) == [
        "Morning Talk", "Evening Talk", "IELTS Later",
    ]
    assert _titles(client.get("/classes/upcoming?district=Hoàn Kiếm", headers=headers)) == ["Evening Talk"]
    assert _titles(client.get("/classes/upcoming?time_of_day=evening", headers=headers)) == ["Evening Talk"]
    assert _titles(client.get("/classes/upcoming?price_min=120000&price_max=210000", headers=headers)) == [
        "IELTS Full", "Evening Talk",
    ]
    tomorrow = (datetime.now(VN) + timedelta(days=1)).date().isoformat()
    assert _titles(
        client.get(f"/classes/upcoming?date_from={tomorrow}&date_to={tomorrow}", headers=headers)
    ) == ["Morning Talk", "IELTS Full", "Evening Talk"]
    # Lop da du luon xep cuoi khi sap xep theo gia
    assert _titles(client.get("/classes/upcoming?sort=price_asc", headers=headers)) == [
        "Morning Talk", "Evening Talk", "IELTS Later", "IELTS Full",
    ]
    assert _titles(client.get("/classes/upcoming?q=later", headers=headers)) == ["IELTS Later"]
    assert _titles(client.get("/classes/upcoming?limit=2&offset=1", headers=headers)) == ["IELTS Full", "Evening Talk"]

    full = next(item for item in client.get("/classes/upcoming", headers=headers).json() if item["title"] == "IELTS Full")
    assert full["is_full"] is True
    assert full["seats_left"] == 0
    assert Decimal(str(full["tuition_amount"])) == Decimal("200000")
    assert full["location_district"] == "Cầu Giấy"
    assert Decimal(str(full["teacher"]["rating_avg"])) == Decimal("4.5")
    assert full["is_registered"] is False


def test_filter_options_lists_topic_counts_and_districts(client, db_session):
    teacher = seed_user(db_session, role="teacher")
    student = seed_user(db_session, role="student")
    talk = create_topic(db_session, name="Giao tiếp")
    _make_class(db_session, teacher=teacher, topic=talk, title="A", start=_vn_tomorrow_at(9), tuition=100000)
    _make_class(
        db_session, teacher=teacher, topic=talk, title="B", start=_vn_tomorrow_at(11), tuition=100000,
        address="28 Triệu Việt Vương, Hai Bà Trưng, Hà Nội",
    )

    response = client.get("/classes/filter-options", headers=auth_headers(_token(client, student)))

    assert response.status_code == 200
    body = response.json()
    assert {"name": "Giao tiếp", "count": 2} in body["topics"]
    assert {"Cầu Giấy", "Hai Bà Trưng"} <= set(body["districts"])
    assert body["levels"] == ["beginner", "intermediate", "advanced"]


def test_waitlist_join_rules_and_seat_available_notification(client, db_session):
    start = datetime.now(timezone.utc) + timedelta(days=2)
    seeded = seed_paid_class_with_held_booking(
        db_session, start_time=start, end_time=start + timedelta(hours=1)
    )
    cls = seeded["class"]
    registered_student = seeded["student"]
    waiting_student = seed_user(db_session, role="student")
    teacher_token = _token(client, seeded["teacher"])
    waiting_headers = auth_headers(_token(client, waiting_student))
    db_session.commit()

    listing = client.get("/classes/upcoming", headers=auth_headers(_token(client, registered_student))).json()
    assert next(item for item in listing if item["id"] == cls.id)["is_registered"] is True

    assert client.post(f"/classes/{cls.id}/waitlist", headers=auth_headers(teacher_token)).status_code == 403
    assert (
        client.post(f"/classes/{cls.id}/waitlist", headers=auth_headers(_token(client, registered_student))).status_code
        == 400
    )
    joined = client.post(f"/classes/{cls.id}/waitlist", headers=waiting_headers)
    assert joined.status_code == 201
    assert joined.json() == {"class_id": cls.id, "in_waitlist": True, "waitlist_count": 1}
    # Goi lai khong tao trung
    assert client.post(f"/classes/{cls.id}/waitlist", headers=waiting_headers).json()["waitlist_count"] == 1
    item = next(i for i in client.get("/classes/upcoming", headers=waiting_headers).json() if i["id"] == cls.id)
    assert item["in_waitlist"] is True and item["is_full"] is True

    # Booking dang giu cho duoc hoan tien truoc gio hoc -> lop co cho, bao nguoi cho
    payments_routes._refund_booking(
        db_session, seeded["booking"], seeded["tuition_payment"], "Hoan tien thu nghiem", cls=cls
    )
    db_session.commit()
    db_session.refresh(cls)
    assert cls.current_participants == 0
    notifications = (
        db_session.query(Notification)
        .filter(Notification.user_id == waiting_student.id, Notification.type == "class_seat_available")
        .all()
    )
    assert len(notifications) == 1
    item = next(i for i in client.get("/classes/upcoming", headers=waiting_headers).json() if i["id"] == cls.id)
    assert item["in_waitlist"] is False and item["waitlist_count"] == 0

    # Lop con cho thi khong vao danh sach cho
    assert client.post(f"/classes/{cls.id}/waitlist", headers=waiting_headers).status_code == 400
    left = client.delete(f"/classes/{cls.id}/waitlist", headers=waiting_headers)
    assert left.status_code == 200 and left.json()["in_waitlist"] is False
