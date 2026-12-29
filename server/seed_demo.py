"""
Du lieu demo de test app (gia su, lop hoc, chu de, dia diem).

Usage: python seed_demo.py            # tao/cap nhat du lieu demo
       python seed_demo.py --remove   # xoa toan bo du lieu demo

An toan voi payOS live:
- Gia su demo KHONG co tai khoan ngan hang, nen moi lenh chi tra/hoan phi tao
  lop cho ho dung o _require_teacher_payout_destination, khong goi payOS.
- Lop demo khong co booking/payment gia, va bat dau sau it nhat 2 ngay.
- Moi tai khoan demo co email dang *.demo@example.com de de nhan biet va xoa.
Chay lai nhieu lan khong tao trung.
"""
import sys
import uuid
from datetime import datetime, timedelta, timezone

import bcrypt

from database import SessionLocal
from learning_location_service import DEFAULT_LEARNING_LOCATIONS
from models.class_ import Class
from models.learning_location import LearningLocation
from models.teacher_profile import TeacherProfile
from models.teacher_specialty import TeacherSpecialty
from models.topic import Topic
from models.user import User
from pydantic_schemas.payment import calculate_creation_fee

DEMO_EMAIL_SUFFIX = ".demo@example.com"
DEMO_PASSWORD = "Demo12345"

TOPICS = [
    ("giao-tiep", "Giao tiếp", "💬", "Luyện phản xạ giao tiếp, nói tự nhiên và xử lý các tình huống hằng ngày."),
    ("ielts", "IELTS", "📝", "Luyện IELTS theo mục tiêu điểm và kỹ năng cụ thể."),
    ("business", "Business", "💼", "Tiếng Anh công việc: họp, email, thuyết trình và phỏng vấn."),
    ("phat-am", "Phát âm", "🎤", "Luyện phát âm, trọng âm, ngữ điệu và sửa lỗi nói phổ biến."),
    ("co-ban", "Cơ bản", "📚", "Xây nền tảng từ vựng và mẫu câu cho người mới bắt đầu."),
]

TEACHERS = [
    {
        "key": "minhthu",
        "full_name": "Nguyễn Minh Thư",
        "bio": "Thạc sĩ TESOL, 6 năm dạy giao tiếp cho người đi làm. Lớp nhỏ, nói nhiều, sửa lỗi ngay tại chỗ.",
        "nationality": "Việt Nam",
        "native_language": "Vietnamese",
        "years_experience": 6,
        "rating_avg": 4.8,
        "total_sessions": 142,
        "total_reviews": 96,
        "certifications": ["TESOL", "IELTS 8.0"],
        "specialties": ["giao-tiep", "co-ban"],
    },
    {
        "key": "hoangnam",
        "full_name": "Trần Hoàng Nam",
        "bio": "IELTS 8.5, chuyên Speaking và Writing. Đã đồng hành cùng hơn 300 học viên đạt band 6.5+.",
        "nationality": "Việt Nam",
        "native_language": "Vietnamese",
        "years_experience": 8,
        "rating_avg": 4.9,
        "total_sessions": 210,
        "total_reviews": 158,
        "certifications": ["IELTS 8.5", "CELTA"],
        "specialties": ["ielts"],
    },
    {
        "key": "emily",
        "full_name": "Emily Carter",
        "bio": "Native speaker from Canada. I love free-talk sessions about travel, food and culture.",
        "nationality": "Canada",
        "native_language": "English",
        "years_experience": 5,
        "rating_avg": 4.7,
        "total_sessions": 88,
        "total_reviews": 61,
        "certifications": ["TEFL"],
        "specialties": ["giao-tiep", "phat-am"],
    },
    {
        "key": "daniel",
        "full_name": "Daniel Lim",
        "bio": "10 years in corporate training. Business English for meetings, negotiation and presentations.",
        "nationality": "Singapore",
        "native_language": "English",
        "years_experience": 10,
        "rating_avg": 4.6,
        "total_sessions": 175,
        "total_reviews": 120,
        "certifications": ["CELTA", "MBA"],
        "specialties": ["business", "giao-tiep"],
    },
    {
        "key": "thuha",
        "full_name": "Lê Thu Hà",
        "bio": "Chuyên sửa phát âm theo IPA, giúp người mới tự tin nói đúng từ những âm khó nhất.",
        "nationality": "Việt Nam",
        "native_language": "Vietnamese",
        "years_experience": 4,
        "rating_avg": 4.5,
        "total_sessions": 64,
        "total_reviews": 40,
        "certifications": ["TKT"],
        "specialties": ["phat-am", "co-ban"],
    },
]

# (teacher key, topic slug, title, level, location index, days from now, hour, minute, minutes, min, max,
#  hoc phi moi hoc vien, description). Class.price la gia ca buoi = hoc phi x max.
CLASSES = [
    ("minhthu", "giao-tiep", "Small talk nơi công sở", "beginner", 0, 2, 19, 0, 90, 2, 8, 150000,
     "Luyện các mẫu câu mở đầu, giữ và kết thúc cuộc trò chuyện ngắn với đồng nghiệp."),
    ("hoangnam", "ielts", "IELTS Speaking Part 2: Describe a place", "intermediate", 1, 3, 9, 0, 90, 2, 6, 200000,
     "Lập dàn ý 1 phút, phát triển ý theo thời gian và cảm xúc, chấm điểm theo 4 tiêu chí."),
    ("emily", "giao-tiep", "Free Talk: Travel stories", "intermediate", 2, 3, 18, 30, 90, 2, 8, 180000,
     "Chia sẻ trải nghiệm du lịch, học cách kể chuyện tự nhiên như người bản xứ."),
    ("daniel", "business", "Business English: Họp và thuyết trình", "advanced", 3, 4, 19, 30, 90, 2, 6, 250000,
     "Mẫu câu điều phối cuộc họp, đưa ý kiến, phản biện lịch sự và trình bày số liệu."),
    ("thuha", "phat-am", "Phát âm: âm cuối và nối âm", "beginner", 4, 5, 15, 0, 90, 2, 6, 120000,
     "Luyện âm cuối /s/, /t/, /d/ và quy tắc nối âm để nói trôi chảy hơn."),
    ("minhthu", "co-ban", "Tiếng Anh cho người mới: Giới thiệu bản thân", "beginner", 0, 6, 9, 30, 90, 2, 10, 100000,
     "Từ vựng và mẫu câu giới thiệu tên, công việc, sở thích; luyện theo cặp."),
    ("hoangnam", "ielts", "IELTS Speaking Part 3: Opinions", "advanced", 1, 7, 19, 0, 90, 2, 6, 220000,
     "Trả lời câu hỏi trừu tượng, đưa lý do và ví dụ, dùng từ nối học thuật."),
    ("emily", "phat-am", "Pronunciation: Word stress & intonation", "intermediate", 2, 8, 17, 0, 60, 2, 6, 160000,
     "Find the stressed syllable, practise rising and falling intonation in questions."),
    ("daniel", "business", "Email & Phone English", "intermediate", 3, 10, 12, 0, 60, 2, 8, 200000,
     "Viết email ngắn gọn, gọi điện đặt lịch và xử lý cuộc gọi khó."),
    ("thuha", "co-ban", "Ngữ pháp nền tảng qua hội thoại", "beginner", 4, 12, 10, 0, 90, 2, 8, 110000,
     "Ôn thì hiện tại và quá khứ qua tình huống thực tế, không học thuộc lòng."),
    ("minhthu", "giao-tiep", "Giao tiếp khi đi phỏng vấn", "intermediate", 0, 14, 19, 0, 90, 2, 6, 170000,
     "Trả lời các câu hỏi phỏng vấn phổ biến và hỏi lại nhà tuyển dụng."),
    ("emily", "giao-tiep", "Free Talk: Food around the world", "beginner", 2, 16, 18, 0, 90, 2, 8, 150000,
     "Talk about your favourite dishes and learn food vocabulary you can use every day."),
]


def _demo_email(key: str) -> str:
    return f"{key}{DEMO_EMAIL_SUFFIX}"


def _at(days: int, hour: int, minute: int) -> datetime:
    # Gio Viet Nam (UTC+7)
    vn = timezone(timedelta(hours=7))
    day = (datetime.now(vn) + timedelta(days=days)).date()
    return datetime(day.year, day.month, day.day, hour, minute, tzinfo=vn)


def seed() -> None:
    db = SessionLocal()
    try:
        topics = {}
        for slug, name, icon, description in TOPICS:
            topic = db.query(Topic).filter(Topic.slug == slug).first()
            if topic is None:
                topic = Topic(id=str(uuid.uuid4()), slug=slug, name=name, icon=icon,
                              description=description, is_active=True)
                db.add(topic)
                db.flush()
            topics[slug] = topic

        locations = []
        for data in DEFAULT_LEARNING_LOCATIONS:
            location = db.query(LearningLocation).filter(LearningLocation.id == data["id"]).first()
            if location is None:
                location = LearningLocation(is_active=True, **data)
                db.add(location)
            locations.append(data)
        db.flush()

        teachers = {}
        for t in TEACHERS:
            email = _demo_email(t["key"])
            user = db.query(User).filter(User.email == email).first()
            if user is None:
                user = User(
                    id=str(uuid.uuid4()),
                    email=email,
                    password_hash=bcrypt.hashpw(DEMO_PASSWORD.encode(), bcrypt.gensalt()),
                    full_name=t["full_name"],
                    role="teacher",
                    is_active=True,
                )
                db.add(user)
                db.flush()
            profile = db.query(TeacherProfile).filter(TeacherProfile.user_id == user.id).first()
            if profile is None:
                profile = TeacherProfile(user_id=user.id)
                db.add(profile)
            profile.bio = t["bio"]
            profile.nationality = t["nationality"]
            profile.native_language = t["native_language"]
            profile.years_experience = t["years_experience"]
            profile.rating_avg = t["rating_avg"]
            profile.total_sessions = t["total_sessions"]
            profile.total_reviews = t["total_reviews"]
            profile.certifications = t["certifications"]
            profile.is_verified = True
            # Khong co tai khoan ngan hang: chan moi lenh chi tra/hoan phi that.
            profile.bank_name = None
            profile.bank_bin = None
            profile.bank_account_number = None
            profile.bank_account_holder = None
            for slug in t["specialties"]:
                exists = db.query(TeacherSpecialty).filter(
                    TeacherSpecialty.teacher_id == user.id,
                    TeacherSpecialty.topic_id == topics[slug].id,
                ).first()
                if exists is None:
                    db.add(TeacherSpecialty(teacher_id=user.id, topic_id=topics[slug].id))
            teachers[t["key"]] = user
        db.flush()

        created = 0
        for (key, slug, title, level, loc_idx, days, hour, minute, minutes,
             min_p, max_p, per_student, description) in CLASSES:
            price = per_student * max_p
            teacher = teachers[key]
            start = _at(days, hour, minute)
            location = locations[loc_idx % len(locations)]
            cls = db.query(Class).filter(Class.teacher_id == teacher.id, Class.title == title).first()
            if cls is None:
                cls = Class(id=str(uuid.uuid4()), teacher_id=teacher.id, title=title)
                db.add(cls)
                created += 1
            cls.topic_id = topics[slug].id
            cls.topic = topics[slug].name
            cls.description = description
            cls.level = level
            cls.location_name = location["name"]
            cls.location_address = location["address"]
            cls.start_time = start
            cls.end_time = start + timedelta(minutes=minutes)
            cls.min_participants = min_p
            cls.max_participants = max_p
            cls.current_participants = 0
            cls.price = price
            cls.creation_fee_amount = calculate_creation_fee(price)
            cls.creation_payment_status = "paid"
            cls.creation_paid_at = datetime.now(timezone.utc)
            cls.status = "scheduled"
            cls.tutor_payout_status = "pending"
            cls.tutor_payout_amount = 0
        db.commit()
        print(f"OK: {len(teachers)} gia su demo, {len(CLASSES)} lop demo ({created} lop moi).")
        print(f"Dang nhap gia su demo: <ten>{DEMO_EMAIL_SUFFIX} / {DEMO_PASSWORD}")
    except Exception:
        db.rollback()
        raise
    finally:
        db.close()


def remove() -> None:
    db = SessionLocal()
    try:
        users = db.query(User).filter(User.email.like(f"%{DEMO_EMAIL_SUFFIX}")).all()
        ids = [u.id for u in users]
        if ids:
            classes = db.query(Class).filter(Class.teacher_id.in_(ids)).all()
            for cls in classes:
                db.delete(cls)
            db.query(TeacherSpecialty).filter(TeacherSpecialty.teacher_id.in_(ids)).delete(synchronize_session=False)
            db.query(TeacherProfile).filter(TeacherProfile.user_id.in_(ids)).delete(synchronize_session=False)
            for user in users:
                db.delete(user)
        db.commit()
        print(f"Da xoa {len(ids)} tai khoan demo va lop cua ho.")
    except Exception:
        db.rollback()
        raise
    finally:
        db.close()


if __name__ == "__main__":
    remove() if "--remove" in sys.argv else seed()
