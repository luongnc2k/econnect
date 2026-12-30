"""Ma lop hien thi (CLS-YYMMDD-XXXX). Ngay lay theo gio Viet Nam de khop ngay hoc tren app."""
from datetime import timedelta, timezone

VN_TZ = timezone(timedelta(hours=7))


def build_class_code(cls) -> str:
    start = cls.start_time
    if start.tzinfo is None:
        start = start.replace(tzinfo=timezone.utc)
    date_part = start.astimezone(VN_TZ).strftime("%y%m%d")
    raw_id = "".join(char for char in str(cls.id).upper() if char.isalnum())
    suffix = raw_id[:4].ljust(4, "0")
    return f"CLS-{date_part}-{suffix}"
