from collections import defaultdict
from datetime import date, datetime, time, timedelta, timezone
import os
from typing import Optional
import uuid

from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy import and_, case, func, or_
from sqlalchemy.orm import Session

from database import get_db
from learning_location_service import get_active_learning_location_or_400
from middleware.auth_middleware import auth_middleware
from models.booking import Booking
from models.class_ import Class
from models.class_waitlist import ClassWaitlist
from models.learning_location import LearningLocation
from models.teacher_profile import TeacherProfile
from models.topic import Topic
from models.tutor_review import TutorReview
from models.user import User
from notification_service import dispatch_due_class_starting_soon_notifications
from pydantic_schemas.class_create import ClassCreate
from pydantic_schemas.class_response import (
    ClassDetailResponse,
    ClassFilterOptionsResponse,
    ClassResponse,
    ClassWaitlistResponse,
    EnrolledStudentBrief,
    StudentClassBookingStatusResponse,
    TeacherBrief,
    TopicCount,
)
from pydantic_schemas.payment import calculate_creation_fee, calculate_student_tuition
from pydantic_schemas.tutor_review import (
    StudentTutorReviewStatusResponse,
    TutorReviewRequest,
    TutorReviewResponse,
)
from topic_service import ensure_topic_record, resolve_class_topic_label
from booking_policy import build_student_booking_status, contact_window_open, underfilled_cancel_at
from class_code import build_class_code

router = APIRouter()
ECONNECT_HOTLINE = "0335837165"


def _allow_direct_class_creation() -> bool:
    raw_value = os.getenv("ALLOW_DIRECT_CLASS_CREATION", "")
    return raw_value.strip().lower() in {"1", "true", "yes", "on"}


def _build_class_code(cls) -> str:
    return build_class_code(cls)


def _serialize_tutor_review(review: TutorReview) -> TutorReviewResponse:
    return TutorReviewResponse(
        id=review.id,
        class_id=review.class_id,
        booking_id=review.booking_id,
        teacher_id=review.teacher_id,
        student_id=review.student_id,
        rating=review.rating,
        comment=review.comment,
        created_at=review.created_at,
        updated_at=review.updated_at,
    )


def _refresh_teacher_review_stats(db: Session, teacher_id: str) -> None:
    teacher_profile = (
        db.query(TeacherProfile).filter(TeacherProfile.user_id == teacher_id).first()
    )
    if not teacher_profile:
        return

    count = (
        db.query(func.count(TutorReview.id))
        .filter(TutorReview.teacher_id == teacher_id)
        .scalar()
    ) or 0
    average = (
        db.query(func.avg(TutorReview.rating))
        .filter(TutorReview.teacher_id == teacher_id)
        .scalar()
    )

    teacher_profile.total_reviews = int(count)
    teacher_profile.rating_avg = round(float(average or 0), 1)


def _find_student_booking_for_review(
    db: Session,
    *,
    class_id: str,
    student_id: str,
) -> Booking | None:
    return (
        db.query(Booking)
        .filter(
            Booking.class_id == class_id,
            Booking.student_id == student_id,
            Booking.status.in_(["confirmed", "completed"]),
            Booking.payment_status == "paid",
        )
        .first()
    )


def _build_student_tutor_review_status_response(
    db: Session,
    *,
    cls: Class,
    student_id: str,
) -> StudentTutorReviewStatusResponse:
    booking = _find_student_booking_for_review(
        db,
        class_id=cls.id,
        student_id=student_id,
    )
    review = (
        db.query(TutorReview)
        .filter(TutorReview.class_id == cls.id, TutorReview.student_id == student_id)
        .first()
    )

    if booking is None:
        return StudentTutorReviewStatusResponse(
            class_id=cls.id,
            can_review=False,
            already_reviewed=review is not None,
            hotline=ECONNECT_HOTLINE,
            reason="Bạn cần đăng ký và thanh toán buổi học này trước khi gửi đánh giá.",
            review=_serialize_tutor_review(review) if review else None,
        )

    if review is not None:
        return StudentTutorReviewStatusResponse(
            class_id=cls.id,
            can_review=False,
            already_reviewed=True,
            hotline=ECONNECT_HOTLINE,
            reason="Bạn đã gửi đánh giá cho buổi học này.",
            review=_serialize_tutor_review(review),
        )

    if cls.end_time > datetime.now(timezone.utc):
        return StudentTutorReviewStatusResponse(
            class_id=cls.id,
            can_review=False,
            already_reviewed=review is not None,
            hotline=ECONNECT_HOTLINE,
            reason="Bạn chỉ có thể gửi đánh giá sau khi buổi học kết thúc.",
            review=_serialize_tutor_review(review) if review else None,
        )

    return StudentTutorReviewStatusResponse(
        class_id=cls.id,
        can_review=True,
        already_reviewed=review is not None,
        hotline=ECONNECT_HOTLINE,
        reason=None,
        review=_serialize_tutor_review(review) if review else None,
    )


VN_TZ = timezone(timedelta(hours=7))
ACTIVE_BOOKING_STATUSES = ("confirmed", "completed")
UPCOMING_SORTS = {"soonest", "price_asc", "rating_desc", "almost_full"}
TIME_OF_DAY_HOURS = {"morning": (0, 12), "afternoon": (12, 18), "evening": (18, 24)}


def _location_district(address: Optional[str]) -> Optional[str]:
    """Dia chi dang 'so nha, Quan, Thanh pho' -> 'Quan'."""
    parts = [part.strip() for part in (address or "").split(",") if part.strip()]
    if len(parts) >= 3:
        return parts[-2]
    return None


def _viewer_class_flags(
    db: Session,
    viewer_id: Optional[str],
    class_ids: list[str],
) -> tuple[set[str], set[str], dict[str, int]]:
    """(lop viewer da dang ky, lop viewer dang cho, so nguoi cho moi lop)."""
    if not class_ids:
        return set(), set(), {}
    waitlist_counts = dict(
        db.query(ClassWaitlist.class_id, func.count(ClassWaitlist.id))
        .filter(ClassWaitlist.class_id.in_(class_ids), ClassWaitlist.notified_at.is_(None))
        .group_by(ClassWaitlist.class_id)
        .all()
    )
    if not viewer_id:
        return set(), set(), waitlist_counts
    registered = {
        class_id
        for (class_id,) in db.query(Booking.class_id).filter(
            Booking.class_id.in_(class_ids),
            Booking.student_id == viewer_id,
            Booking.status.in_(ACTIVE_BOOKING_STATUSES),
            Booking.payment_status == "paid",
        )
    }
    waiting = {
        class_id
        for (class_id,) in db.query(ClassWaitlist.class_id).filter(
            ClassWaitlist.class_id.in_(class_ids),
            ClassWaitlist.student_id == viewer_id,
            ClassWaitlist.notified_at.is_(None),
        )
    }
    return registered, waiting, waitlist_counts


def _to_class_response(
    cls: Class,
    teacher_user: User,
    teacher_profile: Optional[TeacherProfile],
    *,
    topic_name: str,
    location_notes_lookup: Optional[dict[tuple[str, str], str]] = None,
    is_registered: bool = False,
    in_waitlist: bool = False,
    waitlist_count: int = 0,
) -> ClassResponse:
    location_notes = cls.location_notes
    if (location_notes is None or not location_notes.strip()) and location_notes_lookup:
        location_notes = location_notes_lookup.get(
            _location_lookup_key(cls.location_name, cls.location_address)
        )

    return ClassResponse(
        id=cls.id,
        class_code=_build_class_code(cls),
        title=cls.title,
        description=cls.description,
        level=cls.level,
        location_name=cls.location_name,
        location_address=cls.location_address,
        location_notes=location_notes,
        start_time=cls.start_time,
        end_time=cls.end_time,
        min_participants=cls.min_participants,
        max_participants=cls.max_participants,
        current_participants=cls.current_participants,
        minimum_participants_reached=cls.minimum_participants_reached,
        tutor_confirmation_status=cls.tutor_confirmation_status,
        tutor_confirmed_at=cls.tutor_confirmed_at,
        price=cls.price,
        thumbnail_url=cls.thumbnail_url,
        material_url=cls.material_url,
        material_file_name=cls.material_file_name,
        status=cls.status,
        topic=topic_name,
        teacher=TeacherBrief(
            id=teacher_user.id,
            full_name=teacher_user.full_name,
            avatar_url=teacher_user.avatar_url,
            rating_avg=teacher_profile.rating_avg if teacher_profile else None,
            total_sessions=teacher_profile.total_sessions if teacher_profile else None,
            total_reviews=teacher_profile.total_reviews if teacher_profile else None,
        ),
        tuition_amount=(
            calculate_student_tuition(cls.price, cls.max_participants)
            if cls.max_participants
            else None
        ),
        seats_left=max(cls.max_participants - cls.current_participants, 0),
        is_full=cls.current_participants >= cls.max_participants,
        location_district=_location_district(cls.location_address),
        underfilled_cancel_at=underfilled_cancel_at(cls),
        is_registered=is_registered,
        teacher_phone=(
            teacher_user.phone if is_registered and contact_window_open(cls) else None
        ),
        in_waitlist=in_waitlist,
        waitlist_count=waitlist_count,
    )


def _topic_filter_expression(raw_topic: str):
    normalized = raw_topic.strip().lower()
    return or_(
        func.lower(Class.topic).contains(normalized),
        func.lower(func.coalesce(Topic.name, "")).contains(normalized),
    )


def _location_lookup_key(
    location_name: Optional[str],
    location_address: Optional[str],
) -> tuple[str, str]:
    return (
        (location_name or "").strip().lower(),
        (location_address or "").strip().lower(),
    )


def _build_location_notes_lookup(
    db: Session,
    classes: list[Class],
) -> Optional[dict[tuple[str, str], str]]:
    needs_fallback = any(not (cls.location_notes or "").strip() for cls in classes)
    if not needs_fallback:
        return None

    lookup: dict[tuple[str, str], str] = {}
    rows = (
        db.query(LearningLocation)
        .filter(
            LearningLocation.is_active.is_(True),
            LearningLocation.notes.is_not(None),
        )
        .all()
    )
    for location in rows:
        notes = (location.notes or "").strip()
        if not notes:
            continue
        lookup.setdefault(
            _location_lookup_key(location.name, location.address),
            location.notes,
        )
    return lookup or None


def _build_student_booking_status_response(
    db: Session,
    *,
    cls: Class,
    student_id: str,
) -> StudentClassBookingStatusResponse:
    return build_student_booking_status(db, cls=cls, student_id=student_id)


@router.get("/income")
def get_income_stats(
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    teacher = db.query(User).filter(User.id == user_dict["uid"]).first()
    if not teacher or teacher.role != "teacher":
        raise HTTPException(status_code=403, detail="Chi giao vien moi co the xem thu nhap")

    now = datetime.now(timezone.utc)
    this_month = now.month
    this_year = now.year
    last_month = this_month - 1 if this_month > 1 else 12
    last_month_year = this_year if this_month > 1 else this_year - 1

    rows = (
        db.query(Booking, Class)
        .join(Class, Booking.class_id == Class.id)
        .filter(
            Class.teacher_id == teacher.id,
            Booking.status.in_(["confirmed", "completed"]),
        )
        .all()
    )

    total_income = 0.0
    this_month_income = 0.0
    last_month_income = 0.0
    monthly: dict[str, float] = defaultdict(float)

    for booking, cls in rows:
        income_amount = float(booking.tuition_amount)
        total_income += income_amount

        booked_at = booking.booked_at
        key = f"{booked_at.year}-{str(booked_at.month).zfill(2)}"
        monthly[key] += income_amount

        if booked_at.year == this_year and booked_at.month == this_month:
            this_month_income += income_amount
        if booked_at.year == last_month_year and booked_at.month == last_month:
            last_month_income += income_amount

    breakdown = []
    for i in range(5, -1, -1):
        month = now.month - i
        year = now.year
        while month <= 0:
            month += 12
            year -= 1
        key = f"{year}-{str(month).zfill(2)}"
        breakdown.append({"month": key, "income": monthly.get(key, 0.0)})

    completed_classes = (
        db.query(Class)
        .filter(Class.teacher_id == teacher.id, Class.start_time <= now)
        .count()
    )

    return {
        "total_income": total_income,
        "this_month_income": this_month_income,
        "last_month_income": last_month_income,
        "completed_classes": completed_classes,
        "monthly_breakdown": breakdown,
    }


@router.get("/my", response_model=list[ClassResponse])
def get_my_classes(
    past: bool = Query(default=False, description="True = lop da day, False = lop sap day"),
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    teacher = db.query(User).filter(User.id == user_dict["uid"]).first()
    if not teacher or teacher.role != "teacher":
        raise HTTPException(status_code=403, detail="Chi giao vien moi co the xem lop cua minh")

    teacher_profile = db.query(TeacherProfile).filter(TeacherProfile.user_id == teacher.id).first()
    now = datetime.now(timezone.utc)

    query = (
        db.query(Class, Topic)
        .outerjoin(Topic, Class.topic_id == Topic.id)
        .filter(Class.teacher_id == teacher.id)
    )

    # Lop dang dien ra van thuoc "sap day" cho den khi ket thuc.
    if past:
        query = query.filter(
            or_(
                Class.end_time <= now,
                and_(Class.start_time <= now, Class.status != "scheduled"),
            )
        ).order_by(Class.start_time.desc())
    else:
        query = query.filter(
            Class.end_time > now,
            Class.status == "scheduled",
        ).order_by(Class.start_time.asc())

    rows = query.all()
    location_notes_lookup = _build_location_notes_lookup(
        db,
        [cls for cls, _ in rows],
    )
    return [
        _to_class_response(
            cls,
            teacher,
            teacher_profile,
            topic_name=resolve_class_topic_label(cls, topic=tp),
            location_notes_lookup=location_notes_lookup,
        )
        for cls, tp in rows
    ]


def _split_csv(raw: Optional[str]) -> list[str]:
    return [item.strip() for item in (raw or "").split(",") if item.strip()]


def _vn_day_start_utc(day: date) -> datetime:
    return datetime.combine(day, time.min, tzinfo=VN_TZ).astimezone(timezone.utc)


@router.get("/upcoming", response_model=list[ClassResponse])
def get_upcoming_classes(
    topic: Optional[str] = Query(default=None, description="Chu de, nhieu gia tri cach nhau bang dau phay"),
    q: Optional[str] = Query(default=None, description="Tim theo ten lop, chu de, gia su hoac ma lop"),
    level: Optional[str] = Query(default=None, description="beginner,intermediate,advanced"),
    date_from: Optional[date] = Query(default=None, description="Ngay bat dau (gio Viet Nam), YYYY-MM-DD"),
    date_to: Optional[date] = Query(default=None, description="Ngay ket thuc (gom ca ngay nay)"),
    time_of_day: Optional[str] = Query(default=None, description="morning,afternoon,evening (gio Viet Nam)"),
    district: Optional[str] = Query(default=None, description="Quan/huyen, nhieu gia tri cach nhau bang dau phay"),
    price_min: Optional[int] = Query(default=None, ge=0, description="Hoc phi moi hoc vien toi thieu"),
    price_max: Optional[int] = Query(default=None, ge=0, description="Hoc phi moi hoc vien toi da"),
    hide_full: bool = Query(default=False, description="An lop da du hoc vien"),
    sort: str = Query(default="soonest", description="soonest | price_asc | rating_desc | almost_full"),
    limit: int = Query(default=20, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    notified = dispatch_due_class_starting_soon_notifications(db, target_user_id=user_dict["uid"])
    if notified:
        db.commit()
    else:
        db.rollback()

    now = datetime.now(timezone.utc)
    query = (
        db.query(Class, Topic, User, TeacherProfile)
        .outerjoin(Topic, Class.topic_id == Topic.id)
        .join(User, Class.teacher_id == User.id)
        .outerjoin(TeacherProfile, TeacherProfile.user_id == User.id)
        .filter(Class.start_time > now, Class.status == "scheduled")
    )

    topics = _split_csv(topic)
    if topics:
        query = query.filter(or_(*[_topic_filter_expression(item) for item in topics]))
    levels = _split_csv(level)
    if levels:
        query = query.filter(Class.level.in_(levels))
    if date_from:
        query = query.filter(Class.start_time >= _vn_day_start_utc(date_from))
    if date_to:
        query = query.filter(Class.start_time < _vn_day_start_utc(date_to + timedelta(days=1)))
    periods = [TIME_OF_DAY_HOURS[item] for item in _split_csv(time_of_day) if item in TIME_OF_DAY_HOURS]
    if periods:
        local_hour = func.extract("hour", func.timezone("Asia/Ho_Chi_Minh", Class.start_time))
        query = query.filter(or_(*[(local_hour >= lo) & (local_hour < hi) for lo, hi in periods]))
    districts = _split_csv(district)
    if districts:
        query = query.filter(
            or_(*[func.lower(func.coalesce(Class.location_address, "")).contains(f", {item.lower()},") for item in districts])
        )
    tuition = Class.price / func.nullif(Class.max_participants, 0)
    if price_min is not None:
        query = query.filter(tuition >= price_min)
    if price_max is not None:
        query = query.filter(tuition <= price_max)
    if hide_full:
        query = query.filter(Class.current_participants < Class.max_participants)

    keyword = (q or "").strip().lower()
    if keyword:
        query = query.filter(
            or_(
                func.lower(Class.title).contains(keyword),
                func.lower(func.coalesce(Class.topic, "")).contains(keyword),
                func.lower(func.coalesce(Topic.name, "")).contains(keyword),
                func.lower(User.full_name).contains(keyword),
            )
        )

    # Lop da du luon xep sau lop con cho
    full_last = case((Class.current_participants >= Class.max_participants, 1), else_=0)
    sort_key = sort if sort in UPCOMING_SORTS else "soonest"
    if sort_key == "price_asc":
        order = [full_last, tuition.asc(), Class.start_time.asc()]
    elif sort_key == "rating_desc":
        order = [full_last, TeacherProfile.rating_avg.desc().nulls_last(), Class.start_time.asc()]
    elif sort_key == "almost_full":
        order = [full_last, (Class.max_participants - Class.current_participants).asc(), Class.start_time.asc()]
    else:
        order = [Class.start_time.asc(), full_last]
    rows = query.order_by(*order, Class.id.asc()).offset(offset).limit(limit).all()

    classes = [cls for cls, *_ in rows]
    registered, waiting, waitlist_counts = _viewer_class_flags(
        db, user_dict["uid"], [cls.id for cls in classes]
    )
    location_notes_lookup = _build_location_notes_lookup(db, classes)
    return [
        _to_class_response(
            cls,
            teacher_user,
            teacher_profile,
            topic_name=resolve_class_topic_label(cls, topic=tp),
            location_notes_lookup=location_notes_lookup,
            is_registered=cls.id in registered,
            in_waitlist=cls.id in waiting,
            waitlist_count=waitlist_counts.get(cls.id, 0),
        )
        for cls, tp, teacher_user, teacher_profile in rows
    ]


@router.get("/filter-options", response_model=ClassFilterOptionsResponse)
def get_class_filter_options(
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    now = datetime.now(timezone.utc)
    rows = (
        db.query(Class, Topic)
        .outerjoin(Topic, Class.topic_id == Topic.id)
        .filter(Class.start_time > now, Class.status == "scheduled")
        .all()
    )
    counts: dict[str, int] = defaultdict(int)
    for cls, tp in rows:
        label = resolve_class_topic_label(cls, topic=tp)
        if label:
            counts[label] += 1
    districts = {
        district
        for (address,) in db.query(LearningLocation.address).filter(LearningLocation.is_active.is_(True))
        if (district := _location_district(address))
    }
    districts.update(
        district for cls, _ in rows if (district := _location_district(cls.location_address))
    )
    return ClassFilterOptionsResponse(
        topics=[
            TopicCount(name=name, count=count)
            for name, count in sorted(counts.items(), key=lambda item: (-item[1], item[0]))
        ],
        districts=sorted(districts),
    )


@router.get("/registered", response_model=list[ClassResponse])
def get_registered_classes(
    past: bool = Query(default=False, description="True = lop da hoc, False = lop sap hoc"),
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    student = db.query(User).filter(User.id == user_dict["uid"]).first()
    if not student or student.role != "student":
        raise HTTPException(status_code=403, detail="Chi hoc vien moi co the xem lich hoc cua minh")

    now = datetime.now(timezone.utc)
    query = (
        db.query(Class, Topic, User, TeacherProfile)
        .join(Booking, Booking.class_id == Class.id)
        .outerjoin(Topic, Class.topic_id == Topic.id)
        .join(User, Class.teacher_id == User.id)
        .outerjoin(TeacherProfile, TeacherProfile.user_id == User.id)
        .filter(
            Booking.student_id == student.id,
            Booking.status.in_(["confirmed", "completed"]),
            Booking.payment_status == "paid",
        )
    )

    # Lop dang dien ra van thuoc "sap hoc" cho den khi ket thuc.
    if past:
        query = query.filter(Class.end_time <= now).order_by(Class.start_time.desc())
    else:
        query = query.filter(Class.end_time > now).order_by(Class.start_time.asc())

    rows = query.all()
    location_notes_lookup = _build_location_notes_lookup(
        db,
        [cls for cls, *_ in rows],
    )
    return [
        _to_class_response(
            cls,
            teacher_user,
            teacher_profile,
            topic_name=resolve_class_topic_label(cls, topic=tp),
            location_notes_lookup=location_notes_lookup,
            is_registered=True,
        )
        for cls, tp, teacher_user, teacher_profile in rows
    ]


@router.get("/by-code/{class_code}", response_model=ClassResponse)
def get_class_by_code(
    class_code: str,
    include_past: bool = Query(
        default=False,
        description="True = cho phep tim theo ma lop ca voi lop da ket thuc/da huy",
    ),
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    notified = dispatch_due_class_starting_soon_notifications(db, target_user_id=user_dict["uid"])
    if notified:
        db.commit()
    else:
        db.rollback()

    normalized_code = class_code.strip().upper()
    if not normalized_code:
        raise HTTPException(status_code=400, detail="Ma lop khong hop le")

    query = (
        db.query(Class, Topic, User, TeacherProfile)
        .outerjoin(Topic, Class.topic_id == Topic.id)
        .join(User, Class.teacher_id == User.id)
        .outerjoin(TeacherProfile, TeacherProfile.user_id == User.id)
    )

    if include_past:
        rows = query.order_by(Class.start_time.desc()).all()
    else:
        now = datetime.now(timezone.utc)
        rows = (
            query.filter(Class.start_time > now, Class.status == "scheduled")
            .order_by(Class.start_time.asc())
            .all()
        )

    for cls, tp, teacher_user, teacher_profile in rows:
        if _build_class_code(cls).upper() == normalized_code:
            location_notes_lookup = _build_location_notes_lookup(db, [cls])
            registered, waiting, waitlist_counts = _viewer_class_flags(
                db, user_dict["uid"], [cls.id]
            )
            return _to_class_response(
                cls,
                teacher_user,
                teacher_profile,
                topic_name=resolve_class_topic_label(cls, topic=tp),
                location_notes_lookup=location_notes_lookup,
                is_registered=cls.id in registered,
                in_waitlist=cls.id in waiting,
                waitlist_count=waitlist_counts.get(cls.id, 0),
            )

    raise HTTPException(status_code=404, detail="Khong tim thay lop hoc voi ma nay")


@router.get("/{class_id}/view", response_model=ClassResponse)
def get_class_for_viewer(
    class_id: str,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    """Thong tin mot lop theo id cho moi vai tro (man Chi tiet lop tai lai so lieu moi nhat)."""
    row = (
        db.query(Class, Topic, User, TeacherProfile)
        .outerjoin(Topic, Class.topic_id == Topic.id)
        .join(User, Class.teacher_id == User.id)
        .outerjoin(TeacherProfile, TeacherProfile.user_id == User.id)
        .filter(Class.id == class_id)
        .first()
    )
    if not row:
        raise HTTPException(status_code=404, detail="Khong tim thay lop hoc")
    cls, tp, teacher_user, teacher_profile = row
    registered, waiting, waitlist_counts = _viewer_class_flags(db, user_dict["uid"], [cls.id])
    return _to_class_response(
        cls,
        teacher_user,
        teacher_profile,
        topic_name=resolve_class_topic_label(cls, topic=tp),
        location_notes_lookup=_build_location_notes_lookup(db, [cls]),
        is_registered=cls.id in registered,
        in_waitlist=cls.id in waiting,
        waitlist_count=waitlist_counts.get(cls.id, 0),
    )


@router.get("/{class_id}/my-booking-status", response_model=StudentClassBookingStatusResponse)
def get_my_class_booking_status(
    class_id: str,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    student = db.query(User).filter(User.id == user_dict["uid"]).first()
    if not student or student.role != "student":
        raise HTTPException(status_code=403, detail="Chi hoc vien moi co the xem trang thai dang ky cua minh")

    cls = db.query(Class).filter(Class.id == class_id).first()
    if not cls:
        raise HTTPException(status_code=404, detail="Khong tim thay lop hoc")

    return _build_student_booking_status_response(
        db,
        cls=cls,
        student_id=student.id,
    )


@router.get(
    "/{class_id}/my-tutor-review",
    response_model=StudentTutorReviewStatusResponse,
)
def get_my_tutor_review(
    class_id: str,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    student = db.query(User).filter(User.id == user_dict["uid"]).first()
    if not student or student.role != "student":
        raise HTTPException(
            status_code=403,
            detail="Chỉ học viên mới có thể xem trạng thái đánh giá của mình",
        )

    cls = db.query(Class).filter(Class.id == class_id).first()
    if not cls:
        raise HTTPException(status_code=404, detail="Không tìm thấy buổi học")

    return _build_student_tutor_review_status_response(
        db,
        cls=cls,
        student_id=student.id,
    )


@router.put(
    "/{class_id}/my-tutor-review",
    response_model=StudentTutorReviewStatusResponse,
)
def upsert_my_tutor_review(
    class_id: str,
    payload: TutorReviewRequest,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    student = db.query(User).filter(User.id == user_dict["uid"]).first()
    if not student or student.role != "student":
        raise HTTPException(
            status_code=403,
            detail="Chỉ học viên mới có thể gửi đánh giá",
        )

    cls = db.query(Class).filter(Class.id == class_id).first()
    if not cls:
        raise HTTPException(status_code=404, detail="Không tìm thấy buổi học")

    booking = _find_student_booking_for_review(
        db,
        class_id=cls.id,
        student_id=student.id,
    )
    if booking is None:
        raise HTTPException(
            status_code=400,
            detail="Bạn chỉ có thể đánh giá buổi học đã đăng ký và thanh toán",
        )
    if cls.end_time > datetime.now(timezone.utc):
        raise HTTPException(
            status_code=400,
            detail="Buổi học chưa kết thúc, chưa thể gửi đánh giá",
        )

    review = (
        db.query(TutorReview)
        .filter(TutorReview.booking_id == booking.id)
        .first()
    )
    if review:
        raise HTTPException(
            status_code=400,
            detail="Bạn đã gửi đánh giá cho buổi học này.",
        )

    review = TutorReview(
        id=str(uuid.uuid4()),
        class_id=cls.id,
        booking_id=booking.id,
        teacher_id=cls.teacher_id,
        student_id=student.id,
        rating=payload.rating,
        comment=payload.comment,
    )
    db.add(review)

    db.flush()
    _refresh_teacher_review_stats(db, cls.teacher_id)
    db.commit()
    db.refresh(review)

    teacher_profile = (
        db.query(TeacherProfile).filter(TeacherProfile.user_id == cls.teacher_id).first()
    )
    if teacher_profile:
        db.refresh(teacher_profile)

    return _build_student_tutor_review_status_response(
        db,
        cls=cls,
        student_id=student.id,
    )


@router.get("/{class_id}", response_model=ClassDetailResponse)
def get_class_detail(
    class_id: str,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    teacher = db.query(User).filter(User.id == user_dict["uid"]).first()
    if not teacher or teacher.role != "teacher":
        raise HTTPException(status_code=403, detail="Chi giao vien moi co the xem chi tiet lop")

    row = (
        db.query(Class, Topic)
        .outerjoin(Topic, Class.topic_id == Topic.id)
        .filter(Class.id == class_id, Class.teacher_id == teacher.id)
        .first()
    )
    if not row:
        raise HTTPException(status_code=404, detail="Khong tim thay lop hoc")

    cls, topic = row
    teacher_profile = db.query(TeacherProfile).filter(TeacherProfile.user_id == teacher.id).first()

    bookings = (
        db.query(Booking, User)
        .join(User, Booking.student_id == User.id)
        # Cung dieu kien voi current_participants: chi hoc vien da thanh toan thanh cong.
        .filter(
            Booking.class_id == class_id,
            Booking.status.in_(["confirmed", "completed"]),
        )
        .order_by(Booking.booked_at.asc())
        .all()
    )

    show_phones = contact_window_open(cls)
    enrolled = [
        EnrolledStudentBrief(
            id=student.id,
            full_name=student.full_name,
            avatar_url=student.avatar_url,
            status=booking.status,
            booked_at=booking.booked_at,
            phone=student.phone if show_phones else None,
        )
        for booking, student in bookings
    ]

    base = _to_class_response(
        cls,
        teacher,
        teacher_profile,
        topic_name=resolve_class_topic_label(cls, topic=topic),
        location_notes_lookup=_build_location_notes_lookup(db, [cls]),
    )
    return ClassDetailResponse(**base.model_dump(), enrolled_students=enrolled)


@router.post("", response_model=ClassResponse, status_code=201)
def create_class(
    body: ClassCreate,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    if not _allow_direct_class_creation():
        raise HTTPException(
            status_code=410,
            detail="Direct class creation da bi tat. Hay su dung POST /payments/class-creation/request",
        )

    teacher = db.query(User).filter(User.id == user_dict["uid"]).first()
    if not teacher or teacher.role != "teacher":
        raise HTTPException(status_code=403, detail="Chi giao vien moi co the tao lop hoc")

    resolved_topic = ensure_topic_record(db, body.topic)
    selected_location = get_active_learning_location_or_400(db, body.location_id)
    creation_fee = calculate_creation_fee(body.price)

    new_class = Class(
        id=str(uuid.uuid4()),
        teacher_id=teacher.id,
        topic_id=resolved_topic.id,
        topic=resolved_topic.name,
        title=body.title,
        description=body.description,
        level=body.level,
        location_name=selected_location.name,
        location_address=selected_location.address,
        location_notes=selected_location.notes,
        latitude=selected_location.latitude,
        longitude=selected_location.longitude,
        start_time=body.start_time,
        end_time=body.end_time,
        min_participants=body.min_participants,
        max_participants=body.max_participants,
        current_participants=0,
        price=body.price,
        creation_fee_amount=creation_fee,
        creation_payment_status="paid",
        thumbnail_url=body.thumbnail_url,
        material_url=body.material_url,
        material_file_name=body.material_file_name,
        status="scheduled",
        tutor_payout_status="pending",
        tutor_payout_amount=0,
        minimum_participants_reached=False,
        tutor_confirmation_status="waiting_minimum",
    )

    db.add(new_class)
    db.commit()
    db.refresh(new_class)

    teacher_profile = db.query(TeacherProfile).filter(TeacherProfile.user_id == teacher.id).first()
    return _to_class_response(
        new_class,
        teacher,
        teacher_profile,
        topic_name=resolve_class_topic_label(new_class, topic=resolved_topic),
    )


def _waitlist_response(db: Session, class_id: str, student_id: str) -> ClassWaitlistResponse:
    _, waiting, counts = _viewer_class_flags(db, student_id, [class_id])
    return ClassWaitlistResponse(
        class_id=class_id,
        in_waitlist=class_id in waiting,
        waitlist_count=counts.get(class_id, 0),
    )


@router.post("/{class_id}/waitlist", response_model=ClassWaitlistResponse, status_code=201)
def join_class_waitlist(
    class_id: str,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    student = db.query(User).filter(User.id == user_dict["uid"]).first()
    if not student or student.role != "student":
        raise HTTPException(status_code=403, detail="Chi hoc vien moi co the dang ky cho cho trong")
    cls = db.query(Class).filter(Class.id == class_id).first()
    if not cls:
        raise HTTPException(status_code=404, detail="Khong tim thay lop hoc")
    if cls.status != "scheduled" or cls.start_time <= datetime.now(timezone.utc):
        raise HTTPException(status_code=400, detail="Lop hoc khong con nhan dang ky")
    if cls.current_participants < cls.max_participants:
        raise HTTPException(status_code=400, detail="Lop hoc van con cho, hay dang ky truc tiep")
    registered, _, _ = _viewer_class_flags(db, student.id, [cls.id])
    if cls.id in registered:
        raise HTTPException(status_code=400, detail="Ban da dang ky lop hoc nay")

    entry = (
        db.query(ClassWaitlist)
        .filter(ClassWaitlist.class_id == cls.id, ClassWaitlist.student_id == student.id)
        .first()
    )
    if entry is None:
        db.add(ClassWaitlist(id=str(uuid.uuid4()), class_id=cls.id, student_id=student.id))
    else:
        entry.notified_at = None
        entry.created_at = datetime.now(timezone.utc)
    db.commit()
    return _waitlist_response(db, cls.id, student.id)


@router.delete("/{class_id}/waitlist", response_model=ClassWaitlistResponse)
def leave_class_waitlist(
    class_id: str,
    db: Session = Depends(get_db),
    user_dict: dict = Depends(auth_middleware),
):
    db.query(ClassWaitlist).filter(
        ClassWaitlist.class_id == class_id,
        ClassWaitlist.student_id == user_dict["uid"],
    ).delete(synchronize_session=False)
    db.commit()
    return _waitlist_response(db, class_id, user_dict["uid"])
