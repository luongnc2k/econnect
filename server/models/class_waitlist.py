from sqlalchemy import Column, DateTime, ForeignKey, TEXT, UniqueConstraint
from sqlalchemy.sql import func

from models.base import Base


class ClassWaitlist(Base):
    """Hoc vien dang ky nhan thong bao khi lop da du co cho trong."""

    __tablename__ = "class_waitlist"

    id = Column(TEXT, primary_key=True)
    class_id = Column(TEXT, ForeignKey("classes.id"), nullable=False, index=True)
    student_id = Column(TEXT, ForeignKey("users.id"), nullable=False, index=True)
    created_at = Column(DateTime(timezone=True), server_default=func.now(), nullable=False)
    notified_at = Column(DateTime(timezone=True), nullable=True)

    __table_args__ = (
        UniqueConstraint("class_id", "student_id", name="uq_class_waitlist_class_student"),
    )
