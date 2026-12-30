from sqlalchemy import Column, DateTime, ForeignKey, Integer, TEXT
from sqlalchemy.sql import func

from models.base import Base


class EmailCode(Base):
    """Ma 6 so gui qua email: xac minh email hoac dat lai mat khau."""

    __tablename__ = "email_codes"

    id = Column(TEXT, primary_key=True)
    user_id = Column(TEXT, ForeignKey("users.id"), nullable=False, index=True)
    purpose = Column(TEXT, nullable=False)  # email_verify | password_reset
    code_hash = Column(TEXT, nullable=False)
    attempts = Column(Integer, nullable=False, default=0)
    expires_at = Column(DateTime(timezone=True), nullable=False)
    consumed_at = Column(DateTime(timezone=True), nullable=True)
    created_at = Column(DateTime(timezone=True), server_default=func.now(), nullable=False)
