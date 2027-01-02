"""Where the records of the history are read."""

from dataclasses import dataclass
from typing import Any, Protocol

from secrets_portal.domain.records import Edit, Record


@dataclass(frozen=True)
class Entry:
    # Time and number of the attempt or edit: the order of the history.
    time_id: str
    expires_at: int
    record: Record | Edit


class HistoryStore(Protocol):
    def query(self, month: str, before: str, start: Any) -> tuple[list[Entry], Any]:
        """Records of a month older than `before`, newest first, with where to continue or None.

        Raise RecordUnavailableError.
        """
