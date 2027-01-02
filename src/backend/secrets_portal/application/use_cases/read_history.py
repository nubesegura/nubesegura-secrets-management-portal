"""Walk the months from the newest until a page is full, the time is over or there is nothing older."""

from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, date, datetime, timedelta

from secrets_portal.application.ports.history import HistoryStore
from secrets_portal.domain.history import Filters
from secrets_portal.domain.records import Edit, Record

PAGE_SIZE = 50
SEARCH_SECONDS = 2.0
# No record older than this is left to show.
KEPT = timedelta(days=366)
MAX_QUERIES = 100


@dataclass(frozen=True)
class Page:
    records: list[Record | Edit]
    searched_until: datetime
    # Where the next page starts, None at the end.
    next: str | None


def _instant(day: date) -> str:
    return f"{day.isoformat()}T00:00:00.000Z"


def _time_of(position: str) -> datetime:
    return datetime.fromisoformat(position[:19]).replace(tzinfo=UTC)


class ReadHistory:
    def __init__(self, store: HistoryStore, *, clock: Callable[[], datetime], monotonic: Callable[[], float]) -> None:
        self._store = store
        self._clock = clock
        self._monotonic = monotonic

    def __call__(self, filters: Filters, before: str | None) -> Page:
        """`before` is the `next` of the previous page."""
        now = self._clock()
        today = now.date()
        low = _instant(max(filters.first or date.min, today - KEPT))
        upper = _instant(min(filters.last or today, today) + timedelta(days=1))
        before = min(before or upper, upper)
        month, position, start = before[:7], before, None
        found: list[Record | Edit] = []
        deadline = self._monotonic() + SEARCH_SECONDS
        for _ in range(MAX_QUERIES):
            if before <= low:
                break
            entries, start = self._store.query(month, before, start)
            for entry in entries:
                if entry.time_id < low:
                    return Page(found, _time_of(low), None)
                position = entry.time_id
                if entry.expires_at > now.timestamp() and filters.match(entry.record):
                    found.append(entry.record)
                    if len(found) == PAGE_SIZE:
                        return Page(found, _time_of(position), position)
            if start is None:
                position = f"{month}-01T00:00:00.000Z"
                if position <= low:
                    break
                month = (date.fromisoformat(position[:10]) - timedelta(days=1)).isoformat()[:7]
            # Only after some progress, so that the next page is never the same one.
            if position < before and self._monotonic() >= deadline:
                return Page(found, _time_of(position), position)
        else:
            return Page(found, _time_of(position), position)
        return Page(found, _time_of(low), None)
