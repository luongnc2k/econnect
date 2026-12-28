import asyncio
import logging
from contextlib import suppress
from datetime import datetime, timezone
from typing import Iterable, Optional

from fastapi.concurrency import run_in_threadpool
from sqlalchemy import func

from database import SessionLocal
from models.notification import Notification

try:
    from sqlalchemy.dialects.postgresql import distinct_on as _pg_distinct_on
except ImportError:  # SQLAlchemy < 2.1
    _pg_distinct_on = None

logger = logging.getLogger(__name__)

# (latest_notification_id, latest_created_at_iso, unread_count)
NotificationSignature = tuple[Optional[str], Optional[str], int]

_QUERY_CHUNK_SIZE = 500


def _isoformat(value: Optional[datetime]) -> Optional[str]:
    if value is None:
        return None
    return value.astimezone(timezone.utc).isoformat()


def _distinct_on_user(query):
    # SQLAlchemy 2.1 moved DISTINCT ON to postgresql.distinct_on(); older versions use distinct(col).
    if _pg_distinct_on is not None:
        return query.ext(_pg_distinct_on(Notification.user_id))
    return query.distinct(Notification.user_id)


def load_notification_signatures(user_ids: Iterable[str]) -> dict[str, NotificationSignature]:
    """Compute the inbox signature for many users with two queries per chunk,
    instead of two queries per user."""
    unique_ids = sorted(set(user_ids))
    latest: dict[str, tuple[str, Optional[str]]] = {}
    unread: dict[str, int] = {}
    if not unique_ids:
        return {}

    db = SessionLocal()
    try:
        for start in range(0, len(unique_ids), _QUERY_CHUNK_SIZE):
            chunk = unique_ids[start:start + _QUERY_CHUNK_SIZE]
            latest_rows = (
                _distinct_on_user(
                    db.query(Notification.user_id, Notification.id, Notification.created_at)
                    .filter(Notification.user_id.in_(chunk))
                )
                .order_by(
                    Notification.user_id,
                    Notification.created_at.desc(),
                    Notification.id.desc(),
                )
                .all()
            )
            for user_id, notification_id, created_at in latest_rows:
                latest[user_id] = (notification_id, _isoformat(created_at))

            unread_rows = (
                db.query(Notification.user_id, func.count(Notification.id))
                .filter(Notification.user_id.in_(chunk), Notification.is_read.is_(False))
                .group_by(Notification.user_id)
                .all()
            )
            for user_id, count in unread_rows:
                unread[user_id] = int(count or 0)
    finally:
        db.close()

    signatures: dict[str, NotificationSignature] = {}
    for user_id in unique_ids:
        notification_id, created_at = latest.get(user_id, (None, None))
        signatures[user_id] = (notification_id, created_at, unread.get(user_id, 0))
    return signatures


def _offer_latest(queue: asyncio.Queue, signature: NotificationSignature) -> None:
    # Each connection only cares about the newest signature, so drop a stale one.
    if queue.full():
        with suppress(asyncio.QueueEmpty):
            queue.get_nowait()
    with suppress(asyncio.QueueFull):
        queue.put_nowait(signature)


class NotificationLiveHub:
    """One poller per server process for every open notifications WebSocket.

    Each poll reads the signatures of all connected users in one batch and hands
    them to the connections, which decide whether to send a change or a heartbeat.
    """

    def __init__(self, poll_seconds: float):
        self._poll_seconds = poll_seconds
        self._subscribers: dict[str, set[asyncio.Queue]] = {}
        self._task: Optional[asyncio.Task] = None
        self._loop: Optional[asyncio.AbstractEventLoop] = None

    def subscribe(self, user_id: str) -> asyncio.Queue:
        loop = asyncio.get_running_loop()
        if self._loop is not loop:
            # A new event loop (e.g. a fresh TestClient) cannot reuse queues or tasks.
            self._loop = loop
            self._subscribers = {}
            self._task = None

        queue: asyncio.Queue = asyncio.Queue(maxsize=1)
        self._subscribers.setdefault(user_id, set()).add(queue)
        if self._task is None or self._task.done():
            self._task = loop.create_task(self._run())
        return queue

    def unsubscribe(self, user_id: str, queue: asyncio.Queue) -> None:
        queues = self._subscribers.get(user_id)
        if not queues:
            return
        queues.discard(queue)
        if not queues:
            del self._subscribers[user_id]

    async def shutdown(self) -> None:
        task = self._task
        self._task = None
        self._subscribers = {}
        if task is None or task.done():
            return
        try:
            same_loop = task.get_loop() is asyncio.get_running_loop()
        except RuntimeError:
            same_loop = False
        task.cancel()
        if same_loop:
            with suppress(asyncio.CancelledError):
                await task

    async def _run(self) -> None:
        while self._subscribers:
            await asyncio.sleep(self._poll_seconds)
            user_ids = list(self._subscribers)
            if not user_ids:
                break
            try:
                signatures = await run_in_threadpool(load_notification_signatures, user_ids)
            except Exception:
                logger.exception("Notification live hub poll failed for %s users", len(user_ids))
                continue

            for user_id, signature in signatures.items():
                for queue in list(self._subscribers.get(user_id, ())):
                    _offer_latest(queue, signature)
