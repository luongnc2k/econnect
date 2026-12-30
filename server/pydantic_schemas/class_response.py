from datetime import datetime
from decimal import Decimal
from typing import Optional

from pydantic import BaseModel, ConfigDict, Field


class TeacherBrief(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    full_name: str
    avatar_url: Optional[str] = None
    rating_avg: Optional[Decimal] = None
    total_sessions: Optional[int] = None
    total_reviews: Optional[int] = None


class ClassResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    class_code: str
    title: str
    description: Optional[str] = None
    level: str
    location_name: str
    location_address: Optional[str] = None
    location_notes: Optional[str] = None
    start_time: datetime
    end_time: datetime
    min_participants: int
    max_participants: int
    current_participants: int
    minimum_participants_reached: bool = False
    tutor_confirmation_status: str = "waiting_minimum"
    tutor_confirmed_at: Optional[datetime] = None
    price: Decimal
    thumbnail_url: Optional[str] = None
    material_url: Optional[str] = None
    material_file_name: Optional[str] = None
    status: str
    topic: str
    teacher: TeacherBrief
    # Truong tinh san de app hien thi khi luot danh sach
    tuition_amount: Optional[Decimal] = None
    seats_left: int = 0
    is_full: bool = False
    location_district: Optional[str] = None
    # Moc tu huy neu chua du hoc vien toi thieu
    underfilled_cancel_at: Optional[datetime] = None
    # Theo nguoi dang goi API (hoc vien)
    is_registered: bool = False
    # Chi co khi hoc vien da dang ky, trong cua so lien lac
    teacher_phone: Optional[str] = None
    in_waitlist: bool = False
    waitlist_count: int = 0


class TopicCount(BaseModel):
    name: str
    count: int


class ClassFilterOptionsResponse(BaseModel):
    topics: list[TopicCount] = Field(default_factory=list)
    districts: list[str] = Field(default_factory=list)
    levels: list[str] = Field(default_factory=lambda: ["beginner", "intermediate", "advanced"])


class ClassWaitlistResponse(BaseModel):
    class_id: str
    in_waitlist: bool
    waitlist_count: int


class EnrolledStudentBrief(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    full_name: str
    avatar_url: Optional[str] = None
    status: str
    booked_at: datetime
    # Chi gia su cua lop thay, trong cua so lien lac
    phone: Optional[str] = None


class ClassDetailResponse(ClassResponse):
    enrolled_students: list[EnrolledStudentBrief] = Field(default_factory=list)


class StudentClassBookingStatusResponse(BaseModel):
    class_id: str
    has_booking: bool = False
    is_registered: bool = False
    booking_id: Optional[str] = None
    booking_status: Optional[str] = None
    payment_status: Optional[str] = None
    escrow_status: Optional[str] = None
    payment_reference: Optional[str] = None
    tuition_amount: Optional[Decimal] = None
    booked_at: Optional[datetime] = None
    can_self_cancel: bool = False
    self_cancel_deadline: Optional[datetime] = None
    self_cancel_unavailable_reason: Optional[str] = None
